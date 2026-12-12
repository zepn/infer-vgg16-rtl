// tb_asu_probe.sv - dump ASU selection for one vector to debug.
`default_nettype none
module tb_asu_probe;
    reg [15:0] vli;
    reg signed [7:0] act [0:15];
    wire signed [7:0] sel_act [0:7];
    wire [7:0] sel_idx [0:7];

    asu u_asu (.vli(vli), .act(act), .sel_act(sel_act), .sel_idx(sel_idx));

    integer i;
    initial begin
        // vector 1: vli=3a69
        vli = 16'h3a69;
        act[0]=8'sd30;  act[1]=8'sd38;  act[2]=8'sd74;  act[3]=-8'sd124;
        act[4]=-8'sd106; act[5]=-8'sd94; act[6]=-8'sd34; act[7]=8'sd63;
        act[8]=-8'sd9;  act[9]=-8'sd68; act[10]=8'sd62; act[11]=8'sd91;
        act[12]=-8'sd1; act[13]=8'sd107; act[14]=8'sd82; act[15]=-8'sd31;
        #1;
        $display("vli=%h", vli);
        for (i = 0; i < 8; i = i + 1)
            $display("slot %0d: idx=%0d val=%0d", i, sel_idx[i], sel_act[i]);
        $finish;
    end
endmodule
`default_nettype wire