// ============================================================================
// tssc_conv_engine.sv
// Sequential 3x3 stride-1 pad-1 convolution engine using TSSC encoding
// (ASU + BSMAC), interface-compatible with conv_engine.sv so acc_controller
// can drop it in without changes.
//
// Weight storage per group of 16 input channels (one kernel position):
//   vli    : 16-bit, 1 = zero position (skip)          -> 2 bytes
//   sign   : 8 bits, weight sign (SMR)                 -> 1 byte
//   bli    : 8 x 4-bit, per-weight magnitude bit pattern -> 4 bytes
//   colmask: 3 bits, which magnitude columns are non-zero
//   colval : 3 x 8-bit, per-column weight masks        -> 3 bytes
// Total 10 bytes per group vs 16 bytes dense (4-bit) = 1.6x storage saving
// before column elimination; with typical ~3 non-zero columns the effective
// bit-serial work drops accordingly.
//
// Memory map (w_addr), per output channel o, kernel position k (0..8),
// input-channel group g (0..ceil(CI/16)-1):
//   base = ((o * 9 + k) * NG + g) * 10
//   base+0..1 : vli (little endian, 16-bit)
//   base+2    : sign[7:0]
//   base+3..6 : bli packed (2 bytes per 4 weights, low nibble = weight 0)
//   base+7    : colmask[2:0]
//   base+8..10: colval[0..2]
//
// For each output pixel the engine iterates over kernel positions and channel
// groups. Within a group the ASU selects 8 valid activations from the 16
// (handling the padded border by zeroing out-of-range activations), then the
// BSMAC computes the signed partial dot product. Accumulation is 32-bit.
//
// Latency is higher per MAC than dense (ASU + up to 3 bit-columns) but the
// engine skips zero weights entirely, matching the paper's compute model.
// ============================================================================
`default_nettype none
module tssc_conv_engine #(
    parameter int IN_AW = 26,
    parameter int W_AW  = 24,
    parameter int B_AW  = 10
) (
    input  wire        clk,
    input  wire        rst_n,

    input  wire        start,
    output reg         busy,
    output reg         done,

    input  wire [15:0] cfg_ci,
    input  wire [15:0] cfg_co,
    input  wire [15:0] cfg_h,
    input  wire [15:0] cfg_w,

    // input activation ROM (1-cycle sync BRAM), CHW raster
    output wire [IN_AW-1:0] in_addr,
    input  wire signed [7:0] in_data,

    // TSSC weight ROM (zero latency)
    output wire [W_AW-1:0]  w_addr,
    input  wire [7:0]       w_data,

    // bias ROM (zero latency)
    output wire [B_AW-1:0]  b_addr,
    input  wire signed [31:0] b_data,

    // accumulator output stream
    output reg              o_vld,
    input  wire             o_rdy,
    output wire [15:0]      o_ch,
    output wire [15:0]      o_y,
    output wire [15:0]      o_x,
    output wire signed [31:0] o_acc
);
    localparam int KH = 3;
    localparam int KW = 3;
    localparam int G  = 16;   // group size

    localparam [3:0] S_IDLE = 4'd0,
                     S_INIT = 4'd1,
                     S_GRP  = 4'd2,   // fetch group metadata
                     S_ACT  = 4'd3,   // fetch activations for group
                     S_MAC  = 4'd4,   // BSMAC accumulate
                     S_NEXT = 4'd5,   // advance group/kernel/pixel
                     S_PUSH = 4'd6,
                     S_FIN  = 4'd7;

    reg [3:0] state;
    reg [15:0] oc, yc, xc;       // output channel, output pixel
    reg [3:0]  kc;               // kernel position 0..8
    reg [15:0] grp_c;            // channel group index
    reg [15:0] ng;               // number of channel groups = ceil(CI/16)

    // group metadata (registered while in S_GRP)
    reg [15:0] grp_vli;
    reg [7:0]  grp_sign;
    reg [31:0] grp_bli;          // 8 x 4-bit
    reg [2:0]  grp_colmask;
    reg [23:0] grp_colval;       // 3 x 8-bit

    // activation window registers
    reg signed [7:0] act_win [0:15];
    reg [4:0] act_cnt;           // activations fetched so far in this group

    // accumulators
    reg signed [31:0] acc;
    reg [15:0] o_ch_r, o_y_r, o_x_r;

    wire last_k  = (kc == KH*KW - 1);
    wire last_g  = (grp_c == ng - 16'd1);
    wire last_y  = (yc == cfg_h - 16'd1);
    wire last_x  = (xc == cfg_w - 16'd1);
    wire last_oc = (oc == cfg_co - 16'd1);

    // ASU outputs
    wire signed [7:0] sel_act [0:7];
    wire [7:0]        sel_idx [0:7];

    // BSMAC inputs: sign is an 8-bit vector, col_val is a 24-bit vector
    wire [23:0] col_val_w = grp_colval;

    wire signed [31:0] bsmac_res;

    asu u_asu (
        .vli     (grp_vli),
        .act     (act_win),
        .sel_act (sel_act),
        .sel_idx (sel_idx)
    );

    bsmac u_bsmac (
        .act      (sel_act),
        .sign     (grp_sign),
        .col_mask (grp_colmask),
        .col_val  (col_val_w),
        .res      (bsmac_res)
    );

    // ---------------- address generation (pipelined) ----------------
    // metadata byte fetch counter (declared before use: vlog requires it)
    reg [3:0] meta_cnt;   // 0..10 which metadata byte we are reading

    // For kernel position kc: ky = kc/3, kx = kc%3, minus 1 for pad offset.
    wire [15:0] ky_u = kc / 3;
    wire [15:0] kx_u = kc % 3;

    reg [31:0] act_stride_r;
    reg [31:0] grp_off_r;
    reg [31:0] row_off_r;
    reg [31:0] act_base_r;
    reg signed [16:0] yi_r, xi_r;
    reg        in_range_r;

    reg [IN_AW-1:0] act_addr_r;
    reg [W_AW-1:0]  w_addr_r;
    reg [W_AW-1:0]  oc_w_base;

    assign in_addr = (state == S_ACT) ? act_addr_r : {IN_AW{1'b0}};
    assign w_addr  = (state == S_GRP) ? w_addr_r   : {W_AW{1'b0}};

    assign b_addr = oc[B_AW-1:0];
    assign o_acc  = acc;
    assign o_ch   = o_ch_r;
    assign o_y    = o_y_r;
    assign o_x    = o_x_r;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state <= S_IDLE;
            busy <= 1'b0; done <= 1'b0;
            oc <= 0; yc <= 0; xc <= 0; kc <= 0; grp_c <= 0; ng <= 1;
            grp_vli <= 0; grp_sign <= 0; grp_bli <= 0; grp_colmask <= 0; grp_colval <= 0;
            act_cnt <= 0; meta_cnt <= 0;
            acc <= 32'sd0; o_vld <= 1'b0; o_ch_r <= 0; o_y_r <= 0; o_x_r <= 0;
        end else begin
            done <= 1'b0;
            case (state)
                S_IDLE: begin
                    busy <= 1'b0;
                    if (start) begin
                        busy <= 1'b1;
                        oc <= 0; yc <= 0; xc <= 0; kc <= 0; grp_c <= 0;
                        ng <= (cfg_ci + 15) >> 4;  // ceil(CI/16)
                        state <= S_INIT;
                    end
                end
                S_INIT: begin
                    acc <= b_data;
                    o_ch_r <= oc; o_y_r <= yc; o_x_r <= xc;
                    meta_cnt <= 0;
                    state <= S_GRP;
                end
                // fetch 10 metadata bytes sequentially (meta_cnt 0..9)
                S_GRP: begin
                    case (meta_cnt)
                        4'd0: grp_vli[7:0]     <= w_data;
                        4'd1: grp_vli[15:8]    <= w_data;
                        4'd2: grp_sign         <= w_data;
                        4'd3: grp_bli[7:0]     <= w_data;
                        4'd4: grp_bli[15:8]    <= w_data;
                        4'd5: grp_bli[23:16]   <= w_data;
                        4'd6: grp_bli[31:24]   <= w_data;
                        4'd7: grp_colmask      <= w_data[2:0];
                        4'd8: grp_colval[7:0]  <= w_data;
                        4'd9: grp_colval[15:8] <= w_data;
                        default: ;
                    endcase
                    if (meta_cnt == 4'd9) begin
                        // one extra cycle to fetch colval[2] at w_base+10
                        meta_cnt <= 4'd10;
                    end else begin
                        meta_cnt <= meta_cnt + 1'b1;
                    end
                    if (meta_cnt == 4'd10) begin
                        grp_colval[23:16] <= w_data;
                        act_cnt <= 0;
                        state <= S_ACT;
                    end
                end
                // fetch 16 activations for this group (+1 cycle for sync BRAM latency)
                S_ACT: begin
                    if (act_cnt == 5'd16) begin
                        state <= S_MAC;
                    end else begin
                        act_cnt <= act_cnt + 1'b1;
                    end
                end
                // accumulate BSMAC result
                S_MAC: begin
                    acc <= acc + bsmac_res;
                    state <= S_NEXT;
                end
                // advance group -> kernel -> pixel -> channel.
                // A pixel is complete when all 9 kernel positions and all
                // channel groups have been accumulated; only then is o_vld
                // asserted for that output pixel.
                S_NEXT: begin
                    if (!last_g) begin
                        grp_c <= grp_c + 1'b1;
                        meta_cnt <= 0;
                        state <= S_GRP;
                    end else if (!last_k) begin
                        grp_c <= 0; meta_cnt <= 0; kc <= kc + 1'b1;
                        state <= S_GRP;
                    end else begin
                        // all groups and kernels for this pixel done: emit
                        o_vld <= 1'b1;
                        state <= S_PUSH;
                    end
                end
                S_PUSH: begin
                    o_vld <= 1'b1;
                    if (o_rdy) begin
                        o_vld <= 1'b0;
                        if (!last_x) begin
                            xc <= xc + 1'b1; kc <= 0; grp_c <= 0; meta_cnt <= 0;
                            state <= S_INIT;
                        end else if (!last_y) begin
                            yc <= yc + 1'b1; xc <= 0; kc <= 0; grp_c <= 0; meta_cnt <= 0;
                            state <= S_INIT;
                        end else begin
                            if (last_oc) begin
                                state <= S_FIN;
                            end else begin
                                oc <= oc + 1'b1; yc <= 0; xc <= 0; kc <= 0; grp_c <= 0;
                                state <= S_INIT;
                            end
                        end
                    end
                end
                S_FIN: begin
                    done <= 1'b1;
                    busy <= 1'b0;
                    state <= S_IDLE;
                end
                default: state <= S_IDLE;
            endcase
        end
    end

    // 주소/오프셋 파이프라인 (비동기 리셋 제거 -> DSP MREG/PREG 패킹)
    always @(posedge clk) begin
        if (state == S_IDLE && start) begin
            act_stride_r <= cfg_h * cfg_w;
            w_addr_r     <= {W_AW{1'b0}};
            oc_w_base    <= {W_AW{1'b0}};
        end else if (state == S_INIT) begin
            if (yc == 16'd0 && xc == 16'd0) begin
                oc_w_base <= w_addr_r;
            end else begin
                w_addr_r  <= oc_w_base;
            end
        end else if (state == S_GRP) begin
            w_addr_r <= w_addr_r + 1'b1;

            case (meta_cnt)
                4'd0: begin
                    yi_r      <= $signed({1'b0, yc}) + $signed({15'd0, ky_u}) - 17'sd1;
                    xi_r      <= $signed({1'b0, xc}) + $signed({15'd0, kx_u}) - 17'sd1;
                    grp_off_r <= ({16'd0, grp_c} << 4) * act_stride_r;
                end
                4'd1: begin
                    in_range_r <= (yi_r >= 17'sd0) && (yi_r < $signed({1'b0, cfg_h})) &&
                                  (xi_r >= 17'sd0) && (xi_r < $signed({1'b0, cfg_w}));
                    row_off_r  <= {16'd0, yi_r[15:0]} * cfg_w;
                end
                4'd2: begin
                    act_base_r <= grp_off_r + row_off_r + {16'd0, xi_r[15:0]};
                end
                4'd10: begin
                    act_addr_r <= act_base_r[IN_AW-1:0];
                end
                default: ;
            endcase
        end else if (state == S_ACT) begin
            act_addr_r <= act_addr_r + act_stride_r[IN_AW-1:0];
        end
    end

    // act_win 업데이트 (비동기 리셋 제거, 1클럭 BRAM 지연 반영)
    always @(posedge clk) begin
        if (state == S_ACT && act_cnt >= 5'd1) begin
            if (in_range_r) act_win[act_cnt - 5'd1] <= in_data;
            else            act_win[act_cnt - 5'd1] <= 8'sd0;
        end
    end
endmodule
`default_nettype wire
