// tb_fc.sv — self-checking test for fc_engine (synthetic NI=64, NO=16,
// 8-bit weights) vs gen/fc_golden.mem.
`default_nettype none
module tb_fc;
    reg clk = 0, rst_n = 0;
    always #5 clk = ~clk;

    reg         start;
    wire        busy, done;
    reg  [15:0] cfg_ni, cfg_no;

    wire [15:0] i_addr;  wire signed [7:0]  i_data;
    wire [27:0] w_addr;  wire signed [7:0]  w_data;
    wire [11:0] b_addr;  wire signed [31:0] b_data;

    wire        o_vld;
    wire [15:0] o_ch;
    wire signed [31:0] o_acc;

    fc_engine #(.WB(8), .I_AW(16), .W_AW(28), .B_AW(12)) dut (
        .clk(clk), .rst_n(rst_n),
        .start(start), .busy(busy), .done(done),
        .cfg_ni(cfg_ni), .cfg_no(cfg_no),
        .i_addr(i_addr), .i_data(i_data),
        .w_addr(w_addr), .w_data(w_data),
        .b_addr(b_addr), .b_data(b_data),
        .o_vld(o_vld), .o_rdy(1'b1),
        .o_ch(o_ch), .o_acc(o_acc)
    );

    reg signed [7:0]  input_mem [0:63];
    reg signed [7:0]  weight_mem [0:16*64-1];
    reg signed [31:0] bias_mem  [0:15];
    reg signed [31:0] golden    [0:15];

    assign i_data = input_mem[i_addr];
    assign w_data = weight_mem[w_addr];
    assign b_data = bias_mem[b_addr];

    integer errors, n_out, cyc;
    reg done_seen;

    always @(posedge clk) begin
        if (!rst_n) begin
            errors <= 0; n_out <= 0; cyc <= 0; done_seen <= 0;
        end else begin
            cyc <= cyc + 1;
            if (done) done_seen <= 1'b1;
            if (o_vld) begin
                if (o_acc !== golden[o_ch]) begin
                    errors <= errors + 1;
                    if (errors < 10)
                        $display("MISMATCH o=%0d got=%0d exp=%0d",
                                 o_ch, o_acc, golden[o_ch]);
                end
                n_out <= n_out + 1;
            end
        end
    end

    initial begin
        $readmemh("../../RTL_Parameter/baseline/gen/fc_input.mem", input_mem);
        $readmemh("../../RTL_Parameter/baseline/gen/fc_weights.mem", weight_mem);
        $readmemh("../../RTL_Parameter/baseline/gen/fc_bias.mem", bias_mem);
        $readmemh("../../RTL_Parameter/baseline/gen/fc_golden.mem", golden);

        cfg_ni = 16'd64; cfg_no = 16'd16;
        rst_n = 0; start = 0;
        repeat (3) @(negedge clk);
        rst_n = 1;
        @(negedge clk);
        start = 1;
        @(negedge clk);
        start = 0;

        while (!done_seen && cyc < 100000) @(posedge clk);
        if (!done_seen)
            $display("FAIL: tb_fc timeout (n_out=%0d errors=%0d)", n_out, errors);
        else if (errors == 0 && n_out == 16)
            $display("PASS: tb_fc (16 outputs, 0 errors, %0d cycles)", cyc);
        else
            $display("FAIL: tb_fc (n_out=%0d errors=%0d)", n_out, errors);
        $finish;
    end
endmodule
`default_nettype wire
