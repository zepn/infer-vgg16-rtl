// dbg6.sv — tb_e2e clone + per-layer dst-buffer snapshots for bisect.
// Dumps /tmp/dbg6_L<i>.txt at each S_LAYER_END (dst buffer, first size bytes)
// and /tmp/dbg6_input.txt after input load.
`default_nettype none
module dbg7;
    reg clk = 0, rst_n = 0;
    always #5 clk = ~clk;

    reg  start;
    wire busy, done;
    reg         cfg_wren;
    reg  [15:0] cfg_addr;
    reg  [31:0] cfg_wdata;
    reg         ld_en;
    reg  [13:0] ld_addr;
    reg  [7:0]  ld_data;
    reg  [13:0] rd_addr;
    wire [7:0]  rd_data;
    wire [31:0] out_size;
    wire [27:0] w_addr;
    wire [7:0]  w_data;
    wire [11:0] b_addr;
    wire [31:0] b_data;
    wire proto_err;

    acc_controller #(.MAX_LAYERS(16), .BUF_AW(14), .W_AW(28), .B_AW(12)) dut (
        .clk(clk), .rst_n(rst_n),
        .start(start), .busy(busy), .done(done),
        .cfg_wren(cfg_wren), .cfg_addr(cfg_addr), .cfg_wdata(cfg_wdata),
        .ld_en(ld_en), .ld_addr(ld_addr), .ld_data(ld_data),
        .rd_addr(rd_addr), .rd_data(rd_data), .out_size(out_size),
        .w_addr(w_addr), .w_data(w_data),
        .b_addr(b_addr), .b_data(b_data),
        .proto_err(proto_err)
    );

    // ---------------- per-layer weight/bias ROMs (same as tb_e2e) ----------------
    reg [7:0] w0 [0:8*3*3*3-1];    reg [31:0] b0 [0:7];
    reg [7:0] w1 [0:8*8*3*3-1];    reg [31:0] b1 [0:7];
    reg [7:0] w3 [0:16*8*3*3-1];   reg [31:0] b3 [0:15];
    reg [7:0] w5 [0:32*1024-1];    reg [31:0] b5 [0:31];
    reg [7:0] w6 [0:10*32-1];      reg [31:0] b6 [0:9];
    reg [7:0]  e2e_input [0:3*32*32-1];
    reg [7:0]  e2e_golden [0:9];

    wire [3:0] layer = dut.layer_idx;
    wire [2:0] lop   = dut.op;

    reg [7:0] w_mux;
    always @(*) begin
        case (layer)
            4'd0: w_mux = w0[w_addr[9:0]];
            4'd1: w_mux = w1[w_addr[10:0]];
            4'd3: w_mux = w3[w_addr[11:0]];
            4'd5: w_mux = w5[w_addr[15:0]];
            4'd6: w_mux = w6[w_addr[8:0]];
            default: w_mux = 8'h00;
        endcase
    end
    assign w_data = w_mux;

    reg [31:0] b_mux;
    always @(*) begin
        case (layer)
            4'd0: b_mux = b0[b_addr[2:0]];
            4'd1: b_mux = b1[b_addr[2:0]];
            4'd3: b_mux = b3[b_addr[3:0]];
            4'd5: b_mux = b5[b_addr[4:0]];
            4'd6: b_mux = b6[b_addr[3:0]];
            default: b_mux = 32'h0;
        endcase
    end
    assign b_data = b_mux;

    task cfg_write(input [15:0] a, input [31:0] d);
        begin
            @(negedge clk);
            cfg_wren = 1; cfg_addr = a; cfg_wdata = d;
            @(negedge clk);
            cfg_wren = 0;
        end
    endtask

    task cfg_layer(input [3:0] i, input [2:0] op, input relu, input byp,
                   input [15:0] ci, co, h, w,
                   input [31:0] mult, input [5:0] shift);
        begin
            cfg_write(16'd1 + 6*i + 0, {27'd0, byp, relu, op});
            cfg_write(16'd1 + 6*i + 1, {co, ci});
            cfg_write(16'd1 + 6*i + 2, {w, h});
            cfg_write(16'd1 + 6*i + 3, mult);
            cfg_write(16'd1 + 6*i + 4, {26'd0, shift});
            cfg_write(16'd1 + 6*i + 5, 32'd0);
        end
    endtask

    // ---------------- dump logic ----------------
    integer dsz [0:6];
    integer dumped [0:7];
    integer fd, k, li;

    task dump_layer(input integer idx);
        begin
            fd = $fopen($sformatf("/tmp/dbg6_L%0d.txt", idx), "w");
            for (k = 0; k < dsz[idx]; k = k + 1)
                if (dut.cur) $fwrite(fd, "%02x\n", dut.buf_a[k]);
                else         $fwrite(fd, "%02x\n", dut.buf_b[k]);
            $fclose(fd);
            $display("DUMP layer %0d size %0d cur=%b", idx, dsz[idx], dut.cur);
        end
    endtask

    always @(negedge clk) begin
        if (rst_n && (dut.state == 3'd4)) begin  // S_LAYER_END
            li = dut.layer_idx;
            if (!dumped[li]) begin
                dumped[li] = 1;
                dump_layer(li);
            end
        end
    end


    integer errors, cyc, i;
    // ---------------- pool event log (dbg8: in-data vs golden) ----------------
    integer ev;
    reg [7:0] gold_c1 [0:8191];
    reg [7:0] gold_c3 [0:4095];
    initial begin
        $readmemh("/tmp/gen_dumps/conv1.txt", gold_c1);
        $readmemh("/tmp/gen_dumps/conv3.txt", gold_c3);
    end
    wire [31:0] dbg_src = ({16'd0, dut.pool_plane} * {16'd0, dut.pool_plane_w})
                         + {16'd0, dut.pool_pix};
    wire [7:0]  dbg_exp = (dut.layer_idx == 4'd2) ? gold_c1[dbg_src[13:0]]
                                                  : gold_c3[dbg_src[13:0]];
    always @(posedge clk) begin
        if (rst_n && (dut.op == 3'd1)) begin  // OP_POOL
            if (dut.pool_in_vld && dut.pool_in_rdy)
                $fwrite(ev, "HS L%0d cyc=%0d plane=%0d pix=%0d src=%0d cur=%b ind=%02x exp=%02x r0=%02x r1=%02x r2=%02x cnt=%0d pst=%0d\n",
                        dut.layer_idx, cyc, dut.pool_plane, dut.pool_pix, dbg_src, dut.cur,
                        dut.pool_in_data, dbg_exp, dut.u_pool.r0, dut.u_pool.r1, dut.u_pool.r2,
                        dut.u_pool.cnt, dut.u_pool.state);
            if (dut.pool_out_vld)
                $fwrite(ev, "WR L%0d cyc=%0d plane=%0d oi=%0d addr=%0d data=%02x pix=%0d r0=%02x r1=%02x r2=%02x cur=%b pstate=%0d pst=%0d\n",
                        dut.layer_idx, cyc, dut.pool_plane, dut.pool_oi, dut.dst_waddr,
                        dut.pool_out_data, dut.pool_pix, dut.u_pool.r0, dut.u_pool.r1, dut.u_pool.r2,
                        dut.cur, dut.pool_state, dut.u_pool.state);
        end
    end

    reg [7:0] rd_val;
    reg done_seen;

    always @(posedge clk) begin
        if (!rst_n) begin cyc <= 0; done_seen <= 0; end
        else begin
            cyc <= cyc + 1;
            if (done) done_seen <= 1'b1;
        end
    end

    initial begin
        dsz[0]=8192; dsz[1]=8192; dsz[2]=2048; dsz[3]=4096;
        dsz[4]=1024; dsz[5]=32;   dsz[6]=10;
        for (i = 0; i < 8; i = i + 1) dumped[i] = 0;

        $readmemh("gen/e2e_input.mem", e2e_input);
        $readmemh("gen/e2e_golden.mem", e2e_golden);
        $readmemh("gen/e2e_conv0_weights.mem", w0);
        $readmemh("gen/e2e_conv0_bias.mem", b0);
        $readmemh("gen/e2e_conv1_weights.mem", w1);
        $readmemh("gen/e2e_conv1_bias.mem", b1);
        $readmemh("gen/e2e_conv3_weights.mem", w3);
        $readmemh("gen/e2e_conv3_bias.mem", b3);
        $readmemh("gen/e2e_fc5_weights.mem", w5);
        $readmemh("gen/e2e_fc5_bias.mem", b5);
        $readmemh("gen/e2e_fc6_weights.mem", w6);
        $readmemh("gen/e2e_fc6_bias.mem", b6);

        ev = $fopen("/tmp/dbg8_pool_events.log", "w");
        rst_n = 0; start = 0;
        cfg_wren = 0; ld_en = 0; rd_addr = 0;
        repeat (3) @(negedge clk);
        rst_n = 1;
        @(negedge clk);

        cfg_write(16'd0, 32'd7);
        cfg_layer(0, 3'd0, 1'b1, 1'b0, 16'd3,  16'd8,  16'd32, 16'd32, 32'd3,  6'd2);
        cfg_layer(1, 3'd0, 1'b1, 1'b0, 16'd8,  16'd8,  16'd32, 16'd32, 32'd5,  6'd3);
        cfg_layer(2, 3'd1, 1'b0, 1'b0, 16'd8,  16'd8,  16'd32, 16'd32, 32'd0,  6'd0);
        cfg_layer(3, 3'd0, 1'b1, 1'b0, 16'd8,  16'd16, 16'd16, 16'd16, 32'd7,  6'd3);
        cfg_layer(4, 3'd1, 1'b0, 1'b0, 16'd16, 16'd16, 16'd16, 16'd16, 32'd0,  6'd0);
        cfg_layer(5, 3'd2, 1'b1, 1'b0, 16'd1024, 16'd32, 16'd0, 16'd0, 32'd11, 6'd4);
        cfg_layer(6, 3'd2, 1'b0, 1'b1, 16'd32,  16'd10, 16'd0,  16'd0,  32'd0,  6'd0);

        for (i = 0; i < 3*32*32; i = i + 1) begin
            @(negedge clk);
            ld_en = 1; ld_addr = i[13:0]; ld_data = e2e_input[i];
            @(negedge clk);
            ld_en = 0;
        end

        // dump input buffer (buf_a)
        fd = $fopen("/tmp/dbg6_input.txt", "w");
        for (k = 0; k < 3*32*32; k = k + 1) $fwrite(fd, "%02x\n", dut.buf_a[k]);
        $fclose(fd);
        $display("DUMP input");

        @(negedge clk);
        start = 1;
        @(negedge clk);
        start = 0;

        while (!done_seen && cyc < 5_000_000) @(posedge clk);
        if (!done_seen) begin
            $display("FAIL: dbg6 timeout (cyc=%0d layer=%0d proto_err=%b)",
                     cyc, layer, proto_err);
            $finish;
        end
        @(negedge clk);

        errors = 0;
        for (i = 0; i < 10; i = i + 1) begin
            rd_addr = i[13:0];
            #1;
            rd_val = rd_data;
            if (rd_val !== e2e_golden[i]) begin
                errors = errors + 1;
                $display("MISMATCH out[%0d]=%02x exp=%02x", i, rd_val, e2e_golden[i]);
            end
        end
        if (errors == 0)
            $display("PASS: dbg6 (10/10, %0d cycles)", cyc);
        else
            $display("FAIL: dbg6 (%0d/10 mismatched)", errors);
        $fclose(ev);
        $finish;
    end
endmodule
`default_nettype wire
