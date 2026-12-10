// Streaming 2x2 stride-2 max-pooling unit for one channel plane.
// Input contract: pixels arrive one plane at a time in 2x2-BLOCK order —
// blocks in block-raster order, and within each block its four pixels
// consecutively (top-left, top-right, bottom-left, bottom-right). The unit
// maxes every four consecutive pixels, so a plain linear raster feed would
// group 1x4 strips instead of 2x2 blocks for width > 2; the consumer
// (acc_controller pool sequencer) generates the block-order source address.
// Each completed block is maxed and emitted one cycle later, so the output
// stream runs at half the input rate in block-raster order (= output raster
// order). No line buffer is needed because each block's four pixels arrive
// consecutively.
//
// cfg_h/cfg_w: input plane dims (must be even). Output dims = cfg_h/2 x
// cfg_w/2. out_rdy back-pressures the input stream via in_rdy: in_rdy is
// low during the emit cycle, so the consumer's source address (advanced on
// every in handshake) never skips a pixel.
//
// Latency (cycles, in_vld continuously high, out always accepted):
//   cfg_h*cfg_w + (cfg_h/2)*(cfg_w/2)
//   = one cycle per input pixel plus one emit cycle per output block; the
//   last output is emitted one cycle after the last input pixel.
//   done pulses one cycle after that emit.
`default_nettype none
module pool2x2 (
    input  wire        clk,
    input  wire        rst_n,

    input  wire        start,
    output reg         busy,
    output reg         done,

    input  wire [15:0] cfg_h,
    input  wire [15:0] cfg_w,

    // input pixel stream (raster, single plane)
    input  wire        in_vld,
    output wire        in_rdy,
    input  wire signed [7:0] in_data,

    // output pixel stream (raster)
    output reg         out_vld,
    input  wire        out_rdy,
    output reg signed [7:0] out_data
);
    localparam [1:0] S_IDLE    = 2'd0,
                     S_COLLECT = 2'd1,  // gathering pixels of current block
                     S_EMIT    = 2'd2,  // presenting block max
                     S_FIN     = 2'd3;

    reg [1:0] state;
    reg signed [7:0] r0, r1, r2;
    reg [1:0] cnt;           // pixels collected in current block (0..3)
    reg [15:0] blocks_done;  // output blocks emitted so far
    wire [15:0] total_blocks = (cfg_h >> 1) * (cfg_w >> 1);
    wire        last_block = (blocks_done == total_blocks - 16'd1);

    // pairwise max tree (signed)
    wire signed [7:0] m01 = (r0 > r1) ? r0 : r1;
    wire signed [7:0] m23 = (r2 > in_data) ? r2 : in_data;
    wire signed [7:0] mmax = (m01 > m23) ? m01 : m23;

    // in_rdy must be low during S_EMIT: the consumer advances its source
    // address on every (in_vld && in_rdy) handshake, but pixels are only
    // captured in S_COLLECT. Accepting during S_EMIT would drop one pixel
    // per output block.
    assign in_rdy = (state == S_COLLECT);

    wire in_hs = in_vld && in_rdy;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state <= S_IDLE;
            busy <= 1'b0; done <= 1'b0;
            cnt <= 0; blocks_done <= 0;
            r0 <= 8'sd0; r1 <= 8'sd0; r2 <= 8'sd0;
            out_vld <= 1'b0; out_data <= 8'sd0;
        end else begin
            done <= 1'b0;
            case (state)
                S_IDLE: begin
                    busy <= 1'b0;
                    out_vld <= 1'b0;
                    if (start) begin
                        busy <= 1'b1;
                        cnt <= 0; blocks_done <= 0;
                        state <= S_COLLECT;
                    end
                end
                S_COLLECT: begin
                    if (in_hs) begin
                        case (cnt)
                            2'd0: begin r0 <= in_data; cnt <= 2'd1; end
                            2'd1: begin r1 <= in_data; cnt <= 2'd2; end
                            2'd2: begin r2 <= in_data; cnt <= 2'd3; end
                            default: begin
                                // 4th pixel of block: max(r0,r1,r2,in_data)
                                out_data <= mmax;
                                cnt <= 2'd0;
                                // assert out_vld on the transition so it is
                                // high for exactly one cycle in S_EMIT even
                                // when out_rdy=1
                                out_vld <= 1'b1;
                                state <= S_EMIT;
                            end
                        endcase
                    end
                end
                S_EMIT: begin
                    out_vld <= 1'b1;
                    if (out_rdy) begin
                        out_vld <= 1'b0;
                        blocks_done <= blocks_done + 1'b1;
                        if (last_block) begin
                            state <= S_FIN;
                        end else begin
                            state <= S_COLLECT;
                        end
                    end
                end
                S_FIN: begin
                    out_vld <= 1'b0;
                    done <= 1'b1;
                    busy <= 1'b0;
                    state <= S_IDLE;
                end
                default: state <= S_IDLE;
            endcase
        end
    end
endmodule
`default_nettype wire
