# Simulate the whole shell against the vendor PCIe root-port model.
# The root-port model and its driver come from the DMA core's example design
# (open_example_project on a split two-function xdma core, see work/xdma_ex2/ex.tcl);
# pass that example's "imports" directory.
# Usage: vivado -mode batch -source sim_shell.tcl -tclargs <outdir> <example imports dir> [test name]
set ROOT [file normalize [file join [file dirname [info script]] ..]]
set OUT  [file normalize [lindex $argv 0]]
set TB   [file normalize [lindex $argv 1]]
set TEST [expr {[llength $argv] > 2 ? [lindex $argv 2] : "shell_test"}]
file mkdir $OUT
create_project -force shellsim $OUT/shellsim_prj -part xcu50-fsvh2104-2LV-e
add_files [glob $ROOT/rtl/*.v] $ROOT/rtl/shell_ids.vh
set_property file_type {Verilog Header} [get_files shell_ids.vh]
set_property is_global_include true [get_files shell_ids.vh]
update_compile_order -fileset sources_1
source $ROOT/tcl/blp_bd.tcl
validate_bd_design
save_bd_design
set bd [get_files blp.bd]
make_wrapper -files $bd -top
set wrapper [glob $OUT/shellsim_prj/shellsim.gen/sources_1/bd/blp/hdl/blp_wrapper.v]
puts [exec python3 $ROOT/scripts/gen_level0.py $ROOT/ulp_pins_u50_202210.txt $wrapper $OUT/simgen]
puts [exec python3 $ROOT/scripts/gen_ulp_sim.py $ROOT/ulp_pins_u50_202210.txt $OUT/simgen/ulp_sim.v]
add_files $wrapper $OUT/simgen/level0.v $OUT/simgen/level0_wrapper.v
set_property top level0_wrapper [current_fileset]
generate_target simulation $bd

# vendor testbench with our endpoint, tests and helper tasks
file mkdir $OUT/tb
foreach f {board.v board_common.vh pci_exp_expect_tasks.vh sample_tests.vh sys_clk_gen_ds.v sys_clk_gen.v
           usp_pci_exp_usrapp_cfg.v usp_pci_exp_usrapp_com.v usp_pci_exp_usrapp_rx.v usp_pci_exp_usrapp_tx.v
           pcie_4_c_rp.v xilinx_pcie_uscale_rp.v xp4c_usp_smsw_model_core_top.v} {
  file copy -force $TB/$f $OUT/tb/$f
}
foreach f {tests.vh shell_tasks.vh xilinx_dma_pcie_ep.v sim_axil_slave.v sim_axi_ram.v} { file copy -force $ROOT/sim/$f $OUT/tb/$f }
# hook the helper tasks into the vendor driver module
set fh [open $OUT/tb/usp_pci_exp_usrapp_tx.v r]; set txt [read $fh]; close $fh
regsub -all {\ninteger pfk, pffn;} $txt {} txt
if {![regsub {(reg\s+\[255:0\]\s+testname;)} $txt "\\1\n`include \"shell_tasks.vh\"" txt]} { error "cannot patch usrapp_tx" }
set fh [open $OUT/tb/usp_pci_exp_usrapp_tx.v w]; puts -nonewline $fh $txt; close $fh

add_files -fileset sim_1 [glob $OUT/tb/*.v] [glob $OUT/tb/*.vh] $OUT/simgen/ulp_sim.v
foreach f [get_files -of_objects [get_filesets sim_1] *.vh] { set_property file_type {Verilog Header} $f }
set_property include_dirs $OUT/tb [get_filesets sim_1]
set_property top board [get_filesets sim_1]
set_property top_lib xil_defaultlib [get_filesets sim_1]
update_compile_order -fileset sim_1
set_property -name {xsim.simulate.runtime} -value {0ns} -objects [get_filesets sim_1]
set_property -name {xsim.simulate.xsim.more_options} -value "-testplusarg TESTNAME=$TEST" -objects [get_filesets sim_1]
set_property -name {xsim.simulate.log_all_signals} -value {false} -objects [get_filesets sim_1]
launch_simulation -simset sim_1 -mode behavioral
run -all
puts SIM_FINISHED
