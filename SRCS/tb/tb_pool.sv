// tb_pool.sv — self-checking test for pool2x2 (8x10 plane, random signed data)
// Input driven combinationally from gen/pool_input.mem; compared against
// gen/pool_golden.mem (numpy 2x2/s2 signed max).
`default_nettype none
module tb_pool;
    localparam PH = 8, PW = 10;

    reg clk = 0, rst_n = 0;
    always #5 clk = ~clk;

    reg         start;
    wire        busy, done;
    reg         done_seen;
    reg  [15:0] cfg_h, cfg_w;
    wire        in_vld;
    wire        in_rdy;
    wire signed [7:0] in_data;
    wire        out_vld;
    wire        out_rdy;
    wire signed [7:0] out_data;

    pool2x2 dut (
        .clk(clk), .rst_n(rst_n),
        .start(start), .busy(busy), .done(done),
        .cfg_h(cfg_h), .cfg_w(cfg_w),
        .in_vld(in_vld), .in_rdy(in_rdy), .in_data(in_data),
        .out_vld(out_vld), .out_rdy(out_rdy), .out_data(out_data)
    );

    reg signed [7:0] in_mem   [0:PH*PW-1];
    reg signed [7:0] golden   [0:(PH/2)*(PW/2)-1];

    integer errors;
    reg [15:0] feed_idx, chk_idx;
    integer cyc, timeout;

    // Feed combinationally; in_data = in_mem[feed_idx], feed_idx advances on
    // each handshake (NBA), so the DUT captures exactly in_mem[feed_idx].
    // Output check samples out_data on the handshake edge; the previous
    // "registered sample" variant compared one cycle late and was wrong.
    always @(posedge clk) begin
        if (!rst_n) begin
            feed_idx <= 0;
            chk_idx  <= 0;
            errors   <= 0;
            cyc      <= 0;
            done_seen <= 1'b0;
        end else begin
            cyc <= cyc + 1;
            if (done) done_seen <= 1'b1;
            if (in_vld && in_rdy) feed_idx <= feed_idx + 1'b1;
            if (out_vld && out_rdy) begin
                if (out_data !== golden[chk_idx]) begin
                    errors <= errors + 1;
                    if (errors < 10)
                        $display("MISMATCH out[%0d]=%0d exp=%0d",
                                 chk_idx, out_data, golden[chk_idx]);
                end
                chk_idx <= chk_idx + 1'b1;
            end
        end
    end

    assign in_data  = in_mem[feed_idx];
    assign in_vld   = 1'b1;   // feed continuously; DUT back-pressures via in_rdy
    assign out_rdy  = 1'b1;

    initial begin
        $readmemh("../../RTL_Parameter/baseline/gen/pool_input.mem", in_mem);
        $readmemh("../../RTL_Parameter/baseline/gen/pool_golden.mem", golden);
        cfg_h = PH; cfg_w = PW;
        start = 0;
        repeat (3) @(negedge clk);
        rst_n = 1;
        @(negedge clk);
        start = 1;
        @(negedge clk);
        start = 0;
        // done is a 1-cycle pulse: poll it and require all outputs checked.
        while (!(done_seen && chk_idx == (PH/2)*(PW/2)) && cyc < 10000) begin
            @(posedge clk);
        end
        @(negedge clk);
        if (!(done_seen && chk_idx == (PH/2)*(PW/2))) begin
            $display("FAIL: tb_pool timeout (done_seen=%b chk=%0d)",
                     done_seen, chk_idx);
            $finish;
        end
        if (errors == 0 && chk_idx == (PH/2)*(PW/2) && feed_idx == PH*PW)
            $display("PASS: tb_pool (in=%0d out=%0d errors=0)", feed_idx, chk_idx);
        else
            $display("FAIL: tb_pool (in=%0d out=%0d errors=%0d)",
                     feed_idx, chk_idx, errors);
        $finish;
    end
endmodule
`default_nettype wire
