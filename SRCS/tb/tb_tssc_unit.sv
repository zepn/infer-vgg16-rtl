// tb_tssc_unit.sv - Unit test for asu + bsmac chain vs Python golden.
// Vectors are parallel .mem files in gen/ produced by py/tssc_unit_gen.py:
//   u_vli.mem u_sign.mem u_cm.mem u_cv0.mem u_cv1.mem u_cv2.mem
//   u_act0.mem .. u_act15.mem  u_exp.mem
`default_nettype none
module tb_tssc_unit;
    localparam integer N = 5000;

    reg [15:0] vli_mem    [0:N-1];
    reg [7:0]  sign_mem   [0:N-1];
    reg [7:0]  cm_mem     [0:N-1];
    reg [7:0]  cv0_mem    [0:N-1];
    reg [7:0]  cv1_mem    [0:N-1];
    reg [7:0]  cv2_mem    [0:N-1];
    reg signed [7:0] act0_mem [0:N-1];
    reg signed [7:0] act1_mem [0:N-1];
    reg signed [7:0] act2_mem [0:N-1];
    reg signed [7:0] act3_mem [0:N-1];
    reg signed [7:0] act4_mem [0:N-1];
    reg signed [7:0] act5_mem [0:N-1];
    reg signed [7:0] act6_mem [0:N-1];
    reg signed [7:0] act7_mem [0:N-1];
    reg signed [7:0] act8_mem [0:N-1];
    reg signed [7:0] act9_mem [0:N-1];
    reg signed [7:0] act10_mem [0:N-1];
    reg signed [7:0] act11_mem [0:N-1];
    reg signed [7:0] act12_mem [0:N-1];
    reg signed [7:0] act13_mem [0:N-1];
    reg signed [7:0] act14_mem [0:N-1];
    reg signed [7:0] act15_mem [0:N-1];
    reg signed [31:0] exp_mem [0:N-1];

    reg [15:0] vli;
    reg [7:0]  sign_b;
    reg [2:0]  colmask;
    reg [23:0] col_val_w;
    reg signed [7:0] act [0:15];
    reg signed [31:0] expected;

    wire signed [7:0] sel_act [0:7];
    wire [7:0] sel_idx [0:7];
    wire signed [31:0] res;

    integer errors, total, t, i;

    asu u_asu (.vli(vli), .act(act), .sel_act(sel_act), .sel_idx(sel_idx));
    assign col_val_w = {cv2_mem[t], cv1_mem[t], cv0_mem[t]};

    bsmac u_bsmac (.act(sel_act), .sign(sign_b), .col_mask(colmask),
                   .col_val(col_val_w), .res(res));

    initial begin
        $readmemh("../../RTL_Parameter/tssc/gen/u_vli.mem",  vli_mem);
        $readmemh("../../RTL_Parameter/tssc/gen/u_sign.mem", sign_mem);
        $readmemh("../../RTL_Parameter/tssc/gen/u_cm.mem",   cm_mem);
        $readmemh("../../RTL_Parameter/tssc/gen/u_cv0.mem",  cv0_mem);
        $readmemh("../../RTL_Parameter/tssc/gen/u_cv1.mem",  cv1_mem);
        $readmemh("../../RTL_Parameter/tssc/gen/u_cv2.mem",  cv2_mem);
        $readmemh("../../RTL_Parameter/tssc/gen/u_act0.mem",  act0_mem);
        $readmemh("../../RTL_Parameter/tssc/gen/u_act1.mem",  act1_mem);
        $readmemh("../../RTL_Parameter/tssc/gen/u_act2.mem",  act2_mem);
        $readmemh("../../RTL_Parameter/tssc/gen/u_act3.mem",  act3_mem);
        $readmemh("../../RTL_Parameter/tssc/gen/u_act4.mem",  act4_mem);
        $readmemh("../../RTL_Parameter/tssc/gen/u_act5.mem",  act5_mem);
        $readmemh("../../RTL_Parameter/tssc/gen/u_act6.mem",  act6_mem);
        $readmemh("../../RTL_Parameter/tssc/gen/u_act7.mem",  act7_mem);
        $readmemh("../../RTL_Parameter/tssc/gen/u_act8.mem",  act8_mem);
        $readmemh("../../RTL_Parameter/tssc/gen/u_act9.mem",  act9_mem);
        $readmemh("../../RTL_Parameter/tssc/gen/u_act10.mem", act10_mem);
        $readmemh("../../RTL_Parameter/tssc/gen/u_act11.mem", act11_mem);
        $readmemh("../../RTL_Parameter/tssc/gen/u_act12.mem", act12_mem);
        $readmemh("../../RTL_Parameter/tssc/gen/u_act13.mem", act13_mem);
        $readmemh("../../RTL_Parameter/tssc/gen/u_act14.mem", act14_mem);
        $readmemh("../../RTL_Parameter/tssc/gen/u_act15.mem", act15_mem);
        $readmemh("../../RTL_Parameter/tssc/gen/u_exp.mem", exp_mem);

        errors = 0; total = 0;
        for (t = 0; t < N; t = t + 1) begin
            vli     = vli_mem[t];
            sign_b  = sign_mem[t];
            colmask = cm_mem[t][2:0];
            expected = exp_mem[t];
            act[0]  = act0_mem[t];  act[1]  = act1_mem[t];
            act[2]  = act2_mem[t];  act[3]  = act3_mem[t];
            act[4]  = act4_mem[t];  act[5]  = act5_mem[t];
            act[6]  = act6_mem[t];  act[7]  = act7_mem[t];
            act[8]  = act8_mem[t];  act[9]  = act9_mem[t];
            act[10] = act10_mem[t]; act[11] = act11_mem[t];
            act[12] = act12_mem[t]; act[13] = act13_mem[t];
            act[14] = act14_mem[t]; act[15] = act15_mem[t];
            total = total + 1;
            #1;
            if (res !== expected) begin
                errors = errors + 1;
                if (errors <= 10)
                    $display("MISMATCH #%0d vli=%04h sign=%02h cm=%h exp=%08h got=%08h",
                             total, vli, sign_b, colmask, expected, res);
            end
        end
        $display("tb_tssc_unit: total=%0d errors=%0d -> %s",
                 total, errors, (errors == 0) ? "PASS" : "FAIL");
        $finish;
    end
endmodule
`default_nettype wire
