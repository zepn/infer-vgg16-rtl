#!/bin/tclsh
# -
# compile.do
# =====
# Compile Testbench for PBL (VGG16)
#
#  <chaelj@solidwt.co.kr> +2026.12.10
# -



# =====
# -. Procedure to compile file
# =====
proc compile_file {src_file target} {
  try {
    if { [string equal -nocase ${target} "HDL"] } {
      set version 93
    } elseif { [string equal -nocase ${target} "TB"] } {
      set version 2008
    } else {
      puts "Warning: Unknown target ${target}"
      return
    }

    if { [string match "*.vhd" ${src_file}] || [string match "*.vhdl" ${src_file}] } {
      # Case for VHDL. [ -autoorder, -just p/b/e/a ]
      vcom -quiet -mixedsvvh l -${version} -work work ${src_file}
    } elseif { [string match "*.v" ${src_file}] || [string match "*.sv" ${src_file}] } {
      # Case for Verilog/SystemVerilog. [ -mfcu ]
      vlog -quiet -work work ${src_file}
    } else {
      # Other cases.
      puts "Warning: Unknown file type for ${src_file}"
    }
    return 0
  } on error {msg} {
    return -1
  }
}


# =====
# -. Procedure to compile file with auto order
# =====
proc compile_autoorder {src_files target} {
  set pending_files ${src_files}
  set max_passes 5
  set pass 1

  while { [llength ${pending_files}] > 0 && ${pass} <= ${max_passes} } {
    puts "Compiling [llength ${pending_files}] file(s)... RETRY ${pass} of ${max_passes}"

    set failed_files {}

    foreach single_file ${pending_files} {
      if { [compile_file ${single_file} ${target}] != 0 } {
        lappend failed_files ${single_file}
      }
    }

    if { [llength ${failed_files}] == [llength ${pending_files}] } {
      puts "Failed to compile [llength ${pending_files}] file(s):"
      foreach failed_file ${failed_files} {
        puts "${failed_file}"
      }
      break
    }

    set pending_files ${failed_files}
    incr pass
  }
}


# =====
# -. Procedure to compile all of files
# =====
proc compile_all {src_dir target} {
  set ext_points {
    "vhd"
    "vhdl"
    "v"
    "sv"
  }

  foreach ext ${ext_points} {
    set src_files [glob -nocomplain [file join ${src_dir} "*.${ext}"]]

    if { [llength ${src_files}] != 0 } {
      puts "\nStarting compile files: ${src_dir}/*.${ext}"
      compile_autoorder ${src_files} ${target}
    }
  }

  set sub_dirs [glob -nocomplain -types d [file join ${src_dir} *]]
  foreach sub_dir ${sub_dirs} {
    compile_all ${sub_dir} ${target}
  }
}


# =====
# 1. Set variables
# =====
set src_directory "../../SRCS"
set hdl_directory "${src_directory}/hdl"
set tb_directory "${src_directory}/tb"


# =====
# 2. Map library
# =====
vlib work
vmap work work


# =====
# 3. Compile files
# =====
puts "\n===      Compile HDL/TB      ==="
compile_all ${hdl_directory} "HDL"
compile_all ${tb_directory} "TB"


# =====
# 4. Refresh
# =====
vcom -refresh -work work
vlog -refresh -work work

