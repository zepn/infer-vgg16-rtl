// tb_tssc_mini.sv - Minimal deterministic check of tssc_conv_engine.
// CI=16 (1 group), CO=2, H=W=4. ROM/golden in gen/mini_*.mem.
`default_nettype none
module tb_tssc_mini;
    localparam integer CI = 16, CO = 2, H = 4, W = 4;
    reg clk = 0; always #5 clk = ~clk;
    reg rst_n = 0, start = 0;
    reg [15:0] cfg_ci, cfg_co, cfg_h, cfg_w;
    wire [25:0] in_addr; reg signed [7:0] in_data;
    wire [23:0] w_addr;  reg [7:0] w_data;
    wire [9:0] b_addr;   reg signed [31:0] b_data;
    wire o_vld; wire [15:0] o_ch, o_y, o_x; wire signed [31:0] o_acc;

    tssc_conv_engine dut (.clk(clk), .rst_n(rst_n), .start(start), .busy(), .done(),
        .cfg_ci(cfg_ci), .cfg_co(cfg_co), .cfg_h(cfg_h), .cfg_w(cfg_w),
        .in_addr(in_addr), .in_data(in_data), .w_addr(w_addr), .w_data(w_data),
        .b_addr(b_addr), .b_data(b_data), .o_vld(o_vld), .o_rdy(1'b1),
        .o_ch(o_ch), .o_y(o_y), .o_x(o_x), .o_acc(o_acc));

    reg signed [7:0] in_rom [0:CI*H*W-1];
    reg [7:0] rom [0:CO*9*11-1];
    reg [31:0] bias [0:CO-1];
    reg signed [31:0] golden [0:CO*H*W-1];

    always @(*) in_data = in_rom[in_addr];
    always @(*) w_data = rom[w_addr];
    always @(*) b_data = bias[b_addr];

    integer cnt, nfail, idx, cap;
    initial begin
        $readmemh("../../RTL_Parameter/tssc/gen/mini_input.mem", in_rom);
        $readmemh("../../RTL_Parameter/tssc/gen/mini_rom.mem", rom);
        $readmemh("../../RTL_Parameter/tssc/gen/mini_bias.mem", bias);
        $readmemh("../../RTL_Parameter/tssc/gen/mini_golden.mem", golden);

        cfg_ci = CI; cfg_co = CO; cfg_h = H; cfg_w = W;
        repeat (3) @(negedge clk); rst_n = 1; @(negedge clk);
        start = 1; @(negedge clk); start = 0;

        cnt = 0; nfail = 0; cap = 0;
        while (cap < CO*H*W && cnt < 100000) begin
            @(posedge clk); cnt = cnt + 1;
            if (o_vld) begin
                idx = o_ch*H*W + o_y*W + o_x;
                cap = cap + 1;
                if (o_acc !== golden[idx]) begin
                    nfail = nfail + 1;
                    if (nfail <= 6)
                        $display("MISMATCH ch=%0d y=%0d x=%0d got=%0d exp=%0d",
                                 o_ch, o_y, o_x, o_acc, golden[idx]);
                end
            end
        end
        $display("mini: cap=%0d nfail=%0d cnt=%0d -> %s",
                 cap, nfail, cnt, (nfail==0 && cap==CO*H*W) ? "PASS" : "FAIL");
        $finish;
    end
endmodule
`default_nettype wire
