// ============================================================================
// bsmac.sv - Bit-Serial MAC (paper Algorithm 2, Case 2)
//
// Computes RES = sum_{i=0..7} A[i] * W[i] where each weight is sign-magnitude:
//   W[i] = sign[i] | magnitude[i][2:0]   (4-bit SMR, magnitude in 0..7)
// Case 2 optimization: instead of negating each activation (+1) for negative
// weights, accumulate separately:
//   P j-th bit column:
//     SM_Act[i] = sign[i] ? ~A[i] : A[i]      (if mag bit j set)
//     SM_AND[i] = mag_bit_j & sign[i]
//     PSUM = sum(SM_Act) + sum(SM_AND)
//     RES += PSUM << j
// This avoids the per-weight add-one and saves 8.16% LUTs (paper Table XI).
//
// Zero columns (all 8 magnitude bits = 0) are eliminated offline; the caller
// supplies only the non-zero column masks and the index decoder generates the
// shift amount from the BLI. Here we take the 3 magnitude bit-planes directly
// (col_val[j] = 8-bit mask of weights whose magnitude has bit j set).
//
// Purely combinational, synthesizable.
// ============================================================================
`default_nettype none
module bsmac (
    input  wire signed [7:0] act [0:7],   // 8 activations (A4..A8 usable as 8b)
    input  wire [7:0]        sign,        // weight sign bits, bit i = weight i
    input  wire [2:0]        col_mask,    // bit j = magnitude column j is non-zero
    input  wire [23:0]       col_val,     // {col2,col1,col0}, 8-bit masks
    output wire signed [31:0] res
);
    wire [7:0] col_val_a [0:2];
    assign col_val_a[0] = col_val[7:0];
    assign col_val_a[1] = col_val[15:8];
    assign col_val_a[2] = col_val[23:16];
    // Per-column partial sums
    wire signed [31:0] psum [0:2];

    genvar gj, gi;
    generate
        for (gj = 0; gj < 3; gj = gj + 1) begin : g_col
            // sum over i of (sign[i] ? ~A[i] : A[i]) for weights in col_val[gj],
            // plus sum over i of (col_val[gj][i] & sign[i])
            wire signed [31:0] act_sum;
            wire signed [31:0] and_sum;
            wire signed [31:0] col_sum;

            // activation part: for each i with col bit set, add (sign? ~A : A)
            wire signed [31:0] term_act [0:7];
            for (gi = 0; gi < 8; gi = gi + 1) begin : g_act
                wire signed [31:0] a_ext = {{24{act[gi][7]}}, act[gi]};
                wire signed [31:0] na    = ~a_ext;  // ~A (no +1, Case 2)
                assign term_act[gi] = col_val_a[gj][gi] ? (sign[gi] ? na : a_ext) : 32'sd0;
            end

            // AND part: col bit AND sign bit
            wire signed [31:0] term_and [0:7];
            for (gi = 0; gi < 8; gi = gi + 1) begin : g_and
                assign term_and[gi] = (col_val_a[gj][gi] & sign[gi]) ? 32'sd1 : 32'sd0;
            end

            // sum trees
            assign act_sum = term_act[0] + term_act[1] + term_act[2] + term_act[3]
                         + term_act[4] + term_act[5] + term_act[6] + term_act[7];
            assign and_sum = term_and[0] + term_and[1] + term_and[2] + term_and[3]
                         + term_and[4] + term_and[5] + term_and[6] + term_and[7];
            assign col_sum = act_sum + and_sum;

            // zero column contributes 0
            assign psum[gj] = col_mask[gj] ? col_sum : 32'sd0;
        end
    endgenerate

    // RES = psum[0] + (psum[1] << 1) + (psum[2] << 2)
    assign res = psum[0] + (psum[1] <<< 1) + (psum[2] <<< 2);
endmodule
`default_nettype wire