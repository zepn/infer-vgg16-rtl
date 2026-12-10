// dbg_conv3: run small synthetic conv, dump every output to dump.txt
`default_nettype none
module dbg_conv3;
    reg clk=0, rst_n=0; always #5 clk=~clk;
    reg start; wire busy, done;
    reg [15:0] cfg_ci, cfg_co, cfg_h, cfg_w;
    wire [25:0] in_addr; wire signed [7:0]  in_data;
    wire [23:0] w_addr;  wire signed [7:0]  w_data;
    wire [9:0]  b_addr;  wire signed [31:0] b_data;
    wire o_vld; wire [15:0] o_ch, o_y, o_x; wire signed [31:0] o_acc;
    conv_engine #(.WB(4), .IN_AW(26), .W_AW(24), .B_AW(10)) dut (
        .clk(clk),.rst_n(rst_n),.start(start),.busy(busy),.done(done),
        .cfg_ci(cfg_ci),.cfg_co(cfg_co),.cfg_h(cfg_h),.cfg_w(cfg_w),
        .in_addr(in_addr),.in_data(in_data),
        .w_addr(w_addr),.w_data(w_data),
        .b_addr(b_addr),.b_data(b_data),
        .o_vld(o_vld),.o_rdy(1'b1),
        .o_ch(o_ch),.o_y(o_y),.o_x(o_x),.o_acc(o_acc));
    reg signed [7:0]  s_input [0:3*6*6-1];
    reg signed [7:0]  s_weight [0:4*3*3*3-1];
    reg signed [31:0] s_bias  [0:3];
    integer cyc, fd;
    initial begin
        $readmemh("gen/conv_small_input.mem", s_input);
        $readmemh("gen/conv_small_weights.mem", s_weight);
        $readmemh("gen/conv_small_bias.mem", s_bias);
        cfg_ci=3; cfg_co=4; cfg_h=6; cfg_w=6;
        rst_n=0; start=0; repeat(3) @(negedge clk); rst_n=1; @(negedge clk);
        start=1; @(negedge clk); start=0;
    end
    always @(posedge clk) begin
        if (!rst_n) cyc<=0;
        else begin
            cyc<=cyc+1;
            if (o_vld) begin
                fd = $fopen("/tmp/dump.txt","a");
                $fdisplay(fd, "%0d %0d %0d %0d", o_ch, o_y, o_x, o_acc);
                $fclose(fd);
            end
            if (done) begin $display("DONE cyc=%0d", cyc); $finish; end
            if (cyc>200000) begin $display("TIMEOUT"); $finish; end
        end
    end
endmodule
`default_nettype wire