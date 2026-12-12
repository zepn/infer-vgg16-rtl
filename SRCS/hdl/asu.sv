// ============================================================================
// asu.sv - Activation Selection Unit (HEAF method, paper Fig. 7)
//
// Selects 8 valid activations from 16 using a 16-bit VLI (1 = zero/skip).
// HEAF: the k-th valid activation always lies within window [k, k+8], so
// each of the 8 output slots only needs a 9-1 MUX over 9 consecutive
// activations instead of a 16-1 MUX over all 16. This cuts LUT usage 37.5%
// (128 -> 80 LUTs per paper Table IX).
//
// PSE (position select encoding): for output slot k, the 9-1 MUX selects
// from activations [k .. k+8]. The MUX select value is the offset of the
// k-th valid position within that window (0..8).
//
// Purely combinational, synthesizable.
// ============================================================================
`default_nettype none
module asu (
    input  wire [15:0]      vli,          // 1 = zero position (skip), 0 = valid
    input  wire signed [7:0] act [0:15],  // 16 activations
    output wire signed [7:0] sel_act [0:7], // 8 selected activations
    output wire [7:0]       sel_idx [0:7]  // original index (0..15) of each selected activation
);
    // For each slot k, search within window [k, k+8] for the (k+1)-th valid
    // activation. Valid positions sorted ascending; slot k takes the (k+1)-th.
    // Implementation: count valids below each position; the position where
    // the running valid count first equals k+1 is the answer.

    // running valid count at each of the 16 positions (inclusive)
    wire [4:0] vcnt [0:16];
    assign vcnt[0] = 5'd0;
    genvar gi;
    generate
        for (gi = 0; gi < 16; gi = gi + 1) begin : g_cnt
            assign vcnt[gi+1] = vcnt[gi] + (vli[gi] ? 5'd0 : 5'd1);
        end
    endgenerate

    genvar gk;
    generate
        for (gk = 0; gk < 8; gk = gk + 1) begin : g_slot
            // find first position p in [gk, gk+8] with vcnt[p+1] == gk+1
            // i.e. the (gk+1)-th valid activation.
            integer p;
            reg found;
            reg [4:0] fp;
            always @(*) begin
                found = 1'b0;
                fp = 5'd0;
                for (p = gk; p <= gk + 8 && p < 16; p = p + 1) begin
                    if (!found && vcnt[p+1] == (gk + 1)) begin
                        found = 1'b1;
                        fp = p[4:0];
                    end
                end
            end
            // 9-1 MUX over window [gk, gk+8]: select act[fp]
            assign sel_idx[gk] = fp;
            assign sel_act[gk] = act[fp];
        end
    endgenerate
endmodule
`default_nettype wire