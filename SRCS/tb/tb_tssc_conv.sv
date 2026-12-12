// tb_tssc_conv.sv - Verify tssc_conv_engine against dense golden on real
// conv2 weights from quantized_parameters.npz (exported by py/tssc_encode.py).
//
// Layer: conv2, ci=64, co=64, input 8x8, pad 1, stride 1, 3x3.
// Compares every output accumulator (o_ch,o_y,o_x) against
// gen/conv2_golden_acc.mem (Python dense convolution, 32-bit wrap).
`default_nettype none
module tb_tssc_conv;
    localparam integer CI = 64;
    localparam integer CO = 64;
    localparam integer H  = 8;
    localparam integer W  = 8;
    localparam integer NG = CI / 16;          // 4 channel groups
    localparam integer IN_BYTES  = CI * H * W;
    localparam integer OUT_WORDS = CO * H * W;
    localparam integer ROM_BYTES = CO * 9 * NG * 11;  // 11 bytes per group
    // conv2: 64*9*4*11 = 25344

    reg clk = 0;
    always #5 clk = ~clk;

    reg start;
    reg rst_n;
    wire busy, done;

    reg [15:0] cfg_ci, cfg_co, cfg_h, cfg_w;

    wire [25:0] in_addr;
    reg  signed [7:0] in_data;
    wire [23:0] w_addr;
    reg  [7:0]  w_data;
    wire [9:0]  b_addr;
    reg  signed [31:0] b_data;

    wire o_vld;
    wire [15:0] o_ch, o_y, o_x;
    wire signed [31:0] o_acc;

    tssc_conv_engine #(.IN_AW(26), .W_AW(24), .B_AW(10)) dut (
        .clk(clk), .rst_n(rst_n),
        .start(start), .busy(busy), .done(done),
        .cfg_ci(cfg_ci), .cfg_co(cfg_co), .cfg_h(cfg_h), .cfg_w(cfg_w),
        .in_addr(in_addr), .in_data(in_data),
        .w_addr(w_addr), .w_data(w_data),
        .b_addr(b_addr), .b_data(b_data),
        .o_vld(o_vld), .o_rdy(1'b1),
        .o_ch(o_ch), .o_y(o_y), .o_x(o_x), .o_acc(o_acc)
    );

    // ROMs
    reg [7:0] in_rom  [0:IN_BYTES-1];
    reg [7:0] rom     [0:ROM_BYTES-1];
    reg [31:0] bias   [0:CO-1];
    reg signed [31:0] golden [0:OUT_WORDS-1];

    // capture
    reg signed [31:0] cap [0:OUT_WORDS-1];

    // zero-latency ROM muxes
    always @(*) in_data = in_rom[in_addr];
    always @(*) w_data  = rom[w_addr];
    always @(*) b_data  = bias[b_addr];

    integer errors, total, cap_i, fd;
    integer idx;

    initial begin
        $readmemh("../../RTL_Parameter/tssc/gen/conv2_test_input.mem", in_rom);
        $readmemh("../../RTL_Parameter/tssc/gen/conv2_tssc_rom.mem",   rom);
        $readmemh("../../RTL_Parameter/tssc/gen/conv2_bias.mem",       bias);
        $readmemh("../../RTL_Parameter/tssc/gen/conv2_golden_acc.mem", golden);

        rst_n = 0; start = 0;
        cfg_ci = CI; cfg_co = CO; cfg_h = H; cfg_w = W;
        repeat (3) @(negedge clk);
        rst_n = 1;
        @(negedge clk);

        // run
        start = 1;
        @(negedge clk);
        start = 0;

        // capture outputs with a cycle budget
        cap_i = 0;
        idx = 0;
        while (cap_i < OUT_WORDS && idx < 20_000_000) begin
            @(posedge clk);
            idx = idx + 1;
            if (o_vld) begin
                cap[o_ch * H * W + o_y * W + o_x] = o_acc;
                cap_i = cap_i + 1;
            end
            if (done) begin
                // engine finished; if we still miss outputs, break
                if (cap_i >= OUT_WORDS) ;
            end
        end
        $display("capture done: cap_i=%0d idx=%0d", cap_i, idx);

        // compare
        errors = 0; total = 0;
        for (idx = 0; idx < OUT_WORDS; idx = idx + 1) begin
            total = total + 1;
            if (cap[idx] !== golden[idx]) begin
                errors = errors + 1;
                if (errors <= 10)
                    $display("MISMATCH idx=%0d got=%08h exp=%08h",
                             idx, cap[idx], golden[idx]);
            end
        end
        $display("tb_tssc_conv: total=%0d errors=%0d -> %s",
                 total, errors, (errors == 0) ? "PASS" : "FAIL");
        $finish;
    end
endmodule
`default_nettype wire
