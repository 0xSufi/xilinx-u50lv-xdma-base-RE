# Implement the static region together with the first (empty) reconfigurable module
# and write the base deliverables:
#   base_full.bit         full bitstream for the flash image
#   base_ulp_partial.bit  partial bitstream of the empty dynamic region
#   hw_bb_locked.dcp      routed, locked static region with a black-box dynamic region
#
# The design is assembled the way the Vitis linker assembles it (a DFX project: static
# checkpoint + the dynamic region's block design as reconfigurable module), so that the
# block design's IP constraints are evaluated in the complete design, with the real
# clocks. Baking them into an out-of-context checkpoint gives wrong values.
#
# Needs <outdir>/static_synth.dcp (build_static_synth.tcl).
# Usage: vivado -mode batch -source build_dfx.tcl -tclargs <outdir> [jobs]
set ROOT [file normalize [file join [file dirname [info script]] ..]]
set OUT  [file normalize [lindex $argv 0]]
set JOBS [expr {[llength $argv] > 1 ? [lindex $argv 1] : 16}]
set PART xcu50-fsvh2104-2LV-e
set RP   level0_i/ulp
if {![file exists $OUT/static_synth.dcp]} { error "missing $OUT/static_synth.dcp" }

# the parameters the Vitis linker sets for its own project
set_param project.loadTopLevelOOCConstrs 1
set_param project.enablePRFlowIPI 1
set_param project.gatelevelSubdesign 1
set_param bd.skipSupportedIPCheck true
set_param bd.hooks.addr.debug_scoped_use_ms_name 1
set_param general.maxThreads [expr {$JOBS > 32 ? 32 : $JOBS}]

create_project -force dfx $OUT/dfx_prj -part $PART
set_property design_mode GateLvl [current_fileset]
set_property board_part_repo_paths $ROOT/board [current_project]
set_property board_part xilinx.com:au50lv:part0:1.0 [current_project]
set_property ip_repo_paths $ROOT/iprepo [current_project]
update_ip_catalog
# keep synthesised IP across rebuilds
config_ip_cache -use_cache_location $OUT/ipcache
set_property PR_FLOW 1 [current_project]
set_property mem.enable_memory_map_generation 0 [current_project]

add_files $OUT/static_synth.dcp
create_partition_def -name my_pd -module ulp
create_reconfig_module -name my_rm -partition_def [get_partition_defs my_pd] -top ulp
set_property use_blackbox_stub false [get_filesets my_rm -of_objects [get_reconfig_modules my_rm]]
set_property USE_BLACKBOX_STUB 0 [get_partition_defs my_pd]
create_pr_configuration -name config_1 -partitions [list $RP:my_rm]
set_property AUTO_IMPORT 0 [get_pr_configuration config_1]
set_property USE_BLACKBOX 0 [get_pr_configuration config_1]
import_files -norecurse $ROOT/ulp_bd/ulp.bd -of_objects [get_reconfig_modules my_rm]
set bd [get_files ulp.bd]
open_bd_design $bd
validate_bd_design -force
save_bd_design
generate_target all $bd

# Boundary clocks of the module for its out-of-context synthesis.
set ooc [get_files -of_objects $bd -norecurse -filter {FILE_TYPE == "XDC" && USED_IN =~ "*out_of_context*"}]
if {[llength $ooc] != 1} { error "expected one out-of-context constraint file, found [llength $ooc]" }
set used_in [get_property USED_IN [lindex $ooc 0]]
file copy -force [lindex $ooc 0] $OUT/ulp_ooc_copy.xdc
set f [add_files $OUT/ulp_ooc_copy.xdc -fileset [current_fileset -constrset]]
set_property USED_IN $used_in $f
set_property PROCESSING_ORDER EARLY $f
move_files [get_files $OUT/ulp_ooc_copy.xdc] -of_objects [get_reconfig_modules my_rm] -quiet
set_property PROCESSING_ORDER LATE [get_files $OUT/ulp_ooc_copy.xdc]

# Floorplan of the dynamic region, then the constraints the development platform also
# applies to every kernel build (hooks/impl.xdc). In that order: the second file
# nests its per-SLR pblocks inside the region's pblock, which must already exist
# (in a kernel build it comes with the locked static checkpoint).
foreach x [list $ROOT/xdc/dynamic_region.xdc $ROOT/xdc/ulp_impl.xdc] {
  set f [add_files $x -fileset [current_fileset -constrset]]
  set_property USED_IN {implementation} $f
  set_property PROCESSING_ORDER EARLY $f
}
reorder_files -fileset [current_fileset -constrset] -front [get_files $ROOT/xdc/dynamic_region.xdc]

# The platform's pre-/post-optimisation settings, applied to the linked design.
set fh [open $OUT/dfx_init_post.tcl w]
puts $fh "set n \[llength \[get_pblocks -quiet -filter {PARENT == pblock_dynamic_region}\]\]"
puts $fh "puts \"DFX child pblocks of the dynamic region: \$n\""
puts $fh "if {\$n == 0} { error {per-SLR pblocks are not nested in pblock_dynamic_region} }"
puts $fh "source $ROOT/tcl/ulp_preopt.tcl"
puts $fh "source $ROOT/tcl/ulp_postopt_pins.tcl"
close $fh
set impl [get_runs impl_1]
# 250 MHz across the static/dynamic boundary on a -2LV part needs the extra effort
set_property strategy Performance_ExplorePostRoutePhysOpt $impl
add_files -fileset utils_1 -norecurse $OUT/dfx_init_post.tcl
set_property STEPS.INIT_DESIGN.TCL.POST [get_files -of_objects [get_filesets utils_1] $OUT/dfx_init_post.tcl] $impl
catch {set_property PR_CONFIGURATION config_1 $impl}
set_property STEPS.PHYS_OPT_DESIGN.IS_ENABLED true $impl
set_property STEPS.POST_ROUTE_PHYS_OPT_DESIGN.IS_ENABLED true $impl
puts "DFX top=[get_property top [current_fileset]] config=[get_property PR_CONFIGURATION $impl]"

proc stage {name} {
  puts "STAGE_DONE $name [clock format [clock seconds] -format %H:%M:%S]"
  flush stdout
}
proc run_done {run what} {
  wait_on_run $run
  if {[get_property PROGRESS [get_runs $run]] != "100%"} {
    puts "$what [get_property STATUS [get_runs $run]]"
    exit 1
  }
}

launch_runs my_rm_synth_1 -jobs $JOBS
run_done my_rm_synth_1 DFX_SYNTH_FAILED
stage rm_synth
launch_runs impl_1 -jobs $JOBS
run_done impl_1 DFX_IMPL_FAILED
stage route

open_run impl_1
write_checkpoint -force $OUT/impl_routed.dcp
report_timing_summary -max_paths 20 -file $OUT/impl_timing.rpt
report_utilization -hierarchical -hierarchical_depth 3 -file $OUT/impl_util.rpt
report_utilization -pblocks [get_pblocks pblock_dynamic_region] -file $OUT/impl_util_dynamic.rpt
report_route_status -file $OUT/impl_route_status.rpt
report_drc -file $OUT/impl_drc.rpt
report_clocks -file $OUT/impl_clocks.rpt
set f [open $OUT/impl_exceptions.rpt w]
puts $f [report_exceptions -return_string]
close $f
set wns [get_property SLACK [get_timing_paths -max_paths 1 -setup]]
set whs [get_property SLACK [get_timing_paths -max_paths 1 -hold]]
puts "TIMING wns=$wns whs=$whs"

write_bitstream -force -cell $RP $OUT/base_ulp_partial.bit
write_bitstream -force -no_partial_bitfile $OUT/base_full.bit
stage bitstream

# Static-only, routing-locked checkpoint for the development platform.
update_design -cell $RP -black_box
lock_design -level routing
write_checkpoint -force $OUT/hw_bb_locked.dcp
puts "IMPL_DONE"
