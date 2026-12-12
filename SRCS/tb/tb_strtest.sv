// tb_strtest.sv - verify how $fgets stores characters in a reg vector.
`default_nettype none
module tb_strtest;
    integer fd, r;
    reg [8*256-1:0] line;
    integer i;
    reg [7:0] c;
    initial begin
        fd = $fopen("../../RTL_Parameter/tssc/gen/tssc_unit_vectors.txt", "r");
        r = $fgets(line, fd);
        $display("fgets returned %0d", r);
        // print first 10 bytes using different indexing conventions
        for (i = 0; i < 10; i = i + 1) begin
            c = line[(255 - i)*8 +: 8];
            $write("A[%0d]=%c ", i, c);
        end
        $display("");
        for (i = 0; i < 10; i = i + 1) begin
            c = line[i*8 +: 8];
            $write("B[%0d]=%c ", i, c);
        end
        $display("");
        $fclose(fd);
        $finish;
    end
endmodule
`default_nettype wire
