# Synthesise the static region with the dynamic region as a black box.
# Usage: vivado -mode batch -source build_static_synth.tcl -tclargs <outdir> [jobs]
set ROOT [file normalize [file join [file dirname [info script]] ..]]
set OUT  [file normalize [lindex $argv 0]]
set JOBS [expr {[llength $argv] > 1 ? [lindex $argv 1] : 16}]
set PART xcu50-fsvh2104-2LV-e
file mkdir $OUT
create_project -force static $OUT/static_prj -part $PART
add_files [glob $ROOT/rtl/*.v] $ROOT/rtl/shell_ids.vh
set_property file_type {Verilog Header} [get_files shell_ids.vh]
set_property is_global_include true [get_files shell_ids.vh]
update_compile_order -fileset sources_1
source $ROOT/tcl/blp_bd.tcl
validate_bd_design
save_bd_design
set bd [get_files blp.bd]
make_wrapper -files $bd -top
set wrapper [glob $OUT/static_prj/static.gen/sources_1/bd/blp/hdl/blp_wrapper.v]
puts [exec python3 $ROOT/scripts/check_ids.py]
puts [exec python3 $ROOT/scripts/gen_level0.py $ROOT/ulp_pins_u50_202210.txt $wrapper $OUT/gen]
add_files $wrapper $OUT/gen/level0.v $OUT/gen/level0_wrapper.v $OUT/gen/ulp_bb.v
add_files -fileset constrs_1 $ROOT/xdc/static_pins.xdc
set_property top level0_wrapper [current_fileset]
update_compile_order -fileset sources_1
generate_target all $bd
foreach r [create_ip_run $bd] { }
launch_runs synth_1 -jobs $JOBS
wait_on_run synth_1
if {[get_property PROGRESS [get_runs synth_1]] != "100%"} { puts "STATIC_SYNTH_FAILED"; exit 1 }
open_run synth_1 -name synth_1
# The black-box cell of the dynamic region is the reconfigurable partition; the DFX
# project that implements the design identifies it by this property.
set_property HD.RECONFIGURABLE true [get_cells level0_i/ulp]
write_checkpoint -force $OUT/static_synth.dcp
report_utilization -file $OUT/static_synth_util.rpt
puts "STATIC_SYNTH_DONE"
