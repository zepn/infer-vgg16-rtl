// tb_requant.sv — self-checking test for requant_unit against Python golden
// vectors (gen/requant_vectors.txt): lines of
//   <acc 8hex> <mult 8hex> <shift 2hex> <relu 0/1> <expected 8hex>
`default_nettype none
module tb_requant;
    reg  signed [31:0] acc;
    reg  [31:0]        mult;
    reg  [5:0]         shift;
    reg                relu_clip;
    wire signed [7:0]  qnext;

    requant_unit #(.ACC_W(32), .MULT_W(32), .SHIFT_W(6), .OUT_W(8)) dut (
        .acc(acc), .mult(mult), .shift(shift),
        .relu_clip(relu_clip), .qnext(qnext)
    );

    integer fd, errors, n, shown;
    reg [31:0] a, m, e;
    integer sh, rl;

    initial begin
        fd = $fopen("../../RTL_Parameter/baseline/gen/requant_vectors.txt", "r");
        if (fd == 0) begin
            $display("FAIL: cannot open gen/requant_vectors.txt");
            $finish;
        end
        errors = 0; n = 0; shown = 0;
        while ($fscanf(fd, "%x %x %x %d %x", a, m, sh, rl, e) == 5) begin
            acc  = $signed(a);
            mult = m;
            shift = sh[5:0];
            relu_clip = rl[0];
            #1;
            n = n + 1;
            if (qnext !== e[7:0]) begin
                errors = errors + 1;
                if (shown < 10) begin
                    $display("MISMATCH #%0d: acc=%0d mult=%0d shift=%0d relu=%0b got=%0d exp=%0d",
                             n, acc, mult, shift, relu_clip, qnext, $signed(e[7:0]));
                    shown = shown + 1;
                end
            end
        end
        $fclose(fd);
        if (errors == 0 && n > 20000)
            $display("PASS: tb_requant (%0d vectors, 0 errors)", n);
        else
            $display("FAIL: tb_requant (%0d vectors, %0d errors)", n, errors);
        $finish;
    end
endmodule
`default_nettype wire
