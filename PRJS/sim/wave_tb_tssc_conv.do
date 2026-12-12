onerror {resume}
quietly WaveActivateNextPane {} 0
add wave -noupdate -divider {=== TB ===}
add wave -noupdate -radix hexadecimal /tb_tssc_conv/CI
add wave -noupdate -radix hexadecimal /tb_tssc_conv/CO
add wave -noupdate -radix hexadecimal /tb_tssc_conv/H
add wave -noupdate -radix hexadecimal /tb_tssc_conv/W
add wave -noupdate -radix hexadecimal /tb_tssc_conv/NG
add wave -noupdate -radix hexadecimal /tb_tssc_conv/IN_BYTES
add wave -noupdate -radix hexadecimal /tb_tssc_conv/OUT_WORDS
add wave -noupdate -radix hexadecimal /tb_tssc_conv/ROM_BYTES
add wave -noupdate -radix hexadecimal /tb_tssc_conv/clk
add wave -noupdate -radix hexadecimal /tb_tssc_conv/start
add wave -noupdate -radix hexadecimal /tb_tssc_conv/rst_n
add wave -noupdate -radix hexadecimal /tb_tssc_conv/busy
add wave -noupdate -radix hexadecimal /tb_tssc_conv/done
add wave -noupdate -radix hexadecimal /tb_tssc_conv/cfg_ci
add wave -noupdate -radix hexadecimal /tb_tssc_conv/cfg_co
add wave -noupdate -radix hexadecimal /tb_tssc_conv/cfg_h
add wave -noupdate -radix hexadecimal /tb_tssc_conv/cfg_w
add wave -noupdate -radix hexadecimal /tb_tssc_conv/in_addr
add wave -noupdate -radix hexadecimal /tb_tssc_conv/in_data
add wave -noupdate -radix hexadecimal /tb_tssc_conv/w_addr
add wave -noupdate -radix hexadecimal /tb_tssc_conv/w_data
add wave -noupdate -radix hexadecimal /tb_tssc_conv/b_addr
add wave -noupdate -radix hexadecimal /tb_tssc_conv/b_data
add wave -noupdate -radix hexadecimal /tb_tssc_conv/o_vld
add wave -noupdate -radix hexadecimal /tb_tssc_conv/o_ch
add wave -noupdate -radix hexadecimal /tb_tssc_conv/o_y
add wave -noupdate -radix hexadecimal /tb_tssc_conv/o_x
add wave -noupdate -radix hexadecimal /tb_tssc_conv/o_acc
add wave -noupdate -radix hexadecimal /tb_tssc_conv/in_rom
add wave -noupdate -radix hexadecimal /tb_tssc_conv/rom
add wave -noupdate -radix hexadecimal /tb_tssc_conv/bias
add wave -noupdate -radix hexadecimal /tb_tssc_conv/golden
add wave -noupdate -radix hexadecimal /tb_tssc_conv/cap
add wave -noupdate -radix hexadecimal /tb_tssc_conv/errors
add wave -noupdate -radix hexadecimal /tb_tssc_conv/total
add wave -noupdate -radix hexadecimal /tb_tssc_conv/cap_i
add wave -noupdate -radix hexadecimal /tb_tssc_conv/fd
add wave -noupdate -radix hexadecimal /tb_tssc_conv/idx
add wave -noupdate -divider {=== DUT ===}
add wave -noupdate -radix hexadecimal /tb_tssc_conv/dut/IN_AW
add wave -noupdate -radix hexadecimal /tb_tssc_conv/dut/W_AW
add wave -noupdate -radix hexadecimal /tb_tssc_conv/dut/B_AW
add wave -noupdate -radix hexadecimal /tb_tssc_conv/dut/KH
add wave -noupdate -radix hexadecimal /tb_tssc_conv/dut/KW
add wave -noupdate -radix hexadecimal /tb_tssc_conv/dut/G
add wave -noupdate -radix hexadecimal /tb_tssc_conv/dut/S_IDLE
add wave -noupdate -radix hexadecimal /tb_tssc_conv/dut/S_INIT
add wave -noupdate -radix hexadecimal /tb_tssc_conv/dut/S_GRP
add wave -noupdate -radix hexadecimal /tb_tssc_conv/dut/S_ACT
add wave -noupdate -radix hexadecimal /tb_tssc_conv/dut/S_MAC
add wave -noupdate -radix hexadecimal /tb_tssc_conv/dut/S_NEXT
add wave -noupdate -radix hexadecimal /tb_tssc_conv/dut/S_PUSH
add wave -noupdate -radix hexadecimal /tb_tssc_conv/dut/S_FIN
add wave -noupdate -radix hexadecimal /tb_tssc_conv/dut/clk
add wave -noupdate -radix hexadecimal /tb_tssc_conv/dut/rst_n
add wave -noupdate -radix hexadecimal /tb_tssc_conv/dut/start
add wave -noupdate -radix hexadecimal /tb_tssc_conv/dut/busy
add wave -noupdate -radix hexadecimal /tb_tssc_conv/dut/done
add wave -noupdate -radix hexadecimal /tb_tssc_conv/dut/cfg_ci
add wave -noupdate -radix hexadecimal /tb_tssc_conv/dut/cfg_co
add wave -noupdate -radix hexadecimal /tb_tssc_conv/dut/cfg_h
add wave -noupdate -radix hexadecimal /tb_tssc_conv/dut/cfg_w
add wave -noupdate -radix hexadecimal /tb_tssc_conv/dut/in_addr
add wave -noupdate -radix hexadecimal /tb_tssc_conv/dut/in_data
add wave -noupdate -radix hexadecimal /tb_tssc_conv/dut/w_addr
add wave -noupdate -radix hexadecimal /tb_tssc_conv/dut/w_data
add wave -noupdate -radix hexadecimal /tb_tssc_conv/dut/b_addr
add wave -noupdate -radix hexadecimal /tb_tssc_conv/dut/b_data
add wave -noupdate -radix hexadecimal /tb_tssc_conv/dut/o_vld
add wave -noupdate -radix hexadecimal /tb_tssc_conv/dut/o_rdy
add wave -noupdate -radix hexadecimal /tb_tssc_conv/dut/o_ch
add wave -noupdate -radix hexadecimal /tb_tssc_conv/dut/o_y
add wave -noupdate -radix hexadecimal /tb_tssc_conv/dut/o_x
add wave -noupdate -radix hexadecimal /tb_tssc_conv/dut/o_acc
add wave -noupdate -radix hexadecimal /tb_tssc_conv/dut/state
add wave -noupdate -radix hexadecimal /tb_tssc_conv/dut/oc
add wave -noupdate -radix hexadecimal /tb_tssc_conv/dut/yc
add wave -noupdate -radix hexadecimal /tb_tssc_conv/dut/xc
add wave -noupdate -radix hexadecimal /tb_tssc_conv/dut/kc
add wave -noupdate -radix hexadecimal /tb_tssc_conv/dut/grp_c
add wave -noupdate -radix hexadecimal /tb_tssc_conv/dut/ng
add wave -noupdate -radix hexadecimal /tb_tssc_conv/dut/grp_vli
add wave -noupdate -radix hexadecimal /tb_tssc_conv/dut/grp_sign
add wave -noupdate -radix hexadecimal /tb_tssc_conv/dut/grp_bli
add wave -noupdate -radix hexadecimal /tb_tssc_conv/dut/grp_colmask
add wave -noupdate -radix hexadecimal /tb_tssc_conv/dut/grp_colval
add wave -noupdate -radix hexadecimal /tb_tssc_conv/dut/act_win
add wave -noupdate -radix hexadecimal /tb_tssc_conv/dut/act_cnt
add wave -noupdate -radix hexadecimal /tb_tssc_conv/dut/acc
add wave -noupdate -radix hexadecimal /tb_tssc_conv/dut/o_ch_r
add wave -noupdate -radix hexadecimal /tb_tssc_conv/dut/o_y_r
add wave -noupdate -radix hexadecimal /tb_tssc_conv/dut/o_x_r
add wave -noupdate -radix hexadecimal /tb_tssc_conv/dut/last_k
add wave -noupdate -radix hexadecimal /tb_tssc_conv/dut/last_g
add wave -noupdate -radix hexadecimal /tb_tssc_conv/dut/last_y
add wave -noupdate -radix hexadecimal /tb_tssc_conv/dut/last_x
add wave -noupdate -radix hexadecimal /tb_tssc_conv/dut/last_oc
add wave -noupdate -radix hexadecimal /tb_tssc_conv/dut/sel_act
add wave -noupdate -radix hexadecimal /tb_tssc_conv/dut/sel_idx
add wave -noupdate -radix hexadecimal /tb_tssc_conv/dut/col_val_w
add wave -noupdate -radix hexadecimal /tb_tssc_conv/dut/bsmac_res
add wave -noupdate -radix hexadecimal /tb_tssc_conv/dut/w_base
add wave -noupdate -radix hexadecimal /tb_tssc_conv/dut/meta_cnt
add wave -noupdate -radix hexadecimal /tb_tssc_conv/dut/ky_u
add wave -noupdate -radix hexadecimal /tb_tssc_conv/dut/kx_u
add wave -noupdate -radix hexadecimal /tb_tssc_conv/dut/yi_c
add wave -noupdate -radix hexadecimal /tb_tssc_conv/dut/xi_c
add wave -noupdate -radix hexadecimal /tb_tssc_conv/dut/in_range
add wave -noupdate -radix hexadecimal /tb_tssc_conv/dut/act_base
add wave -noupdate -radix hexadecimal /tb_tssc_conv/dut/act_stride
TreeUpdate [SetDefaultTree]
WaveRestoreCursors {{Cursor 1} {0 ps} 0}
quietly wave cursor active 0
configure wave -namecolwidth 136
configure wave -valuecolwidth 109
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
configure wave -timelineunits ps
update
WaveRestoreZoom {0 ps} {24455 ps}
