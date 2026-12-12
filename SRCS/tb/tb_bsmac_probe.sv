// tb_bsmac_probe.sv - dump BSMAC for one vector.
`default_nettype none
module tb_bsmac_probe;
    reg signed [7:0] act [0:7];
    reg [7:0] sign_b;
    reg [2:0] colmask;
    reg [23:0] col_val;
    wire signed [31:0] res;

    bsmac u_bsmac (.act(act), .sign(sign_b), .col_mask(colmask),
                   .col_val(col_val), .res(res));

    integer i;
    initial begin
        // selected activations from vector 1
        act[0]=8'sd38; act[1]=8'sd74; act[2]=-8'sd106; act[3]=8'sd63;
        act[4]=-8'sd9; act[5]=8'sd62; act[6]=8'sd82; act[7]=-8'sd31;
        sign_b = 8'h44;
        colmask = 3'h7;
        col_val = {8'h9f, 8'hc6, 8'h24};
        #1;
        $display("res=%0d (hex %h)", res, res);
        $display("expect 1266 (hex 4f2)");
        $finish;
    end
endmodule
`default_nettype wire