// tb_e2e.sv — scaled VGG pipeline through acc_controller (TOP).
// Config mirrors gen_golden.py "tb_e2e scaled pipeline":
//   conv0 3->8  32x32 relu mult=3  shift=2
//   conv1 8->8  32x32 relu mult=5  shift=3
//   pool0 8ch   32x32
//   conv3 8->16 16x16 relu mult=7  shift=3
//   pool1 16ch  16x16
//   fc5  1024->32  relu mult=11 shift=4
//   fc6  32->10   bypass (acc[7:0])
// Input from gen/e2e_input.mem; final 10 bytes compared to
// gen/e2e_golden.mem via the rd port.
`default_nettype none
module dbg_e2e2;
    reg clk = 0, rst_n = 0;
    always #5 clk = ~clk;

    reg  start;
    wire busy, done;

    // config write port
    reg         cfg_wren;
    reg  [15:0] cfg_addr;
    reg  [31:0] cfg_wdata;

    // input load port
    reg         ld_en;
    reg  [13:0] ld_addr;
    reg  [7:0]  ld_data;

    // result read port
    reg  [13:0] rd_addr;
    wire [7:0]  rd_data;
    wire [31:0] out_size;

    // weight/bias ROM ports
    wire [27:0] w_addr;
    wire [7:0]  w_data;
    wire [11:0] b_addr;
    wire [31:0] b_data;

    wire proto_err;

    // ---- per-layer dst-buffer snapshot (bisect aid) ----
    // At S_LAYER_END (state==3'd4, exactly one cycle) dump the destination
    // buffer region written by this layer: dst = cur ? buf_a : buf_b.
    integer df, di, dn;
    reg [255*8:1] fname;
    always @(negedge clk) begin
        if (rst_n && dut.state == 3'd4) begin
            case (dut.op)
                3'd0: dn = dut.l_co * dut.l_h * dut.l_w;
                3'd1: dn = dut.l_ci * (dut.l_h >> 1) * (dut.l_w >> 1);
                default: dn = dut.l_co;
            endcase
            $sformat(fname, "gen/dbg_l%0d.mem", dut.layer_idx);
            df = $fopen(fname, "w");
            for (di = 0; di < dn; di = di + 1)
                $fwrite(df, "%02x\n", dut.cur ? dut.buf_a[di] : dut.buf_b[di]);
            $fclose(df);
            $display("DUMP layer=%0d op=%0d n=%0d", dut.layer_idx, dut.op, dn);
        end
    end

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

    // ---------------- per-layer weight/bias ROMs ----------------
    reg [7:0] w0 [0:8*3*3*3-1];    reg [31:0] b0 [0:7];
    reg [7:0] w1 [0:8*8*3*3-1];    reg [31:0] b1 [0:7];
    reg [7:0] w3 [0:16*8*3*3-1];   reg [31:0] b3 [0:15];
    reg [7:0] w5 [0:32*1024-1];    reg [31:0] b5 [0:31];
    reg [7:0] w6 [0:10*32-1];      reg [31:0] b6 [0:9];

    // input + golden
    reg [7:0]  e2e_input [0:3*32*32-1];
    reg [7:0]  e2e_golden [0:9];

    // ROM mux by current layer (simulation-only hierarchical refs)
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

    // ---------------- config task ----------------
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

    integer errors, cyc, i;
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

        rst_n = 0; start = 0;
        cfg_wren = 0; ld_en = 0; rd_addr = 0;
        repeat (3) @(negedge clk);
        rst_n = 1;
        @(negedge clk);

        // program 7 layers
        cfg_write(16'd0, 32'd7);
        cfg_layer(0, 3'd0, 1'b1, 1'b0, 16'd3,  16'd8,  16'd32, 16'd32, 32'd3,  6'd2);
        cfg_layer(1, 3'd0, 1'b1, 1'b0, 16'd8,  16'd8,  16'd32, 16'd32, 32'd5,  6'd3);
        cfg_layer(2, 3'd1, 1'b0, 1'b0, 16'd8,  16'd8,  16'd32, 16'd32, 32'd0,  6'd0);
        cfg_layer(3, 3'd0, 1'b1, 1'b0, 16'd8,  16'd16, 16'd16, 16'd16, 32'd7,  6'd3);
        cfg_layer(4, 3'd1, 1'b0, 1'b0, 16'd16, 16'd16, 16'd16, 16'd16, 32'd0,  6'd0);
        cfg_layer(5, 3'd2, 1'b1, 1'b0, 16'd1024, 16'd32, 16'd0, 16'd0, 32'd11, 6'd4);
        cfg_layer(6, 3'd2, 1'b0, 1'b1, 16'd32,  16'd10, 16'd0,  16'd0,  32'd0,  6'd0);

        // load input image into buffer A
        for (i = 0; i < 3*32*32; i = i + 1) begin
            @(negedge clk);
            ld_en = 1; ld_addr = i[13:0]; ld_data = e2e_input[i];
            @(negedge clk);
            ld_en = 0;
        end

        // run
        @(negedge clk);
        start = 1;
        @(negedge clk);
        start = 0;

        while (!done_seen && cyc < 5_000_000) @(posedge clk);
        if (!done_seen) begin
            $display("FAIL: tb_e2e timeout (cyc=%0d layer=%0d proto_err=%b)",
                     cyc, layer, proto_err);
            $finish;
        end
        @(negedge clk);

        if (proto_err) begin
            $display("FAIL: tb_e2e proto_err set");
            $finish;
        end
        if (out_size !== 32'd10) begin
            $display("FAIL: tb_e2e out_size=%0d (expected 10)", out_size);
            $finish;
        end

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
            $display("PASS: tb_e2e (10/10 outputs match golden, %0d cycles)", cyc);
        else
            $display("FAIL: tb_e2e (%0d/10 mismatched)", errors);
        $finish;
    end
endmodule
`default_nettype wire
