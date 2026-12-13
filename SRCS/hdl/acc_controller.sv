// ============================================================================
// acc_controller.sv  (TOP)
// Inference controller: sequences a micro-programmed list of layers
// (CONV / POOL / FC) over two ping-pong activation buffers, with a small
// config register file, requantization after CONV/FC, and external
// zero-latency weight/bias ROM ports.
//
// Config register map (32-bit words, written via cfg_wren/cfg_addr/cfg_wdata):
//   word 0            : [7:0] num_layers
//   layer i, base=1+6*i:
//     base+0 : [2:0] op (0=CONV, 1=POOL, 2=FC); [3] relu; [4] req_bypass;
//             [5] tssc_en (1: use tssc_conv_engine for CONV layers)
//     base+1 : [15:0] ci (or ni for FC); [31:16] co (or no for FC)
//     base+2 : [15:0] h; [31:16] w   (input spatial dims; POOL uses input dims)
//     base+3 : [31:0] req_mult
//     base+4 : [5:0]  req_shift
//     base+5 : reserved
//
// Input image is loaded through the ld_* port into buffer A (CHW raster).
// After the last layer, results are readable through rd_addr/rd_data from the
// buffer holding the final activations; out_size gives the word count.
//
// Buffer protocol: `cur` selects the source buffer (0: src=A dst=B,
// 1: src=B dst=A). Engines read the source buffer combinationally and write
// requantized/pooled results into the opposite buffer. `cur` flips at each
// LAYER_END, so after the final layer `cur` points at the result buffer.
//
// Simplifications vs. the paper (documented in REPORT.md):
//  - requant multiplier/shift are per-layer scalars (paper: per output channel;
//    the parameter export contains no integer multiplier/shift table)
//  - req_bypass layers emit acc[7:0] (final-logits scaling done externally)
//  - single weight/bias ROM port pair time-multiplexed across layers
//  - sequential engines (one MAC/cycle); the paper's PE array is a
//    throughput optimization outside this export-driven scope
// ============================================================================
`default_nettype none
module acc_controller #(
    parameter int MAX_LAYERS = 32,  // VGG16 needs 21 entries (13 conv + 5 pool + 3 fc)
    parameter int BUF_AW     = 14,  // buffer size = 2^BUF_AW bytes
    parameter int W_AW       = 28,  // weight ROM address width
    parameter int B_AW       = 12,  // bias ROM address width
    parameter int TSSC_EN    = 1    // 1: instantiate tssc_conv_engine alongside conv_engine
) (
    input  wire clk,
    input  wire rst_n,

    input  wire start,
    output reg  busy,
    output reg  done,

    // config write port
    input  wire         cfg_wren,
    input  wire [15:0]  cfg_addr,
    input  wire [31:0]  cfg_wdata,

    // input load port (writes buffer A, CHW raster)
    input  wire         ld_en,
    input  wire [BUF_AW-1:0] ld_addr,
    input  wire [7:0]   ld_data,

    // result read port (final buffer, 1-cycle sync BRAM)
    input  wire [BUF_AW-1:0] rd_addr,
    output wire [7:0]   rd_data,
    output reg  [31:0]  out_size,

    // external weight / bias ROM ports (zero latency)
    output reg  [W_AW-1:0] w_addr,
    input  wire [7:0]      w_data,
    output wire [B_AW-1:0] b_addr,
    input  wire [31:0]     b_data,

    output wire proto_err   // set on buffer/address protocol violation
);
    localparam BUF_BYTES = (1 << BUF_AW);

    localparam [2:0] OP_CONV = 3'd0, OP_POOL = 3'd1, OP_FC = 3'd2;

    // ---------------- config register file ----------------
    reg [31:0] cfg_regs [0:6*MAX_LAYERS];

    // protocol error flags (single driver each; OR-ed for the output)
    reg perr_ld;   // input-load address violation
    reg perr_dst;  // dst-write address violation
    assign proto_err = perr_ld | perr_dst;

    // ---------------- layer sequencer ----------------
    // 8-bit: VGG16 has 13 conv + 5 pool + 3 fc = 21 layer entries
    reg [7:0] layer_idx;
    reg [7:0] num_layers;

    // ---------------- activation buffers (ping-pong) ----------------
    (* ram_style = "block" *) reg [7:0] buf_a [0:BUF_BYTES-1];
    (* ram_style = "block" *) reg [7:0] buf_b [0:BUF_BYTES-1];
    reg [7:0] buf_a_rdata;
    reg [7:0] buf_b_rdata;

    reg cur;             // 0: src=A dst=B ; 1: src=B dst=A

    localparam [2:0] S_IDLE      = 3'd0,
                     S_LOAD_CFG  = 3'd1,
                     S_SETUP     = 3'd2,
                     S_RUN       = 3'd3,
                     S_POOL      = 3'd4,
                     S_LAYER_END = 3'd5,
                     S_DONE      = 3'd6;
    reg [2:0] state;

    // decoded current-layer config (latched in S_LOAD_CFG)
    reg [2:0]  op;
    reg        relu;
    reg        req_byp;
    reg        l_tssc;  // 1: route CONV to tssc_conv_engine
    reg [15:0] l_ci;
    reg [15:0] l_co;
    reg [15:0] l_h;
    reg [15:0] l_w;
    reg [31:0] l_mult;
    reg [5:0]  l_shift;

    // ---------------- engine interface nets (declared before use) ----------------
    // conv engine
    reg          conv_start;
    wire         conv_busy, conv_done;
    wire [25:0]  conv_in_addr;
    wire [23:0]  conv_w_addr;
    wire [9:0]   conv_b_addr;
    wire         conv_o_vld;
    wire [15:0]  conv_o_ch, conv_o_y, conv_o_x;
    wire signed [31:0] conv_o_acc;

    // tssc conv engine (ASU + BSMAC)
    reg          tssc_start;
    wire         tssc_busy, tssc_done;
    wire [25:0]  tssc_in_addr;
    wire [23:0]  tssc_w_addr;
    wire [9:0]   tssc_b_addr;
    wire         tssc_o_vld;
    wire [15:0]  tssc_o_ch, tssc_o_y, tssc_o_x;
    wire signed [31:0] tssc_o_acc;

    // merged conv output (select dense vs tssc by l_tssc)
    wire         conv_o_vld_m   = l_tssc ? tssc_o_vld : conv_o_vld;
    wire [15:0]  conv_o_ch_m    = l_tssc ? tssc_o_ch  : conv_o_ch;
    wire [15:0]  conv_o_y_m     = l_tssc ? tssc_o_y   : conv_o_y;
    wire [15:0]  conv_o_x_m     = l_tssc ? tssc_o_x   : conv_o_x;
    wire signed [31:0] conv_o_acc_m = l_tssc ? tssc_o_acc : conv_o_acc;
    wire         conv_done_m    = l_tssc ? tssc_done  : conv_done;
    wire [25:0]  conv_in_addr_m = l_tssc ? tssc_in_addr : conv_in_addr;
    wire [23:0]  conv_w_addr_m  = l_tssc ? tssc_w_addr  : conv_w_addr;

    // fc engine
    reg          fc_start;
    wire         fc_busy, fc_done;
    wire [15:0]  fc_i_addr;
    wire [W_AW-1:0] fc_w_addr;
    wire [B_AW-1:0]  fc_b_addr;
    wire         fc_o_vld;
    wire [15:0]  fc_o_ch;
    wire signed [31:0] fc_o_acc;

    // pool
    reg          pool_start;
    wire         pool_busy, pool_done;
    wire         pool_in_vld, pool_in_rdy;
    wire signed [7:0] pool_in_data;
    wire         pool_out_vld;
    wire signed [7:0] pool_out_data;

    // requant path
    wire signed [7:0] req_q;
    wire signed [31:0] eng_o_acc  = (op == OP_FC) ? fc_o_acc : conv_o_acc_m;
    wire signed [7:0] req_qnext   = req_byp ? eng_o_acc[7:0] : req_q;

    // ---------------- engine read path (source buffer) ----------------
    wire [BUF_AW-1:0] eng_rd_addr = (op == OP_FC) ? fc_i_addr[BUF_AW-1:0]
                                                  : conv_in_addr_m[BUF_AW-1:0];

    // ---------------- weight/bias port mux ----------------
    always @(*) begin
        if (op == OP_FC) w_addr = fc_w_addr;
        else             w_addr = {{(W_AW-24){1'b0}}, conv_w_addr_m};
    end
    assign b_addr = (op == OP_FC) ? fc_b_addr
                                  : {{(B_AW-10){1'b0}}, conv_b_addr};

    // ---------------- pool sequencing ----------------
    localparam [1:0] PS_IDLE = 2'd0, PS_FEED = 2'd1, PS_WAIT = 2'd2;
    reg [1:0]  pool_state;
    reg        pool_rd_vld;
    reg [15:0] pool_plane;      // current input plane index
    reg [15:0] pool_pix;        // accepted input pixels in current plane
    reg [15:0] pool_oi;         // accepted output pixels in current plane
    reg [15:0] pool_oy;         // current 2x2 block row (input rows 2*oy, 2*oy+1)
    reg [15:0] pool_ox;         // current 2x2 block col (input cols 2*ox, 2*ox+1)
    reg [15:0] pool_plane_w;    // pixels per input plane  = l_h*l_w
    reg [15:0] pool_ow;         // output pixels per plane = (h/2)*(w/2)

    // pool2x2 maxes four CONSECUTIVE input pixels, so the source address
    // must deliver each 2x2 block's four pixels back-to-back (block raster
    // order; within a block: top-left, top-right, bottom-left, bottom-right).
    // Linear raster order would NOT do for width > 2: four consecutive raster
    // pixels are a 1x4 strip, not a 2x2 block (this was the tb_e2e mismatch).
    wire [31:0] pool_row = ({16'd0, pool_oy} << 1) + {31'd0, pool_pix[1]};
    wire [31:0] pool_col = ({16'd0, pool_ox} << 1) + {31'd0, pool_pix[0]};
    wire [31:0] pool_src_full = ({16'd0, pool_plane} * {16'd0, pool_plane_w})
                              + pool_row * {16'd0, l_w} + pool_col;
    wire [31:0] pool_dst_full = ({16'd0, pool_plane} * {16'd0, pool_ow})
                              + {16'd0, pool_oi};
    wire [BUF_AW-1:0] pool_src_addr = pool_src_full[BUF_AW-1:0];
    wire [BUF_AW-1:0] pool_dst_addr = pool_dst_full[BUF_AW-1:0];

    // ---------------- unified single-port sync BRAM read ----------------
    wire [BUF_AW-1:0] buf_rd_addr = (!busy)           ? rd_addr :
                                    (state == S_POOL) ? pool_src_addr :
                                                        eng_rd_addr;
    wire [7:0] buf_rdata = cur ? buf_b_rdata : buf_a_rdata;
    
    wire [7:0] eng_rd_data;

    assign eng_rd_data  = buf_rdata;
    assign rd_data      = buf_rdata;
    assign pool_in_vld  = pool_rd_vld;
    assign pool_in_data = buf_rdata;

    // ---------------- dst write mux ----------------
    wire [31:0] conv_dst_full = (({16'd0, conv_o_ch_m} * {16'd0, l_h})
                                 + {16'd0, conv_o_y_m}) * {16'd0, l_w}
                              + {16'd0, conv_o_x_m};
    wire [BUF_AW-1:0] conv_dst_addr = conv_dst_full[BUF_AW-1:0];

    reg          dst_we;
    reg [BUF_AW-1:0] dst_waddr;
    reg [7:0]   dst_wdata;

    always @(*) begin
        case (op)
            OP_POOL: begin
                dst_we    = pool_out_vld;   // out_rdy tied high: always accepted
                dst_waddr = pool_dst_addr;
                dst_wdata = pool_out_data;
            end
            OP_FC: begin
                dst_we    = fc_o_vld;
                dst_waddr = fc_o_ch[BUF_AW-1:0];
                dst_wdata = req_qnext;
            end
            default: begin // OP_CONV
                dst_we    = conv_o_vld_m;
                dst_waddr = conv_dst_addr;
                dst_wdata = req_qnext;
            end
        endcase
    end

    // ---------------- main FSM ----------------
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state <= S_IDLE;
            busy <= 1'b0; done <= 1'b0;
            layer_idx <= 0; num_layers <= 0; cur <= 0;
            out_size <= 0; perr_ld <= 1'b0; perr_dst <= 1'b0;
            conv_start <= 1'b0; fc_start <= 1'b0; pool_start <= 1'b0;
            tssc_start <= 1'b0;
            pool_state <= PS_IDLE; pool_rd_vld <= 1'b0;
            pool_plane <= 0; pool_pix <= 0; pool_oi <= 0;
            pool_oy <= 0; pool_ox <= 0;
        end else begin
            done <= 1'b0;
            conv_start <= 1'b0;
            tssc_start <= 1'b0;
            fc_start <= 1'b0;
            pool_start <= 1'b0;

            // config writes (num_layers만 갱신, cfg_regs 배열 쓰기는 380라인대로 이동)
            if (cfg_wren && cfg_addr == 16'd0) begin
                num_layers <= cfg_wdata[7:0];
            end

            // 프로토콜 에러 플래그만 갱신 (buf_a 쓰기는 380라인대로 이동)
            if (ld_en && (ld_addr >= BUF_AW'(BUF_BYTES-1))) begin
                perr_ld <= 1'b1;
            end
            if (dst_we && (dst_waddr >= BUF_AW'(BUF_BYTES-1))) begin
                perr_dst <= 1'b1;
            end

            case (state)
                S_IDLE: begin
                    busy <= 1'b0;
                    if (start) begin
                        busy <= 1'b1;
                        cur <= 1'b0;
                        layer_idx <= 0;
                        state <= S_LOAD_CFG;
                    end
                end
                S_LOAD_CFG: begin
                    op      <= cfg_regs[1 + 6*layer_idx][2:0];
                    relu    <= cfg_regs[1 + 6*layer_idx][3];
                    req_byp <= cfg_regs[1 + 6*layer_idx][4];
                    l_tssc  <= cfg_regs[1 + 6*layer_idx][5];
                    l_ci    <= cfg_regs[1 + 6*layer_idx + 1][15:0];
                    l_co    <= cfg_regs[1 + 6*layer_idx + 1][31:16];
                    l_h     <= cfg_regs[1 + 6*layer_idx + 2][15:0];
                    l_w     <= cfg_regs[1 + 6*layer_idx + 2][31:16];
                    l_mult  <= cfg_regs[1 + 6*layer_idx + 3];
                    l_shift <= cfg_regs[1 + 6*layer_idx + 4][5:0];
                    state   <= S_SETUP;
                end
                S_SETUP: begin
                    if (op == OP_CONV) begin
                        conv_start <= 1'b1;
                        tssc_start <= 1'b1;
                        state <= S_RUN;
                    end else if (op == OP_FC) begin
                        fc_start <= 1'b1;
                        state <= S_RUN;
                    end else begin
                        // pool setup: plane 0
                        pool_plane <= 0; pool_pix <= 0; pool_oi <= 0;
                        pool_oy <= 0; pool_ox <= 0;
                        pool_rd_vld <= 1'b0;
                        pool_state <= PS_FEED;
                        pool_start <= 1'b1;
                        state <= S_POOL;
                    end
                end
                S_RUN: begin
                    if ((op == OP_CONV) && conv_done_m) state <= S_LAYER_END;
                    if ((op == OP_FC)   && fc_done)   state <= S_LAYER_END;
                end
                S_POOL: begin
                    case (pool_state)
                        PS_FEED: begin
                            if (!pool_rd_vld) begin
                                pool_rd_vld <= 1'b1;
                            end else if (pool_in_rdy) begin
                                pool_rd_vld <= 1'b0;
                                if (pool_pix == pool_plane_w - 16'd1) begin
                                    pool_state <= PS_WAIT;
                                end else begin
                                    pool_pix <= pool_pix + 1'b1;
                                    // advance block cursor after each block's
                                    // 4th pixel (block raster order)
                                    if (pool_pix[1:0] == 2'd3) begin
                                        if (pool_ox == (l_w >> 1) - 16'd1) begin
                                            pool_ox <= 16'd0;
                                            pool_oy <= pool_oy + 1'b1;
                                        end else begin
                                            pool_ox <= pool_ox + 1'b1;
                                        end
                                    end
                                end
                            end
                        end
                        PS_WAIT: begin
                            if (pool_done) begin
                                if (pool_plane == l_ci - 16'd1) begin
                                    pool_state <= PS_IDLE;
                                    state <= S_LAYER_END;
                                end else begin
                                    // next input plane
                                    pool_plane <= pool_plane + 1'b1;
                                    pool_pix <= 0;
                                    pool_oi <= 0;
                                    pool_oy <= 0;
                                    pool_ox <= 0;
                                    pool_rd_vld <= 1'b0;
                                    pool_state <= PS_FEED;
                                    pool_start <= 1'b1;
                                end
                            end
                        end
                        default: pool_state <= PS_IDLE;
                    endcase
                    // pool output writes are counted here (out_rdy tied high)
                    if (pool_out_vld) pool_oi <= pool_oi + 1'b1;
                end
                S_LAYER_END: begin
                    // record output size
                    case (op)
                        OP_CONV: out_size <= l_co * l_h * l_w;
                        OP_POOL: out_size <= l_ci * (l_h >> 1) * (l_w >> 1);
                        OP_FC:   out_size <= l_co;
                    endcase
                    cur <= ~cur;
                    if (layer_idx == num_layers - 8'd1) begin
                        state <= S_DONE;
                    end else begin
                        layer_idx <= layer_idx + 8'd1;
                        state <= S_LOAD_CFG;
                    end
                end
                S_DONE: begin
                    done <= 1'b1;
                    busy <= 1'b0;
                    state <= S_IDLE;
                end
                default: state <= S_IDLE;
            endcase
        end
    end

    // dst, load, config writes (비동기 리셋 제거 + buf_a/b 동기식 BRAM 포트)
    wire              buf_a_we    = ld_en || (dst_we && cur);
    wire [BUF_AW-1:0] buf_a_waddr = ld_en ? ld_addr : dst_waddr;
    wire [7:0]        buf_a_wdata = ld_en ? ld_data : dst_wdata;

    always @(posedge clk) begin
        if (cfg_wren && cfg_addr < 16'(6*MAX_LAYERS+1)) begin
            cfg_regs[cfg_addr] <= cfg_wdata;
        end

        if (buf_a_we) begin
            buf_a[buf_a_waddr] <= buf_a_wdata;
        end
        buf_a_rdata <= buf_a[buf_rd_addr];

        if (dst_we && !cur) begin
            buf_b[dst_waddr] <= dst_wdata;
        end
        buf_b_rdata <= buf_b[buf_rd_addr];

        if (state == S_SETUP && op != OP_CONV && op != OP_FC) begin
            pool_plane_w <= l_h * l_w;
            pool_ow      <= (l_h >> 1) * (l_w >> 1);
        end
    end

    // ---------------- engine instances ----------------
    // requant
    requant_unit #(.ACC_W(32), .MULT_W(32), .SHIFT_W(6), .OUT_W(8)) u_req (
        .acc       (eng_o_acc),
        .mult      (l_mult),
        .shift     (l_shift),
        .relu_clip (relu),
        .qnext     (req_q)
    );

    // conv engine
    conv_engine #(.WB(4), .IN_AW(26), .W_AW(24), .B_AW(10)) u_conv (
        .clk(clk), .rst_n(rst_n),
        .start(conv_start), .busy(conv_busy), .done(conv_done),
        .cfg_ci(l_ci), .cfg_co(l_co), .cfg_h(l_h), .cfg_w(l_w),
        .in_addr(conv_in_addr), .in_data(eng_rd_data),
        .w_addr(conv_w_addr), .w_data(w_data),
        .b_addr(conv_b_addr), .b_data(b_data),
        .o_vld(conv_o_vld), .o_rdy(1'b1),
        .o_ch(conv_o_ch), .o_y(conv_o_y), .o_x(conv_o_x), .o_acc(conv_o_acc)
    );

    // tssc conv engine (ASU + BSMAC), selected by l_tssc per layer
    generate
    if (TSSC_EN) begin : g_tssc
        tssc_conv_engine #(.IN_AW(26), .W_AW(24), .B_AW(10)) u_tssc_conv (
            .clk(clk), .rst_n(rst_n),
            .start(tssc_start), .busy(tssc_busy), .done(tssc_done),
            .cfg_ci(l_ci), .cfg_co(l_co), .cfg_h(l_h), .cfg_w(l_w),
            .in_addr(tssc_in_addr), .in_data(eng_rd_data),
            .w_addr(tssc_w_addr), .w_data(w_data),
            .b_addr(tssc_b_addr), .b_data(b_data),
            .o_vld(tssc_o_vld), .o_rdy(1'b1),
            .o_ch(tssc_o_ch), .o_y(tssc_o_y), .o_x(tssc_o_x), .o_acc(tssc_o_acc)
        );
    end else begin : g_tssc_unused
        // tie off when not instantiated
        assign tssc_done     = 1'b0;
        assign tssc_o_vld    = 1'b0;
        assign tssc_o_ch     = 16'd0;
        assign tssc_o_y      = 16'd0;
        assign tssc_o_x      = 16'd0;
        assign tssc_o_acc    = 32'sd0;
        assign tssc_in_addr  = 26'd0;
        assign tssc_w_addr   = 24'd0;
    end
    endgenerate

    // fc engine
    fc_engine #(.WB(8), .I_AW(16), .W_AW(28), .B_AW(12)) u_fc (
        .clk(clk), .rst_n(rst_n),
        .start(fc_start), .busy(fc_busy), .done(fc_done),
        .cfg_ni(l_ci), .cfg_no(l_co),
        .i_addr(fc_i_addr), .i_data(eng_rd_data),
        .w_addr(fc_w_addr), .w_data(w_data),
        .b_addr(fc_b_addr), .b_data(b_data),
        .o_vld(fc_o_vld), .o_rdy(1'b1),
        .o_ch(fc_o_ch), .o_acc(fc_o_acc)
    );

    // pool
    pool2x2 u_pool (
        .clk(clk), .rst_n(rst_n),
        .start(pool_start), .busy(pool_busy), .done(pool_done),
        .cfg_h(l_h), .cfg_w(l_w),
        .in_vld(pool_in_vld), .in_rdy(pool_in_rdy), .in_data(pool_in_data),
        .out_vld(pool_out_vld), .out_rdy(1'b1), .out_data(pool_out_data)
    );

endmodule
`default_nettype wire
