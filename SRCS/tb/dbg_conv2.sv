`default_nettype none
module dbg_conv2;
    reg clk=0, rst_n=0; always #5 clk=~clk;
    reg start; wire busy, done;
    reg [15:0] cfg_ci, cfg_co, cfg_h, cfg_w;
    wire [25:0] in_addr; wire signed [7:0] in_data;
    wire [23:0] w_addr; wire signed [7:0] w_data;
    wire [9:0] b_addr; wire signed [31:0] b_data;
    wire o_vld; wire [15:0] o_ch, o_y, o_x; wire signed [31:0] o_acc;
    conv_engine #(.WB(4), .IN_AW(26), .W_AW(24), .B_AW(10)) dut (
        .clk(clk),.rst_n(rst_n),.start(start),.busy(busy),.done(done),
        .cfg_ci(cfg_ci),.cfg_co(cfg_co),.cfg_h(cfg_h),.cfg_w(cfg_w),
        .in_addr(in_addr),.in_data(in_data),.w_addr(w_addr),.w_data(w_data),
        .b_addr(b_addr),.b_data(b_data),
        .o_vld(o_vld),.o_rdy(1'b1),.o_ch(o_ch),.o_y(o_y),.o_x(o_x),.o_acc(o_acc));
    reg signed [7:0] input_mem [0:3*8*8-1];
    reg signed [7:0] weight_mem [0:4*3*3*3-1];
    reg signed [31:0] bias_mem [0:3];
    assign in_data=input_mem[in_addr]; assign w_data=weight_mem[w_addr]; assign b_data=bias_mem[b_addr];
    integer cyc; integer last_vld; integer gaps;
    initial begin
        $readmemh("gen/conv_small_input.mem", input_mem);
        $readmemh("gen/conv_small_weights.mem", weight_mem);
        $readmemh("gen/conv_small_bias.mem", bias_mem);
        cfg_ci=3; cfg_co=4; cfg_h=8; cfg_w=8;
        rst_n=0; start=0; repeat(3) @(negedge clk); rst_n=1; @(negedge clk);
        start=1; @(negedge clk); start=0;
    end
    always @(posedge clk) begin
        if (!rst_n) begin cyc<=0; last_vld<=0; gaps<=0; end
        else begin
            cyc<=cyc+1;
            if (o_vld) begin
                if (last_vld && (cyc - last_vld) > 30)
                    $display("GAP: %0d cycles between vld at cyc %0d and %0d (state=%0d)", cyc-last_vld, last_vld, cyc, dut.state);
                last_vld<=cyc;
            end
            if (done) begin $display("DONE cyc=%0d maxgap=%0d", cyc, gaps); $finish; end
            if (cyc>100000) begin $display("TIMEOUT"); $finish; end
        end
    end
    always @(posedge clk) if (o_vld && last_vld && (cyc-last_vld)>gaps) gaps<=cyc-last_vld;
endmodule
`default_nettype wire
