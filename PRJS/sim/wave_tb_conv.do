onerror {resume}
quietly WaveActivateNextPane {} 0
add wave -noupdate -divider {=== TB ===}
add wave -noupdate -radix hexadecimal /tb_conv/clk
add wave -noupdate -radix hexadecimal /tb_conv/rst_n
add wave -noupdate -radix hexadecimal /tb_conv/start
add wave -noupdate -radix hexadecimal /tb_conv/busy
add wave -noupdate -radix hexadecimal /tb_conv/done
add wave -noupdate -radix hexadecimal /tb_conv/cfg_ci
add wave -noupdate -radix hexadecimal /tb_conv/cfg_co
add wave -noupdate -radix hexadecimal /tb_conv/cfg_h
add wave -noupdate -radix hexadecimal /tb_conv/cfg_w
add wave -noupdate -radix hexadecimal /tb_conv/in_addr
add wave -noupdate -radix hexadecimal /tb_conv/in_data
add wave -noupdate -radix hexadecimal /tb_conv/w_addr
add wave -noupdate -radix hexadecimal /tb_conv/w_data
add wave -noupdate -radix hexadecimal /tb_conv/b_addr
add wave -noupdate -radix hexadecimal /tb_conv/b_data
add wave -noupdate -radix hexadecimal /tb_conv/o_vld
add wave -noupdate -radix hexadecimal /tb_conv/o_ch
add wave -noupdate -radix hexadecimal /tb_conv/o_y
add wave -noupdate -radix hexadecimal /tb_conv/o_x
add wave -noupdate -radix hexadecimal /tb_conv/o_acc
add wave -noupdate -radix hexadecimal /tb_conv/weight_mem
add wave -noupdate -radix hexadecimal /tb_conv/bias_mem
add wave -noupdate -radix hexadecimal /tb_conv/s_input
add wave -noupdate -radix hexadecimal /tb_conv/s_weight
add wave -noupdate -radix hexadecimal /tb_conv/s_bias
add wave -noupdate -radix hexadecimal /tb_conv/s_golden
add wave -noupdate -radix hexadecimal /tb_conv/real_weights
add wave -noupdate -radix hexadecimal /tb_conv/errors
add wave -noupdate -radix hexadecimal /tb_conv/n_out
add wave -noupdate -radix hexadecimal /tb_conv/cyc
add wave -noupdate -radix hexadecimal /tb_conv/exp_addr
add wave -noupdate -radix hexadecimal /tb_conv/done_seen
add wave -noupdate -divider {=== DUT ===}
add wave -noupdate -radix hexadecimal /tb_conv/dut/WB
add wave -noupdate -radix hexadecimal /tb_conv/dut/IN_AW
add wave -noupdate -radix hexadecimal /tb_conv/dut/W_AW
add wave -noupdate -radix hexadecimal /tb_conv/dut/B_AW
add wave -noupdate -radix hexadecimal /tb_conv/dut/KH
add wave -noupdate -radix hexadecimal /tb_conv/dut/KW
add wave -noupdate -radix hexadecimal /tb_conv/dut/S_IDLE
add wave -noupdate -radix hexadecimal /tb_conv/dut/S_INIT
add wave -noupdate -radix hexadecimal /tb_conv/dut/S_MAC
add wave -noupdate -radix hexadecimal /tb_conv/dut/S_PUSH
add wave -noupdate -radix hexadecimal /tb_conv/dut/S_FIN
add wave -noupdate -radix hexadecimal /tb_conv/dut/clk
add wave -noupdate -radix hexadecimal /tb_conv/dut/rst_n
add wave -noupdate -radix hexadecimal /tb_conv/dut/start
add wave -noupdate -radix hexadecimal /tb_conv/dut/busy
add wave -noupdate -radix hexadecimal /tb_conv/dut/done
add wave -noupdate -radix hexadecimal /tb_conv/dut/cfg_ci
add wave -noupdate -radix hexadecimal /tb_conv/dut/cfg_co
add wave -noupdate -radix hexadecimal /tb_conv/dut/cfg_h
add wave -noupdate -radix hexadecimal /tb_conv/dut/cfg_w
add wave -noupdate -radix hexadecimal /tb_conv/dut/in_addr
add wave -noupdate -radix hexadecimal /tb_conv/dut/in_data
add wave -noupdate -radix hexadecimal /tb_conv/dut/w_addr
add wave -noupdate -radix hexadecimal /tb_conv/dut/w_data
add wave -noupdate -radix hexadecimal /tb_conv/dut/b_addr
add wave -noupdate -radix hexadecimal /tb_conv/dut/b_data
add wave -noupdate -radix hexadecimal /tb_conv/dut/o_vld
add wave -noupdate -radix hexadecimal /tb_conv/dut/o_rdy
add wave -noupdate -radix hexadecimal /tb_conv/dut/o_ch
add wave -noupdate -radix hexadecimal /tb_conv/dut/o_y
add wave -noupdate -radix hexadecimal /tb_conv/dut/o_x
add wave -noupdate -radix hexadecimal /tb_conv/dut/o_acc
add wave -noupdate -radix hexadecimal /tb_conv/dut/state
add wave -noupdate -radix hexadecimal /tb_conv/dut/oc
add wave -noupdate -radix hexadecimal /tb_conv/dut/ic
add wave -noupdate -radix hexadecimal /tb_conv/dut/khc
add wave -noupdate -radix hexadecimal /tb_conv/dut/kwc
add wave -noupdate -radix hexadecimal /tb_conv/dut/yc
add wave -noupdate -radix hexadecimal /tb_conv/dut/xc
add wave -noupdate -radix hexadecimal /tb_conv/dut/o_ch_r
add wave -noupdate -radix hexadecimal /tb_conv/dut/o_y_r
add wave -noupdate -radix hexadecimal /tb_conv/dut/o_x_r
add wave -noupdate -radix hexadecimal /tb_conv/dut/acc
add wave -noupdate -radix hexadecimal /tb_conv/dut/last_ci
add wave -noupdate -radix hexadecimal /tb_conv/dut/last_kh
add wave -noupdate -radix hexadecimal /tb_conv/dut/last_kw
add wave -noupdate -radix hexadecimal /tb_conv/dut/last_y
add wave -noupdate -radix hexadecimal /tb_conv/dut/last_x
add wave -noupdate -radix hexadecimal /tb_conv/dut/last_oc
add wave -noupdate -radix hexadecimal /tb_conv/dut/yi_c
add wave -noupdate -radix hexadecimal /tb_conv/dut/xi_c
add wave -noupdate -radix hexadecimal /tb_conv/dut/in_range
add wave -noupdate -radix hexadecimal /tb_conv/dut/w_ext
add wave -noupdate -radix hexadecimal /tb_conv/dut/x_ext
add wave -noupdate -radix hexadecimal /tb_conv/dut/mac_val
add wave -noupdate -radix hexadecimal /tb_conv/dut/yi_u
add wave -noupdate -radix hexadecimal /tb_conv/dut/xi_u
TreeUpdate [SetDefaultTree]
WaveRestoreCursors {{Cursor 1} {88 ps} 0}
quietly wave cursor active 1
configure wave -namecolwidth 132
configure wave -valuecolwidth 100
configure wave -justifyvalue left
configure wave -signalnamewidth 1
configure wave -snapdistance 10
configure wave -datasetprefix 0
configure wave -rowmargin 4
configure wave -childrowmargin 2
configure wave -gridoffset 0
configure wave -gridperiod 1
configure wave -griddelta 40
configure wave -timeline 0
configure wave -timelineunits us
update
WaveRestoreZoom {0 ps} {712 ps}
