// tb_conv.sv — self-checking tests for conv_engine.
// (a) small synthetic 3->4 conv 6x6 vs gen/conv_small_golden.mem
// (b) real conv1 weights (64x3x3x3) on random 3x224x224 input vs
//     gen/conv1_golden.mem (full 64x224x224 output)
// Weight ROM contents come from the same .mem files the golden used.
`default_nettype none
module tb_conv;
    reg clk = 0, rst_n = 0;
    always #5 clk = ~clk;

    reg         start;
    wire        busy, done;
    reg  [15:0] cfg_ci, cfg_co, cfg_h, cfg_w;

    wire [25:0] in_addr;  wire signed [7:0]  in_data;
    wire [23:0] w_addr;   wire signed [7:0]  w_data;
    wire [9:0]  b_addr;   wire signed [31:0] b_data;

    wire        o_vld;
    wire [15:0] o_ch, o_y, o_x;
    wire signed [31:0] o_acc;

    conv_engine #(.WB(4), .IN_AW(26), .W_AW(24), .B_AW(10)) dut (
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
    reg signed [7:0]  input_mem [0:64*224*224-1];
    reg signed [7:0]  weight_mem [0:64*3*3*3-1];
    reg signed [31:0] bias_mem  [0:63];
    reg signed [31:0] golden    [0:64*224*224-1];

    // small synthetic ROMs
    reg signed [7:0]  s_input [0:3*6*6-1];
    reg signed [7:0]  s_weight [0:4*3*3*3-1];
    reg signed [31:0] s_bias  [0:3];
    reg signed [31:0] s_golden [0:4*6*6-1];

    // current test selection
    reg real_weights;

    assign in_data = real_weights ? input_mem[in_addr]  : s_input[in_addr];
    assign w_data  = real_weights ? weight_mem[w_addr]  : s_weight[w_addr];
    assign b_data  = real_weights ? bias_mem[b_addr]    : s_bias[b_addr];

    integer errors, n_out, cyc;
    reg [31:0] exp_addr;
    reg done_seen;

    // output checker: o stream is raster per channel: idx = (ch*H + y)*W + x
    always @(posedge clk) begin
        if (!rst_n) begin
            errors <= 0; n_out <= 0; cyc <= 0; done_seen <= 0;
        end else begin
            cyc <= cyc + 1;
            if (done) done_seen <= 1'b1;
            if (o_vld) begin
                if (real_weights)
                    exp_addr = ({16'd0, o_ch} * 16'd224 + {16'd0, o_y}) * 16'd224
                             + {16'd0, o_x};
                else
                    exp_addr = ({16'd0, o_ch} * 16'd6 + {16'd0, o_y}) * 16'd6
                             + {16'd0, o_x};
                if (o_acc !== (real_weights ? golden[exp_addr] : s_golden[exp_addr])) begin
                    errors <= errors + 1;
                    if (errors < 10)
                        $display("MISMATCH ch=%0d y=%0d x=%0d got=%0d exp=%0d",
                                 o_ch, o_y, o_x, o_acc,
                                 real_weights ? golden[exp_addr] : s_golden[exp_addr]);
                end
                n_out <= n_out + 1;
            end
        end
    end

    task run_test(input rw, input [15:0] ci, co, h, w, input [1023:0] name);
        integer limit;
        begin
            real_weights = rw;
            cfg_ci = ci; cfg_co = co; cfg_h = h; cfg_w = w;
            errors = 0; n_out = 0; cyc = 0; done_seen = 0;
            @(negedge clk);
            start = 1;
            @(negedge clk);
            start = 0;
            limit = 4 * co * h * w * (2 + 9 * ci) + 1000;
            while (!done_seen && cyc < limit) @(posedge clk);
            if (!done_seen) begin
                $display("FAIL: %0s timeout (n_out=%0d errors=%0d)", name, n_out, errors);
            end else if (errors == 0 && n_out == co * h * w) begin
                $display("PASS: %0s (%0d outputs, 0 errors, %0d cycles)", name, n_out, cyc);
            end else begin
                $display("FAIL: %0s (n_out=%0d errors=%0d)", name, n_out, errors);
            end
        end
    endtask

    initial begin
        $readmemh("../../RTL_Parameter/baseline/gen/conv1_input.mem", input_mem);
        $readmemh("../../RTL_Parameter/baseline/gen/conv1_golden.mem", golden);
        $readmemh("../../RTL_Parameter/baseline/20261207T122732547426Z/conv1_weights.mem", weight_mem);
        $readmemh("../../RTL_Parameter/baseline/20261207T122732547426Z/conv1_bias.mem", bias_mem);
        $readmemh("../../RTL_Parameter/baseline/gen/conv_small_input.mem", s_input);
        $readmemh("../../RTL_Parameter/baseline/gen/conv_small_weights.mem", s_weight);
        $readmemh("../../RTL_Parameter/baseline/gen/conv_small_bias.mem", s_bias);
        $readmemh("../../RTL_Parameter/baseline/gen/conv_small_golden.mem", s_golden);

        rst_n = 0; start = 0;
        repeat (3) @(negedge clk);
        rst_n = 1;
        @(negedge clk);

        run_test(0, 3, 4, 6, 6, "tb_conv small");
        run_test(1, 3, 64, 224, 224, "tb_conv conv1-real");
        $finish;
    end
endmodule
`default_nettype wire
