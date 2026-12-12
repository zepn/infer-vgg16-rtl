#!/bin/tclsh
# -
# run.do
# =====
# Run Testbench for OBC PM sdram
#
#  <chaelj@solidwt.co.kr> +2026.12.10
# -



# =====
# 1. Set variables
# =====
set tb_top tb_tssc_conv
#set tb_top tb_tssc
#set tb_top tb_e2e

#set tb_top tb_conv
#set tb_top tb_fc
#set tb_top tb_pool
#set tb_top tb_requant


# =====
# 2. Simulation
# =====
vsim -t 1ps           \
     -L work          \
     -voptargs="+acc" \
     -onfinish stop   \
     work.${tb_top}


# =====
# 3. Create waves
# =====
do wave_tb_tssc_conv.do
#do wave_tb_tssc.do
#do wave_tb_e2e.do

#do wave_tb_conv.do
#do wave_tb_fc.do
#do wave_tb_pool.do
#do wave_tb_requant.do


# =====
# 4. Run
# =====
puts "\n=== Start Simulation ${tb_top} ===\n"
#do ../bind.tcl

#set run_flag 0
#live_simulation

