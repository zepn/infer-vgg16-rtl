// tb_e2e.sv — scaled VGG pipeline through acc_controller (TOP) with detailed verification report.
// Config mirrors gen_golden.py "tb_e2e scaled pipeline":
//   Layer 0: conv0 3->8   32x32 relu mult=3  shift=2
//   Layer 1: conv1 8->8   32x32 relu mult=5  shift=3
//   Layer 2: pool0 8ch    32x32
//   Layer 3: conv3 8->16  16x16 relu mult=7  shift=3
//   Layer 4: pool1 16ch   16x16
//   Layer 5: fc5   1024->32 relu mult=11 shift=4
//   Layer 6: fc6   32->10   bypass (acc[7:0])
`default_nettype none
module tb_e2e;
    localparam real CLK_PERIOD_NS = 10.0;       // #5 half-period -> 10ns (100 MHz)
    localparam integer NUM_LAYERS = 7;
    localparam integer IN_BYTES   = 3 * 32 * 32; // 3,072 bytes
    localparam integer OUT_CLASSES = 10;
    // Scaled VGG MAC count:
    // conv0(221,184) + conv1(589,824) + conv3(294,912) + fc5(32,768) + fc6(320) = 1,139,008 MACs
    localparam real TOTAL_MACS    = 1139008.0;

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

    // input + golden + captured RTL outputs
    reg [7:0] e2e_input   [0:IN_BYTES-1];
    reg [7:0] e2e_golden  [0:OUT_CLASSES-1];
    reg [7:0] rtl_capture [0:OUT_CLASSES-1];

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

    // ---------------- config tasks ----------------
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

    // ---------------- cycle & layer profiling monitors ----------------
    integer errors, cyc, i, log_fd;
    integer cfg_start_cyc, cfg_end_cyc;
    integer load_start_cyc, load_end_cyc;
    integer infer_start_cyc, infer_end_cyc;
    integer infer_cycles, cfg_cycles, load_cycles;

    reg        done_seen;
    reg        in_infer;
    reg  [3:0] prev_layer;
    integer    layer_start_cyc [0:NUM_LAYERS-1];
    integer    layer_end_cyc   [0:NUM_LAYERS-1];
    reg        layer_visited   [0:NUM_LAYERS-1];
    reg        layer_closed    [0:NUM_LAYERS-1];
    integer    w_rom_reads     [0:NUM_LAYERS-1];
    reg [27:0] prev_w_addr;

    always @(posedge clk) begin
        if (!rst_n) begin
            cyc        <= 0;
            done_seen  <= 0;
            in_infer   <= 0;
            prev_layer <= 4'd15;
            prev_w_addr <= 28'hfffffff;
        end else begin
            cyc <= cyc + 1;

            if (start && !in_infer) begin
                in_infer                <= 1'b1;
                infer_start_cyc         <= cyc;
                prev_layer              <= layer;
                if (layer < NUM_LAYERS) begin
                    layer_start_cyc[layer] <= cyc;
                    layer_visited[layer]   <= 1'b1;
                end
            end else if (in_infer) begin
                // Track ROM read activity per layer
                if (layer < NUM_LAYERS && w_addr !== prev_w_addr) begin
                    w_rom_reads[layer] <= w_rom_reads[layer] + 1;
                    prev_w_addr        <= w_addr;
                end

                // Track layer transitions
                if (layer !== prev_layer) begin
                    if (prev_layer < NUM_LAYERS && !layer_closed[prev_layer]) begin
                        layer_end_cyc[prev_layer] <= cyc;
                        layer_closed[prev_layer]  <= 1'b1;
                    end
                    if (layer < NUM_LAYERS) begin
                        layer_start_cyc[layer] <= cyc;
                        layer_visited[layer]   <= 1'b1;
                        prev_layer             <= layer;
                    end
                end

                // Capture inference completion
                if (done) begin
                    done_seen     <= 1'b1;
                    in_infer      <= 1'b0;
                    infer_end_cyc <= cyc;
                    if (prev_layer < NUM_LAYERS && !layer_closed[prev_layer]) begin
                        layer_end_cyc[prev_layer] <= cyc;
                        layer_closed[prev_layer]  <= 1'b1;
                    end
                end
            end
        end
    end

    // ---------------- summary & table printing helper ----------------
    integer l_cyc, max_abs_diff, abs_diff, diff_signed;
    integer in_nz_cnt, in_min_u, in_max_u;
    integer gold_top1_idx, rtl_top1_idx;
    reg signed [7:0] gold_top1_val, rtl_top1_val;
    real infer_us, mops;

    task print_layer_row(
        input integer lid,
        input [8*8-1:0]  lname,
        input [8*8-1:0]  lop_str,
        input [14*8-1:0] lshape_str
    );
        integer d_cyc;
        real t_us, pct;
        begin
            if (layer_visited[lid])
                d_cyc = layer_end_cyc[lid] - layer_start_cyc[lid];
            else
                d_cyc = 0;
            t_us = (d_cyc * CLK_PERIOD_NS) / 1000.0;
            pct  = (infer_cycles > 0) ? (100.0 * d_cyc / infer_cycles) : 0.0;
            $display("   %1d   | %-8s | %-8s | %-14s | %8d | %8d | %8d | %7.2f | %5.1f%%",
                     lid, lname, lop_str, lshape_str,
                     layer_start_cyc[lid], layer_end_cyc[lid], d_cyc, t_us, pct);
            $fdisplay(log_fd, "   %1d   | %-8s | %-8s | %-14s | %8d | %8d | %8d | %7.2f | %5.1f%%",
                      lid, lname, lop_str, lshape_str,
                      layer_start_cyc[lid], layer_end_cyc[lid], d_cyc, t_us, pct);
        end
    endtask

    initial begin
        log_fd = $fopen("tb_e2e_verify.log", "w");

        $readmemh("../../RTL_Parameter/baseline/gen/e2e_input.mem", e2e_input);
        $readmemh("../../RTL_Parameter/baseline/gen/e2e_golden.mem", e2e_golden);
        $readmemh("../../RTL_Parameter/baseline/gen/e2e_conv0_weights.mem", w0);
        $readmemh("../../RTL_Parameter/baseline/gen/e2e_conv0_bias.mem", b0);
        $readmemh("../../RTL_Parameter/baseline/gen/e2e_conv1_weights.mem", w1);
        $readmemh("../../RTL_Parameter/baseline/gen/e2e_conv1_bias.mem", b1);
        $readmemh("../../RTL_Parameter/baseline/gen/e2e_conv3_weights.mem", w3);
        $readmemh("../../RTL_Parameter/baseline/gen/e2e_conv3_bias.mem", b3);
        $readmemh("../../RTL_Parameter/baseline/gen/e2e_fc5_weights.mem", w5);
        $readmemh("../../RTL_Parameter/baseline/gen/e2e_fc5_bias.mem", b5);
        $readmemh("../../RTL_Parameter/baseline/gen/e2e_fc6_weights.mem", w6);
        $readmemh("../../RTL_Parameter/baseline/gen/e2e_fc6_bias.mem", b6);

        for (i = 0; i < NUM_LAYERS; i = i + 1) begin
            layer_start_cyc[i] = 0;
            layer_end_cyc[i]   = 0;
            layer_visited[i]   = 1'b0;
            layer_closed[i]    = 1'b0;
            w_rom_reads[i]     = 0;
        end

        // Input tensor statistics
        in_nz_cnt = 0;
        in_min_u  = 255;
        in_max_u  = 0;
        for (i = 0; i < IN_BYTES; i = i + 1) begin
            if (e2e_input[i] !== 8'h00) in_nz_cnt = in_nz_cnt + 1;
            if (e2e_input[i] < in_min_u) in_min_u = e2e_input[i];
            if (e2e_input[i] > in_max_u) in_max_u = e2e_input[i];
        end

        rst_n = 0; start = 0;
        cfg_wren = 0; ld_en = 0; rd_addr = 0;
        repeat (3) @(negedge clk);
        rst_n = 1;
        @(negedge clk);

        // 1) Program 7 layers
        cfg_start_cyc = cyc;
        cfg_write(16'd0, 32'd7);
        cfg_layer(0, 3'd0, 1'b1, 1'b0, 16'd3,    16'd8,  16'd32, 16'd32, 32'd3,  6'd2);
        cfg_layer(1, 3'd0, 1'b1, 1'b0, 16'd8,    16'd8,  16'd32, 16'd32, 32'd5,  6'd3);
        cfg_layer(2, 3'd1, 1'b0, 1'b0, 16'd8,    16'd8,  16'd32, 16'd32, 32'd0,  6'd0);
        cfg_layer(3, 3'd0, 1'b1, 1'b0, 16'd8,    16'd16, 16'd16, 16'd16, 32'd7,  6'd3);
        cfg_layer(4, 3'd1, 1'b0, 1'b0, 16'd16,   16'd16, 16'd16, 16'd16, 32'd0,  6'd0);
        cfg_layer(5, 3'd2, 1'b1, 1'b0, 16'd1024, 16'd32, 16'd0,  16'd0,  32'd11, 6'd4);
        cfg_layer(6, 3'd2, 1'b0, 1'b1, 16'd32,   16'd10, 16'd0,  16'd0,  32'd0,  6'd0);
        cfg_end_cyc = cyc;

        // 2) Load input image into buffer A
        load_start_cyc = cyc;
        for (i = 0; i < IN_BYTES; i = i + 1) begin
            @(negedge clk);
            ld_en = 1; ld_addr = i[13:0]; ld_data = e2e_input[i];
            @(negedge clk);
            ld_en = 0;
        end
        load_end_cyc = cyc;

        // 3) Run inference
        @(negedge clk);
        start = 1;
        @(negedge clk);
        start = 0;

        while (!done_seen && cyc < 5_000_000) @(posedge clk);

        $display("==========================================================================================");
        $fdisplay(log_fd, "==========================================================================================");
        $display(" [TB_E2E] SCALED VGG16 PIPELINE BIT-TRUE VERIFICATION REPORT");
        $fdisplay(log_fd, " [TB_E2E] SCALED VGG16 PIPELINE BIT-TRUE VERIFICATION REPORT");
        $display("==========================================================================================");
        $fdisplay(log_fd, "==========================================================================================");
        $display(" Clock Period   : %.2f ns (%.1f MHz) | Programmed Layers : %0d",
                 CLK_PERIOD_NS, 1000.0 / CLK_PERIOD_NS, NUM_LAYERS);
        $fdisplay(log_fd, " Clock Period   : %.2f ns (%.1f MHz) | Programmed Layers : %0d",
                  CLK_PERIOD_NS, 1000.0 / CLK_PERIOD_NS, NUM_LAYERS);
        $display(" Input Stimulus : e2e_input.mem (%0d bytes | Non-Zero: %0d/%0d | Min: 0x%02x, Max: 0x%02x)",
                 IN_BYTES, in_nz_cnt, IN_BYTES, in_min_u[7:0], in_max_u[7:0]);
        $fdisplay(log_fd, " Input Stimulus : e2e_input.mem (%0d bytes | Non-Zero: %0d/%0d | Min: 0x%02x, Max: 0x%02x)",
                  IN_BYTES, in_nz_cnt, IN_BYTES, in_min_u[7:0], in_max_u[7:0]);
        $display(" Golden Vector  : e2e_golden.mem (%0d classes, INT8 bypass output)", OUT_CLASSES);
        $fdisplay(log_fd, " Golden Vector  : e2e_golden.mem (%0d classes, INT8 bypass output)", OUT_CLASSES);

        if (!done_seen) begin
            $display("------------------------------------------------------------------------------------------");
            $display(" FAIL: tb_e2e TIMEOUT at cyc=%0d (stuck at layer=%0d, op=%0d, busy=%b, proto_err=%b)",
                     cyc, layer, lop, busy, proto_err);
            $fdisplay(log_fd, " FAIL: tb_e2e TIMEOUT at cyc=%0d (stuck at layer=%0d, op=%0d, busy=%b, proto_err=%b)",
                      cyc, layer, lop, busy, proto_err);
            $fclose(log_fd);
            $finish;
        end
        @(negedge clk);

        cfg_cycles   = cfg_end_cyc - cfg_start_cyc;
        load_cycles  = load_end_cyc - load_start_cyc;
        infer_cycles = infer_end_cyc - infer_start_cyc;
        infer_us     = (infer_cycles * CLK_PERIOD_NS) / 1000.0;
        mops         = (infer_us > 0.0) ? ((2.0 * TOTAL_MACS) / infer_us) : 0.0;

        // ---------------- Section 1: Layer-by-Layer Execution Breakdown ----------------
        $display("\n [1] LAYER-BY-LAYER EXECUTION PROFILE (Inference Window: cyc %0d -> %0d)",
                 infer_start_cyc, infer_end_cyc);
        $fdisplay(log_fd, "\n [1] LAYER-BY-LAYER EXECUTION PROFILE (Inference Window: cyc %0d -> %0d)",
                  infer_start_cyc, infer_end_cyc);
        $display(" -----------------------------------------------------------------------------------------");
        $fdisplay(log_fd, " -----------------------------------------------------------------------------------------");
        $display("  Layer | Name     | Op Type  | Tensor Spec    | Start    | End      | Cycles   | Time(us)| Share");
        $fdisplay(log_fd, "  Layer | Name     | Op Type  | Tensor Spec    | Start    | End      | Cycles   | Time(us)| Share");
        $display(" -----------------------------------------------------------------------------------------");
        $fdisplay(log_fd, " -----------------------------------------------------------------------------------------");

        print_layer_row(0, "conv0", "CONV3x3", "3->8   32x32");
        print_layer_row(1, "conv1", "CONV3x3", "8->8   32x32");
        print_layer_row(2, "pool0", "POOL2x2", "8ch    32->16");
        print_layer_row(3, "conv3", "CONV3x3", "8->16  16x16");
        print_layer_row(4, "pool1", "POOL2x2", "16ch   16->8");
        print_layer_row(5, "fc5",   "FC_RELU", "1024->32");
        print_layer_row(6, "fc6",   "FC_BYP",  "32->10");

        $display(" -----------------------------------------------------------------------------------------");
        $fdisplay(log_fd, " -----------------------------------------------------------------------------------------");

        // ---------------- Section 2: Protocol & Output Size Check ----------------
        $display("\n [2] CONTROLLER STATUS & HANDSHAKE CHECK");
        $fdisplay(log_fd, "\n [2] CONTROLLER STATUS & HANDSHAKE CHECK");
        $display(" -----------------------------------------------------------------------------------------");
        $fdisplay(log_fd, " -----------------------------------------------------------------------------------------");
        $display("  proto_err : %b (Expected: 0) | busy : %b (Expected: 0) | out_size : %0d (Expected: %0d)",
                 proto_err, busy, out_size, OUT_CLASSES);
        $fdisplay(log_fd, "  proto_err : %b (Expected: 0) | busy : %b (Expected: 0) | out_size : %0d (Expected: %0d)",
                  proto_err, busy, out_size, OUT_CLASSES);

        if (proto_err || (out_size !== OUT_CLASSES)) begin
            $display(" FAIL: Controller protocol/size check failed!");
            $fdisplay(log_fd, " FAIL: Controller protocol/size check failed!");
            $fclose(log_fd);
            $finish;
        end

        // ---------------- Section 3: Bit-True Output Comparison ----------------
        $display("\n [3] CLASS-BY-CLASS OUTPUT COMPARISON (Golden vs RTL rd_data)");
        $fdisplay(log_fd, "\n [3] CLASS-BY-CLASS OUTPUT COMPARISON (Golden vs RTL rd_data)");
        $display(" -----------------------------------------------------------------------------------------");
        $fdisplay(log_fd, " -----------------------------------------------------------------------------------------");
        $display("  Class | Golden (Hex / Unsigned / Signed) | RTL    (Hex / Unsigned / Signed) | Diff | Status");
        $fdisplay(log_fd, "  Class | Golden (Hex / Unsigned / Signed) | RTL    (Hex / Unsigned / Signed) | Diff | Status");
        $display(" -----------------------------------------------------------------------------------------");
        $fdisplay(log_fd, " -----------------------------------------------------------------------------------------");

        errors        = 0;
        max_abs_diff  = 0;
        gold_top1_idx = 0;
        rtl_top1_idx  = 0;
        gold_top1_val = $signed(e2e_golden[0]);
        rtl_top1_val  = 8'sh80;

        for (i = 0; i < OUT_CLASSES; i = i + 1) begin
            rd_addr = i[13:0];
            #1;
            rtl_capture[i] = rd_data;

            diff_signed = $signed({1'b0, rtl_capture[i]}) - $signed({1'b0, e2e_golden[i]});
            abs_diff    = (diff_signed < 0) ? -diff_signed : diff_signed;
            if (abs_diff > max_abs_diff) max_abs_diff = abs_diff;

            if ($signed(e2e_golden[i]) > gold_top1_val) begin
                gold_top1_val = $signed(e2e_golden[i]);
                gold_top1_idx = i;
            end
            if ($signed(rtl_capture[i]) > rtl_top1_val) begin
                rtl_top1_val = $signed(rtl_capture[i]);
                rtl_top1_idx = i;
            end

            if (rtl_capture[i] !== e2e_golden[i]) begin
                errors = errors + 1;
                $display("    %2d  |   0x%02x  /   %3d    /   %4d     |   0x%02x  /   %3d    /   %4d     | %4d | MISMATCH",
                         i, e2e_golden[i], e2e_golden[i], $signed(e2e_golden[i]),
                         rtl_capture[i], rtl_capture[i], $signed(rtl_capture[i]), diff_signed);
                $fdisplay(log_fd, "    %2d  |   0x%02x  /   %3d    /   %4d     |   0x%02x  /   %3d    /   %4d     | %4d | MISMATCH",
                          i, e2e_golden[i], e2e_golden[i], $signed(e2e_golden[i]),
                          rtl_capture[i], rtl_capture[i], $signed(rtl_capture[i]), diff_signed);
            end else begin
                $display("    %2d  |   0x%02x  /   %3d    /   %4d     |   0x%02x  /   %3d    /   %4d     |    0 | MATCH",
                         i, e2e_golden[i], e2e_golden[i], $signed(e2e_golden[i]),
                         rtl_capture[i], rtl_capture[i], $signed(rtl_capture[i]));
                $fdisplay(log_fd, "    %2d  |   0x%02x  /   %3d    /   %4d     |   0x%02x  /   %3d    /   %4d     |    0 | MATCH",
                          i, e2e_golden[i], e2e_golden[i], $signed(e2e_golden[i]),
                          rtl_capture[i], rtl_capture[i], $signed(rtl_capture[i]));
            end
        end
        $display(" -----------------------------------------------------------------------------------------");
        $fdisplay(log_fd, " -----------------------------------------------------------------------------------------");

        // ---------------- Section 4: Final Summary & Performance ----------------
        $display("\n [4] PERFORMANCE & FINAL VERIFICATION SUMMARY");
        $fdisplay(log_fd, "\n [4] PERFORMANCE & FINAL VERIFICATION SUMMARY");
        $display(" -----------------------------------------------------------------------------------------");
        $fdisplay(log_fd, " -----------------------------------------------------------------------------------------");
        $display("  Top-1 Prediction       : Golden Class %0d (score=%4d) vs RTL Class %0d (score=%4d) -> %s",
                 gold_top1_idx, gold_top1_val, rtl_top1_idx, rtl_top1_val,
                 (gold_top1_idx == rtl_top1_idx) ? "MATCH" : "MISMATCH");
        $fdisplay(log_fd, "  Top-1 Prediction       : Golden Class %0d (score=%4d) vs RTL Class %0d (score=%4d) -> %s",
                  gold_top1_idx, gold_top1_val, rtl_top1_idx, rtl_top1_val,
                  (gold_top1_idx == rtl_top1_idx) ? "MATCH" : "MISMATCH");
        $display("  Bit-True Accuracy      : %0d / %0d matched (Mismatch Count: %0d, Max Abs Error: %0d)",
                 OUT_CLASSES - errors, OUT_CLASSES, errors, max_abs_diff);
        $fdisplay(log_fd, "  Bit-True Accuracy      : %0d / %0d matched (Mismatch Count: %0d, Max Abs Error: %0d)",
                  OUT_CLASSES - errors, OUT_CLASSES, errors, max_abs_diff);
        $display("  Cycle Breakdown        : Config=%0d cyc | Input Load=%0d cyc | Pure Inference=%0d cyc (Total=%0d cyc)",
                 cfg_cycles, load_cycles, infer_cycles, cyc);
        $fdisplay(log_fd, "  Cycle Breakdown        : Config=%0d cyc | Input Load=%0d cyc | Pure Inference=%0d cyc (Total=%0d cyc)",
                  cfg_cycles, load_cycles, infer_cycles, cyc);
        $display("  Inference Latency      : %.2f us @ %.1f MHz | Throughput: %.2f MOPS (%.0f MACs)",
                 infer_us, 1000.0 / CLK_PERIOD_NS, mops, TOTAL_MACS);
        $fdisplay(log_fd, "  Inference Latency      : %.2f us @ %.1f MHz | Throughput: %.2f MOPS (%.0f MACs)",
                  infer_us, 1000.0 / CLK_PERIOD_NS, mops, TOTAL_MACS);

        if (errors == 0) begin
            $display("  FINAL VERDICT          : PASS (100%% Bit-True Match with Python Golden Model)");
            $fdisplay(log_fd, "  FINAL VERDICT          : PASS (100%% Bit-True Match with Python Golden Model)");
        end else begin
            $display("  FINAL VERDICT          : FAIL (%0d/%0d outputs mismatched)", errors, OUT_CLASSES);
            $fdisplay(log_fd, "  FINAL VERDICT          : FAIL (%0d/%0d outputs mismatched)", errors, OUT_CLASSES);
        end
        $display("==========================================================================================");
        $fdisplay(log_fd, "==========================================================================================");

        $fclose(log_fd);
        $finish;
    end
endmodule
`default_nettype wire
