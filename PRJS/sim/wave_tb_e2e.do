onerror {resume}
quietly WaveActivateNextPane {} 0
add wave -noupdate -divider {=== TB ===}
add wave -noupdate -radix hexadecimal /tb_e2e/CLK_PERIOD_NS
add wave -noupdate -radix hexadecimal /tb_e2e/NUM_LAYERS
add wave -noupdate -radix hexadecimal /tb_e2e/IN_BYTES
add wave -noupdate -radix hexadecimal /tb_e2e/OUT_CLASSES
add wave -noupdate -radix hexadecimal /tb_e2e/TOTAL_MACS
add wave -noupdate -radix hexadecimal /tb_e2e/clk
add wave -noupdate -radix hexadecimal /tb_e2e/rst_n
add wave -noupdate -radix hexadecimal /tb_e2e/start
add wave -noupdate -radix hexadecimal /tb_e2e/busy
add wave -noupdate -radix hexadecimal /tb_e2e/done
add wave -noupdate -radix hexadecimal /tb_e2e/cfg_wren
add wave -noupdate -radix hexadecimal /tb_e2e/cfg_addr
add wave -noupdate -radix hexadecimal /tb_e2e/cfg_wdata
add wave -noupdate -radix hexadecimal /tb_e2e/ld_en
add wave -noupdate -radix hexadecimal /tb_e2e/ld_addr
add wave -noupdate -radix hexadecimal /tb_e2e/ld_data
add wave -noupdate -radix hexadecimal /tb_e2e/rd_addr
add wave -noupdate -radix hexadecimal /tb_e2e/rd_data
add wave -noupdate -radix hexadecimal /tb_e2e/out_size
add wave -noupdate -radix hexadecimal /tb_e2e/w_addr
add wave -noupdate -radix hexadecimal /tb_e2e/w_data
add wave -noupdate -radix hexadecimal /tb_e2e/b_addr
add wave -noupdate -radix hexadecimal /tb_e2e/b_data
add wave -noupdate -radix hexadecimal /tb_e2e/proto_err
add wave -noupdate -radix hexadecimal /tb_e2e/w0
add wave -noupdate -radix hexadecimal /tb_e2e/b0
add wave -noupdate -radix hexadecimal /tb_e2e/w1
add wave -noupdate -radix hexadecimal /tb_e2e/b1
add wave -noupdate -radix hexadecimal /tb_e2e/w3
add wave -noupdate -radix hexadecimal /tb_e2e/b3
add wave -noupdate -radix hexadecimal /tb_e2e/w5
add wave -noupdate -radix hexadecimal /tb_e2e/b5
add wave -noupdate -radix hexadecimal /tb_e2e/w6
add wave -noupdate -radix hexadecimal /tb_e2e/b6
add wave -noupdate -radix hexadecimal /tb_e2e/e2e_input
add wave -noupdate -radix hexadecimal /tb_e2e/e2e_golden
add wave -noupdate -radix hexadecimal /tb_e2e/rtl_capture
add wave -noupdate -radix hexadecimal /tb_e2e/layer
add wave -noupdate -radix hexadecimal /tb_e2e/lop
add wave -noupdate -radix hexadecimal /tb_e2e/w_mux
add wave -noupdate -radix hexadecimal /tb_e2e/b_mux
add wave -noupdate -radix hexadecimal /tb_e2e/errors
add wave -noupdate -radix hexadecimal /tb_e2e/cyc
add wave -noupdate -radix hexadecimal /tb_e2e/i
add wave -noupdate -radix hexadecimal /tb_e2e/log_fd
add wave -noupdate -radix hexadecimal /tb_e2e/cfg_start_cyc
add wave -noupdate -radix hexadecimal /tb_e2e/cfg_end_cyc
add wave -noupdate -radix hexadecimal /tb_e2e/load_start_cyc
add wave -noupdate -radix hexadecimal /tb_e2e/load_end_cyc
add wave -noupdate -radix hexadecimal /tb_e2e/infer_start_cyc
add wave -noupdate -radix hexadecimal /tb_e2e/infer_end_cyc
add wave -noupdate -radix hexadecimal /tb_e2e/infer_cycles
add wave -noupdate -radix hexadecimal /tb_e2e/cfg_cycles
add wave -noupdate -radix hexadecimal /tb_e2e/load_cycles
add wave -noupdate -radix hexadecimal /tb_e2e/done_seen
add wave -noupdate -radix hexadecimal /tb_e2e/in_infer
add wave -noupdate -radix hexadecimal /tb_e2e/prev_layer
add wave -noupdate -radix hexadecimal /tb_e2e/layer_start_cyc
add wave -noupdate -radix hexadecimal /tb_e2e/layer_end_cyc
add wave -noupdate -radix hexadecimal /tb_e2e/layer_visited
add wave -noupdate -radix hexadecimal /tb_e2e/layer_closed
add wave -noupdate -radix hexadecimal /tb_e2e/w_rom_reads
add wave -noupdate -radix hexadecimal /tb_e2e/prev_w_addr
add wave -noupdate -radix hexadecimal /tb_e2e/l_cyc
add wave -noupdate -radix hexadecimal /tb_e2e/max_abs_diff
add wave -noupdate -radix hexadecimal /tb_e2e/abs_diff
add wave -noupdate -radix hexadecimal /tb_e2e/diff_signed
add wave -noupdate -radix hexadecimal /tb_e2e/in_nz_cnt
add wave -noupdate -radix hexadecimal /tb_e2e/in_min_u
add wave -noupdate -radix hexadecimal /tb_e2e/in_max_u
add wave -noupdate -radix hexadecimal /tb_e2e/gold_top1_idx
add wave -noupdate -radix hexadecimal /tb_e2e/rtl_top1_idx
add wave -noupdate -radix hexadecimal /tb_e2e/gold_top1_val
add wave -noupdate -radix hexadecimal /tb_e2e/rtl_top1_val
add wave -noupdate -radix hexadecimal /tb_e2e/infer_us
add wave -noupdate -radix hexadecimal /tb_e2e/mops
add wave -noupdate -divider {=== DUT ===}
add wave -noupdate -radix hexadecimal /tb_e2e/dut/MAX_LAYERS
add wave -noupdate -radix hexadecimal /tb_e2e/dut/BUF_AW
add wave -noupdate -radix hexadecimal /tb_e2e/dut/W_AW
add wave -noupdate -radix hexadecimal /tb_e2e/dut/B_AW
add wave -noupdate -radix hexadecimal /tb_e2e/dut/BUF_BYTES
add wave -noupdate -radix hexadecimal /tb_e2e/dut/OP_CONV
add wave -noupdate -radix hexadecimal /tb_e2e/dut/OP_POOL
add wave -noupdate -radix hexadecimal /tb_e2e/dut/OP_FC
add wave -noupdate -radix hexadecimal /tb_e2e/dut/S_IDLE
add wave -noupdate -radix hexadecimal /tb_e2e/dut/S_SETUP
add wave -noupdate -radix hexadecimal /tb_e2e/dut/S_RUN
add wave -noupdate -radix hexadecimal /tb_e2e/dut/S_POOL
add wave -noupdate -radix hexadecimal /tb_e2e/dut/S_LAYER_END
add wave -noupdate -radix hexadecimal /tb_e2e/dut/S_DONE
add wave -noupdate -radix hexadecimal /tb_e2e/dut/PS_IDLE
add wave -noupdate -radix hexadecimal /tb_e2e/dut/PS_FEED
add wave -noupdate -radix hexadecimal /tb_e2e/dut/PS_WAIT
add wave -noupdate -radix hexadecimal /tb_e2e/dut/clk
add wave -noupdate -radix hexadecimal /tb_e2e/dut/rst_n
add wave -noupdate -radix hexadecimal /tb_e2e/dut/start
add wave -noupdate -radix hexadecimal /tb_e2e/dut/busy
add wave -noupdate -radix hexadecimal /tb_e2e/dut/done
add wave -noupdate -radix hexadecimal /tb_e2e/dut/cfg_wren
add wave -noupdate -radix hexadecimal /tb_e2e/dut/cfg_addr
add wave -noupdate -radix hexadecimal /tb_e2e/dut/cfg_wdata
add wave -noupdate -radix hexadecimal /tb_e2e/dut/ld_en
add wave -noupdate -radix hexadecimal /tb_e2e/dut/ld_addr
add wave -noupdate -radix hexadecimal /tb_e2e/dut/ld_data
add wave -noupdate -radix hexadecimal /tb_e2e/dut/rd_addr
add wave -noupdate -radix hexadecimal /tb_e2e/dut/rd_data
add wave -noupdate -radix hexadecimal /tb_e2e/dut/out_size
add wave -noupdate -radix hexadecimal /tb_e2e/dut/w_addr
add wave -noupdate -radix hexadecimal /tb_e2e/dut/w_data
add wave -noupdate -radix hexadecimal /tb_e2e/dut/b_addr
add wave -noupdate -radix hexadecimal /tb_e2e/dut/b_data
add wave -noupdate -radix hexadecimal /tb_e2e/dut/proto_err
add wave -noupdate -radix hexadecimal /tb_e2e/dut/cfg_regs
add wave -noupdate -radix hexadecimal /tb_e2e/dut/layer_idx
add wave -noupdate -radix hexadecimal /tb_e2e/dut/num_layers
add wave -noupdate -radix hexadecimal /tb_e2e/dut/cur_layer
add wave -noupdate -radix hexadecimal /tb_e2e/dut/cur_dims
add wave -noupdate -radix hexadecimal /tb_e2e/dut/buf_a
add wave -noupdate -radix hexadecimal /tb_e2e/dut/buf_b
add wave -noupdate -radix hexadecimal /tb_e2e/dut/cur
add wave -noupdate -radix hexadecimal /tb_e2e/dut/state
add wave -noupdate -radix hexadecimal /tb_e2e/dut/op
add wave -noupdate -radix hexadecimal /tb_e2e/dut/relu
add wave -noupdate -radix hexadecimal /tb_e2e/dut/req_byp
add wave -noupdate -radix hexadecimal /tb_e2e/dut/l_ci
add wave -noupdate -radix hexadecimal /tb_e2e/dut/l_co
add wave -noupdate -radix hexadecimal /tb_e2e/dut/l_h
add wave -noupdate -radix hexadecimal /tb_e2e/dut/l_w
add wave -noupdate -radix hexadecimal /tb_e2e/dut/l_mult
add wave -noupdate -radix hexadecimal /tb_e2e/dut/l_shift
add wave -noupdate -radix hexadecimal /tb_e2e/dut/conv_start
add wave -noupdate -radix hexadecimal /tb_e2e/dut/conv_busy
add wave -noupdate -radix hexadecimal /tb_e2e/dut/conv_done
add wave -noupdate -radix hexadecimal /tb_e2e/dut/conv_in_addr
add wave -noupdate -radix hexadecimal /tb_e2e/dut/conv_w_addr
add wave -noupdate -radix hexadecimal /tb_e2e/dut/conv_b_addr
add wave -noupdate -radix hexadecimal /tb_e2e/dut/conv_o_vld
add wave -noupdate -radix hexadecimal /tb_e2e/dut/conv_o_ch
add wave -noupdate -radix hexadecimal /tb_e2e/dut/conv_o_y
add wave -noupdate -radix hexadecimal /tb_e2e/dut/conv_o_x
add wave -noupdate -radix hexadecimal /tb_e2e/dut/conv_o_acc
add wave -noupdate -radix hexadecimal /tb_e2e/dut/fc_start
add wave -noupdate -radix hexadecimal /tb_e2e/dut/fc_busy
add wave -noupdate -radix hexadecimal /tb_e2e/dut/fc_done
add wave -noupdate -radix hexadecimal /tb_e2e/dut/fc_i_addr
add wave -noupdate -radix hexadecimal /tb_e2e/dut/fc_w_addr
add wave -noupdate -radix hexadecimal /tb_e2e/dut/fc_b_addr
add wave -noupdate -radix hexadecimal /tb_e2e/dut/fc_o_vld
add wave -noupdate -radix hexadecimal /tb_e2e/dut/fc_o_ch
add wave -noupdate -radix hexadecimal /tb_e2e/dut/fc_o_acc
add wave -noupdate -radix hexadecimal /tb_e2e/dut/pool_start
add wave -noupdate -radix hexadecimal /tb_e2e/dut/pool_busy
add wave -noupdate -radix hexadecimal /tb_e2e/dut/pool_done
add wave -noupdate -radix hexadecimal /tb_e2e/dut/pool_in_vld
add wave -noupdate -radix hexadecimal /tb_e2e/dut/pool_in_rdy
add wave -noupdate -radix hexadecimal /tb_e2e/dut/pool_in_data
add wave -noupdate -radix hexadecimal /tb_e2e/dut/pool_out_vld
add wave -noupdate -radix hexadecimal /tb_e2e/dut/pool_out_data
add wave -noupdate -radix hexadecimal /tb_e2e/dut/req_q
add wave -noupdate -radix hexadecimal /tb_e2e/dut/eng_o_acc
add wave -noupdate -radix hexadecimal /tb_e2e/dut/req_qnext
add wave -noupdate -radix hexadecimal /tb_e2e/dut/eng_rd_addr
add wave -noupdate -radix hexadecimal /tb_e2e/dut/eng_rd_data
add wave -noupdate -radix hexadecimal /tb_e2e/dut/pool_state
add wave -noupdate -radix hexadecimal /tb_e2e/dut/pool_plane
add wave -noupdate -radix hexadecimal /tb_e2e/dut/pool_pix
add wave -noupdate -radix hexadecimal /tb_e2e/dut/pool_oi
add wave -noupdate -radix hexadecimal /tb_e2e/dut/pool_oy
add wave -noupdate -radix hexadecimal /tb_e2e/dut/pool_ox
add wave -noupdate -radix hexadecimal /tb_e2e/dut/pool_plane_w
add wave -noupdate -radix hexadecimal /tb_e2e/dut/pool_ow
add wave -noupdate -radix hexadecimal /tb_e2e/dut/pool_row
add wave -noupdate -radix hexadecimal /tb_e2e/dut/pool_col
add wave -noupdate -radix hexadecimal /tb_e2e/dut/pool_src_full
add wave -noupdate -radix hexadecimal /tb_e2e/dut/pool_dst_full
add wave -noupdate -radix hexadecimal /tb_e2e/dut/pool_src_addr
add wave -noupdate -radix hexadecimal /tb_e2e/dut/pool_dst_addr
add wave -noupdate -radix hexadecimal /tb_e2e/dut/conv_dst_full
add wave -noupdate -radix hexadecimal /tb_e2e/dut/conv_dst_addr
add wave -noupdate -radix hexadecimal /tb_e2e/dut/dst_we
add wave -noupdate -radix hexadecimal /tb_e2e/dut/dst_waddr
add wave -noupdate -radix hexadecimal /tb_e2e/dut/dst_wdata
TreeUpdate [SetDefaultTree]
WaveRestoreCursors {{Cursor 1} {13000 ps} 0}
quietly wave cursor active 1
configure wave -namecolwidth 169
configure wave -valuecolwidth 120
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
WaveRestoreZoom {0 ps} {30250 ps}
