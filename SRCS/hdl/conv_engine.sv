// ============================================================================
// conv_engine.sv
// Sequential 3x3 stride-1 pad-1 convolution engine (one MAC per cycle).
//
// Runtime-configurable via cfg_* inputs (synthesizable; no parameter change):
//   cfg_ci : input channels, cfg_co : output channels, cfg_h/cfg_w : input
//   spatial dims (output dims identical: stride 1, pad 1, 3x3 kernel).
//
// Memory interfaces are zero-latency ROM style (addr out / data in).
//
// Weight layout: OIHW flattened, addr = ((o*CI + ci)*3 + kh)*3 + kw.
//   w_data is 8 bits wide; only the low WB bits are used and sign-extended
//   internally (WB=4 for quantized conv layers).
//
// Output: streaming (o_vld/o_rdy) in raster order per output channel:
//   o_acc = sum(qx*qw) + bias[o]  (32-bit signed accumulator, metadata formula)
//
// Latency (cycles from start acceptance to done pulse, o_rdy always high):
//   2 + cfg_co*cfg_h*cfg_w*(4 + 9*cfg_ci)
// ============================================================================
`default_nettype none
module conv_engine #(
    parameter int WB    = 4,   // weight bit-width (4 or 8)
    parameter int IN_AW = 26,  // input activation address width
    parameter int W_AW  = 24,  // weight address width
    parameter int B_AW  = 10   // bias address width
) (
    input  wire        clk,
    input  wire        rst_n,

    input  wire        start,       // 1-cycle pulse (ignored unless idle)
    output reg         busy,
    output reg         done,        // 1-cycle pulse

    // runtime config
    input  wire [15:0] cfg_ci,
    input  wire [15:0] cfg_co,
    input  wire [15:0] cfg_h,
    input  wire [15:0] cfg_w,

    // input activation ROM (1-cycle sync BRAM), CHW raster: ci*h*w + y*w + x
    output wire [IN_AW-1:0] in_addr,
    input  wire signed [7:0] in_data,

    // weight ROM (zero latency), OIHW flattened
    output wire [W_AW-1:0]  w_addr,
    input  wire signed [7:0] w_data,

    // bias ROM (zero latency), addr = output channel
    output wire [B_AW-1:0]  b_addr,
    input  wire signed [31:0] b_data,

    // accumulator output stream (+ bias), order: ch, then y, then x
    output reg              o_vld,
    input  wire             o_rdy,
    output wire [15:0]      o_ch,
    output wire [15:0]      o_y,
    output wire [15:0]      o_x,
    output wire signed [31:0] o_acc
);
    localparam int KH = 3;
    localparam int KW = 3;

    localparam [2:0] S_IDLE   = 3'd0,
                     S_INIT   = 3'd1,
                     S_MAC    = 3'd2,
                     S_DRAIN1 = 3'd3,
                     S_DRAIN2 = 3'd4,
                     S_PUSH   = 3'd5,
                     S_FIN    = 3'd6;

    reg [2:0]  state;
    reg [15:0] oc, ic, khc, kwc, yc, xc;
    reg [15:0] o_ch_r, o_y_r, o_x_r;
    reg signed [31:0] acc;

    // pipeline / pointer registers
    reg [31:0]        plane_size_r;
    reg [W_AW-1:0]    w_addr_cnt;
    reg [W_AW-1:0]    oc_w_base;
    reg signed [7:0]  w_data_d;
    reg               in_range_d;
    reg               vld_d;
    reg               mac_vld_r;
    reg signed [31:0] mac_r;

    wire        last_ci = (ic == cfg_ci - 16'd1);
    wire        last_kh = (khc == KH-1);
    wire        last_kw = (kwc == KW-1);
    wire        last_y  = (yc == cfg_h - 16'd1);
    wire        last_x  = (xc == cfg_w - 16'd1);
    wire        last_oc = (oc == cfg_co - 16'd1);

    // padded input coordinate for current tap: yi = yc + kh - 1, xi = xc + kw - 1
    wire signed [16:0] yi_c = {1'b0, yc} + {1'b0, khc} - 17'd1;
    wire signed [16:0] xi_c = {1'b0, xc} + {1'b0, kwc} - 17'd1;
    wire in_range = (yi_c >= 0) && (yi_c < $signed({1'b0, cfg_h})) &&
                    (xi_c >= 0) && (xi_c < $signed({1'b0, cfg_w}));

    // weight sign extension from WB bits (w_data_d aligned with 1-cycle BRAM in_data).
    // NB: the replication must fill all 16 bits — a 12-bit concatenation
    // {{8{s}, w[3:0]}} is unsigned and would zero-extend on assignment.
    wire signed [15:0] w_ext = (WB == 4) ? {{12{w_data_d[3]}}, w_data_d[3:0]}
                                         : {{8{w_data_d[7]}}, w_data_d[7:0]};
    // NB: a bare {in_data[7], in_data} concatenation is unsigned 9-bit and
    // would zero-extend; sign-extend explicitly.
    wire signed [15:0] x_ext = {{8{in_data[7]}}, in_data};
    wire signed [31:0] mac_val = w_ext * x_ext;

    wire [15:0] yi_u = yi_c[15:0];
    wire [15:0] xi_u = xi_c[15:0];

    // ROM addresses (valid during S_MAC)
    assign in_addr = (state == S_MAC) ?
        (({16'd0, ic} * plane_size_r) + ({16'd0, yi_u} * cfg_w) + {16'd0, xi_u}) :
        {IN_AW{1'b0}};
    assign w_addr = (state == S_MAC) ? w_addr_cnt : {W_AW{1'b0}};
    assign b_addr = oc[B_AW-1:0];

    // accumulator stream output: acc already includes bias (seeded in S_INIT)
    assign o_acc = acc;
    assign o_ch  = o_ch_r;
    assign o_y   = o_y_r;
    assign o_x   = o_x_r;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state <= S_IDLE;
            busy  <= 1'b0;
            done  <= 1'b0;
            oc <= 0; ic <= 0; khc <= 0; kwc <= 0; yc <= 0; xc <= 0;
            vld_d <= 1'b0; mac_vld_r <= 1'b0;
            o_vld <= 1'b0; o_ch_r <= 0; o_y_r <= 0; o_x_r <= 0;
        end else begin
            done <= 1'b0;
            case (state)
                S_IDLE: begin
                    busy <= 1'b0;
                    vld_d <= 1'b0;
                    mac_vld_r <= 1'b0;
                    if (start) begin
                        busy  <= 1'b1;
                        oc <= 0; yc <= 0; xc <= 0;
                        state <= S_INIT;
                    end
                end
                S_INIT: begin
                    ic <= 0; khc <= 0; kwc <= 0;
                    vld_d <= 1'b0;
                    mac_vld_r <= 1'b0;
                    o_ch_r <= oc; o_y_r <= yc; o_x_r <= xc;
                    state <= S_MAC;
                end
                S_MAC: begin
                    o_vld <= 1'b0;
                    vld_d <= 1'b1;
                    mac_vld_r <= vld_d && in_range_d;
                    if (!last_kw) begin
                        kwc <= kwc + 1'b1;
                    end else if (!last_kh) begin
                        kwc <= 0; khc <= khc + 1'b1;
                    end else if (!last_ci) begin
                        kwc <= 0; khc <= 0; ic <= ic + 1'b1;
                    end else begin
                        state <= S_DRAIN1;
                    end
                end
                S_DRAIN1: begin
                    vld_d <= 1'b0;
                    mac_vld_r <= vld_d && in_range_d;
                    state <= S_DRAIN2;
                end
                S_DRAIN2: begin
                    vld_d <= 1'b0;
                    mac_vld_r <= 1'b0;
                    // acc holds final value in S_PUSH; assert o_vld NOW so
                    // it is high for exactly one cycle while in S_PUSH
                    o_vld <= 1'b1;
                    state <= S_PUSH;
                end
                S_PUSH: begin
                    o_vld <= 1'b1;
                    if (o_rdy) begin
                        o_vld <= 1'b0;
                        if (last_x) begin
                            if (last_y) begin
                                if (last_oc) begin
                                    state <= S_FIN;
                                end else begin
                                    oc <= oc + 1'b1;
                                    yc <= 0; xc <= 0;
                                    state <= S_INIT;
                                end
                            end else begin
                                yc <= yc + 1'b1; xc <= 0;
                                state <= S_INIT;
                            end
                        end else begin
                            xc <= xc + 1'b1;
                            state <= S_INIT;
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

    // DSP48E2 MREG/PREG 패킹 및 포인터 갱신 (비동기 리셋 제거)
    always @(posedge clk) begin
        w_data_d   <= w_data;
        in_range_d <= in_range;
        mac_r      <= mac_val;

        if (state == S_IDLE && start) begin
            plane_size_r <= cfg_h * cfg_w;
            w_addr_cnt   <= {W_AW{1'b0}};
            oc_w_base    <= {W_AW{1'b0}};
        end else if (state == S_INIT) begin
            acc        <= b_data;          // accumulator seeded with bias
            w_addr_cnt <= oc_w_base;
        end else if (state == S_MAC) begin
            w_addr_cnt <= w_addr_cnt + 1'b1;
            if (mac_vld_r) acc <= acc + mac_r;
        end else if (state == S_DRAIN1 || state == S_DRAIN2) begin
            if (mac_vld_r) acc <= acc + mac_r;
        end else if (state == S_PUSH && o_rdy && last_x && last_y && !last_oc) begin
            oc_w_base <= w_addr_cnt;
        end
    end
endmodule
`default_nettype wire
