// ============================================================================
// fc_engine.sv
// Sequential fully-connected (matrix-vector) engine, one MAC per cycle.
// Runtime-configurable: cfg_ni (inputs), cfg_no (outputs).
//
// Weight layout: flattened row-major [no][ni], addr = o*NI + i.
// w_data 8 bits wide, low WB bits used and sign-extended (WB=8 for FC layers).
//
// Output: streaming (o_vld/o_rdy), o_acc = sum(x[i]*w[o][i]) + bias[o].
//
// Latency (cycles, o_rdy always high): 2 + cfg_no*(4 + cfg_ni)
// ============================================================================
`default_nettype none
module fc_engine #(
    parameter int WB    = 8,
    parameter int I_AW  = 16,  // input vector address width
    parameter int W_AW  = 28,  // weight address width
    parameter int B_AW  = 12   // bias address width
) (
    input  wire        clk,
    input  wire        rst_n,

    input  wire        start,
    output reg         busy,
    output reg         done,

    input  wire [15:0] cfg_ni,
    input  wire [15:0] cfg_no,

    // input activation ROM (1-cycle sync BRAM), addr = i
    output wire [I_AW-1:0] i_addr,
    input  wire signed [7:0] i_data,

    // weight ROM (zero latency)
    output wire [W_AW-1:0]  w_addr,
    input  wire signed [7:0] w_data,

    // bias ROM (zero latency), addr = o
    output wire [B_AW-1:0]  b_addr,
    input  wire signed [31:0] b_data,

    // accumulator output stream, order: o
    output reg               o_vld,
    input  wire              o_rdy,
    output wire [15:0]       o_ch,
    output wire signed [31:0] o_acc
);
    localparam [2:0] S_IDLE   = 3'd0,
                     S_INIT   = 3'd1,
                     S_MAC    = 3'd2,
                     S_DRAIN1 = 3'd3,
                     S_DRAIN2 = 3'd4,
                     S_PUSH   = 3'd5;

    reg [2:0] state;
    reg [15:0] oc, ic;
    reg signed [31:0] acc;

    // pipeline / pointer registers
    reg [W_AW-1:0]    w_addr_cnt;
    reg signed [7:0]  w_data_d;
    reg               vld_d;
    reg               mac_vld_r;
    reg signed [31:0] mac_r;

    wire last_i  = (ic == cfg_ni - 16'd1);
    wire last_oc = (oc == cfg_no - 16'd1);

    wire signed [15:0] w_ext = (WB == 4) ? {{12{w_data_d[3]}}, w_data_d[3:0]}
                                         : {{8{w_data_d[7]}}, w_data_d[7:0]};
    // NB: a bare {i_data[7], i_data} concatenation is unsigned 9-bit and
    // would zero-extend; sign-extend explicitly.
    wire signed [15:0] x_ext = {{8{i_data[7]}}, i_data};
    wire signed [31:0] mac_val = w_ext * x_ext;

    assign i_addr = (state == S_MAC) ? {16'd0, ic} : {I_AW{1'b0}};
    assign w_addr = (state == S_MAC) ? w_addr_cnt  : {W_AW{1'b0}};
    assign b_addr = oc[B_AW-1:0];
    assign o_acc  = acc;
    assign o_ch   = oc;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state <= S_IDLE;
            busy <= 1'b0; done <= 1'b0;
            oc <= 0; ic <= 0;
            vld_d <= 1'b0; mac_vld_r <= 1'b0;
            o_vld <= 1'b0;
        end else begin
            done <= 1'b0;
            case (state)
                S_IDLE: begin
                    busy <= 1'b0;
                    vld_d <= 1'b0;
                    mac_vld_r <= 1'b0;
                    if (start) begin
                        busy <= 1'b1;
                        oc <= 0;
                        state <= S_INIT;
                    end
                end
                S_INIT: begin
                    ic <= 0;
                    vld_d <= 1'b0;
                    mac_vld_r <= 1'b0;
                    state <= S_MAC;
                end
                S_MAC: begin
                    o_vld <= 1'b0;
                    vld_d <= 1'b1;
                    mac_vld_r <= vld_d;
                    if (!last_i) begin
                        ic <= ic + 1'b1;
                    end else begin
                        state <= S_DRAIN1;
                    end
                end
                S_DRAIN1: begin
                    vld_d <= 1'b0;
                    mac_vld_r <= vld_d;
                    state <= S_DRAIN2;
                end
                S_DRAIN2: begin
                    vld_d <= 1'b0;
                    mac_vld_r <= 1'b0;
                    // assert o_vld on the transition so it is high for
                    // exactly one cycle in S_PUSH even when o_rdy=1
                    o_vld <= 1'b1;
                    state <= S_PUSH;
                end
                S_PUSH: begin
                    o_vld <= 1'b1;
                    if (o_rdy) begin
                        o_vld <= 1'b0;
                        if (last_oc) begin
                            busy <= 1'b0;
                            done <= 1'b1;
                            state <= S_IDLE;
                        end else begin
                            oc <= oc + 1'b1;
                            state <= S_INIT;
                        end
                    end
                end
                default: state <= S_IDLE;
            endcase
        end
    end

    // DSP48E2 MREG/PREG 패킹 및 포인터 갱신 (비동기 리셋 제거)
    always @(posedge clk) begin
        w_data_d <= w_data;
        mac_r    <= mac_val;

        if (state == S_IDLE && start) begin
            w_addr_cnt <= {W_AW{1'b0}};
        end else if (state == S_INIT) begin
            acc <= b_data;
        end else if (state == S_MAC) begin
            w_addr_cnt <= w_addr_cnt + 1'b1;
            if (mac_vld_r) acc <= acc + mac_r;
        end else if (state == S_DRAIN1 || state == S_DRAIN2) begin
            if (mac_vld_r) acc <= acc + mac_r;
        end
    end
endmodule
`default_nettype wire
