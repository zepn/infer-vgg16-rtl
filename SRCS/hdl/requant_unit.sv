// ============================================================================
// requant_unit.sv
// Integer re-quantization unit, per quantization_metadata.json:
//   product = signed_int64(acc) * multiplier[o]
//   qnext   = clamp(round_to_even(product / 2^shift[o]), lo, 127)
//   lo = 0 for ReLU layers, -127 otherwise.
// Rounding (fixed_point_rounding in metadata): round |product| using quotient
// and remainder; increment when remainder > half, or remainder == half and
// quotient is odd (ties-to-even). Restore sign, then clamp.
// Purely combinational, synthesizable.
// ============================================================================
`default_nettype none
module requant_unit #(
    parameter int ACC_W   = 32,
    parameter int MULT_W  = 32,
    parameter int SHIFT_W = 6,
    parameter int OUT_W   = 8
) (
    input  wire signed [ACC_W-1:0]   acc,
    input  wire [MULT_W-1:0]         mult,
    input  wire [SHIFT_W-1:0]        shift,
    input  wire                      relu_clip,  // 1: clamp lo=0, 0: lo=-127
    output wire signed [OUT_W-1:0]   qnext
);
    localparam int PROD_W = ACC_W + MULT_W + 1; // 65 bits for 32x32

    wire signed [PROD_W-1:0] prod = acc * $signed({1'b0, mult});

    // Magnitude as unsigned (two's complement negate; |prod| < 2^64 always).
    wire [PROD_W-1:0] mag = prod[PROD_W-1] ? (~prod + 1'b1) : prod[PROD_W-1:0];

    wire zero_sh = (shift == {SHIFT_W{1'b0}});

    // Quotient and remainder of mag / 2^shift (shift in [0, 63] for SHIFT_W=6).
    wire [PROD_W-1:0] one  = {{(PROD_W-1){1'b0}}, 1'b1};
    wire [PROD_W-1:0] q    = mag >> shift;                       // zero_sh -> q = mag
    // shift==0: no rounding needed; half=1 makes rem(0) neither > nor == half,
    // so inc stays 0 (a half of 0 would wrongly trigger ties-to-even on odd q).
    wire [PROD_W-1:0] half = zero_sh ? one : (one << (shift - 1'b1));
    wire [PROD_W-1:0] mask = zero_sh ? {PROD_W{1'b0}} : ((one << shift) - one);
    wire [PROD_W-1:0] rem  = mag & mask;

    wire inc = (rem > half) || ((rem == half) && q[0]);
    wire [PROD_W-1:0] mag_rounded = q + (inc ? one : {PROD_W{1'b0}});

    wire signed [PROD_W-1:0] res = prod[PROD_W-1]
        ? -$signed({1'b0, mag_rounded})
        :  $signed({1'b0, mag_rounded});

    localparam logic signed [OUT_W-1:0] HI = 127;
    wire logic signed [OUT_W-1:0] lo = relu_clip ? 8'sd0 : -8'sd127;

    // Clamp to [lo, 127]; note res can exceed OUT_W range, compare on sign-extended value.
    wire signed [PROD_W-1:0] res_hi = HI;
    wire signed [PROD_W-1:0] res_lo = lo;
    assign qnext = (res > res_hi) ? HI : ((res < res_lo) ? lo : res[OUT_W-1:0]);
endmodule
`default_nettype wire