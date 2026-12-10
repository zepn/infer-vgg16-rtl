`default_nettype none
module dbg_e2e;
    reg clk=0, rst_n=0; always #5 clk=~clk;
    reg start; wire busy, done;
    reg cfg_wren; reg [15:0] cfg_addr; reg [31:0] cfg_wdata;
    reg ld_en; reg [13:0] ld_addr; reg [7:0] ld_data;
    reg [13:0] rd_addr; wire [7:0] rd_data; wire [31:0] out_size;
    wire [27:0] w_addr; wire [7:0] w_data; wire [11:0] b_addr; wire [31:0] b_data;
    wire proto_err;
    acc_controller dut (.clk(clk),.rst_n(rst_n),.start(start),.busy(busy),.done(done),
      .cfg_wren(cfg_wren),.cfg_addr(cfg_addr),.cfg_wdata(cfg_wdata),
      .ld_en(ld_en),.ld_addr(ld_addr),.ld_data(ld_data),
      .rd_addr(rd_addr),.rd_data(rd_data),.out_size(out_size),
      .w_addr(w_addr),.w_data(w_data),.b_addr(b_addr),.b_data(b_data),.proto_err(proto_err));
    reg [7:0] w0 [0:215]; reg [31:0] b0 [0:7];
    assign w_data = w0[w_addr[9:0]];
    assign b_data = b0[b_addr[2:0]];
    task cw(input [15:0] a, input [31:0] d);
      begin @(negedge clk); cfg_wren=1; cfg_addr=a; cfg_wdata=d; @(negedge clk); cfg_wren=0; end
    endtask
    integer cyc; integer i;
    initial begin
        $readmemh("gen/e2e_conv0_weights.mem", w0);
        $readmemh("gen/e2e_conv0_bias.mem", b0);
        rst_n=0; start=0; cfg_wren=0; ld_en=0; rd_addr=0;
        repeat(3) @(negedge clk); rst_n=1; @(negedge clk);
        cw(0, 7);
        // layer0 conv 3->8 32x32
        cw(1, {27'd0,1'b0,1'b1,3'd0});
        cw(2, {16'd8,16'd3});
        cw(3, {16'd32,16'd32});
        cw(4, 32'd3);
        cw(5, {26'd0,6'd2});
        cw(6, 0);
        // load small input
        for (i=0;i<64;i=i+1) begin @(negedge clk); ld_en=1; ld_addr=i[13:0]; ld_data=i[7:0]; @(negedge clk); ld_en=0; end
        @(negedge clk); start=1; @(negedge clk); start=0;
    end
    integer last_vld;
    always @(posedge clk) begin
        if (!rst_n) begin cyc<=0; last_vld<=0; end
        else begin
            cyc<=cyc+1;
            if (dut.u_conv.o_vld && last_vld && (cyc-last_vld)>40)
                $display("CONV GAP %0d at cyc=%0d state=%0d oc=%0d ic=%0d yc=%0d xc=%0d khc=%0d kwc=%0d", cyc-last_vld, cyc, dut.u_conv.state, dut.u_conv.oc, dut.u_conv.ic, dut.u_conv.yc, dut.u_conv.xc, dut.u_conv.khc, dut.u_conv.kwc);
            if (dut.u_conv.o_vld) last_vld<=cyc;
        end
        if (cyc % 100000 == 0)
            $display("cyc=%0d state=%0d layer=%0d conv(state=%0d busy=%b done=%b oc=%0d ic=%0d yc=%0d xc=%0d) proto=%b",
              cyc, dut.state, dut.layer_idx, dut.u_conv.state, dut.u_conv.busy, dut.u_conv.done,
              dut.u_conv.oc, dut.u_conv.ic, dut.u_conv.yc, dut.u_conv.xc, proto_err);
        if (proto_err && cyc<200) $display("PROTO at cyc=%0d", cyc);
        if (done) begin $display("DONE cyc=%0d", cyc); $finish; end
        if (cyc > 400000) begin $display("TIMEOUT state=%0d", dut.state); $finish; end
    end
endmodule
`default_nettype wire
