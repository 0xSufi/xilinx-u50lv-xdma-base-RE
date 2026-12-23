set dcp [lindex $argv 0]
set out [lindex $argv 1]
open_checkpoint $dcp
set f [open $out/hier_deep.txt w]
proc walk {f c d maxd} {
  foreach k [lsort -dictionary [get_cells -quiet -filter {IS_PRIMITIVE==0} $c/*]] {
    puts $f "[string repeat { } $d][file tail $k] | ref=[get_property REF_NAME $k] | orig=[get_property ORIG_REF_NAME $k]"
    if {$d < $maxd} { walk $f $k [expr {$d+1}] $maxd }
  }
}
puts $f "level0_i/blp/blp_i"
walk $f level0_i/blp/blp_i 1 7
puts $f "level0_i/ii_level0_pipe/inst/pxi_ii_core/inst"
walk $f level0_i/ii_level0_pipe/inst/pxi_ii_core/inst 1 3
close $f
# interface pins of the main subsystem blocks
set f [open $out/subsys_pins.txt w]
foreach c {level0_i/blp/blp_i/ss_hif level0_i/blp/blp_i/ss_cmc level0_i/blp/blp_i/ss_cmp level0_i/blp/blp_i/PLP level0_i/blp/blp_i/PLP/ss_dma level0_i/blp/blp_i/PLP/ss_fic level0_i/blp/blp_i/PLP/ss_ert level0_i/blp/blp_i/PLP/ss_cmp level0_i/blp/blp_i/PLP/plp_axi level0_i/blp/blp_i/blp_axi level0_i/blp/blp_i/freerun_clk level0_i/blp/blp_i/ii_level0_wire level0_i/blp level0_i/ii_level0_pipe} {
  puts $f "### $c"
  set d [dict create]
  foreach p [get_pins -quiet -of [get_cells $c]] {
    set n [file tail $p]; regsub {\[[0-9]+\]$} $n {} b
    dict incr d "$b [get_property DIRECTION $p]"
  }
  foreach k [lsort -dictionary [dict keys $d]] { puts $f "  $k x[dict get $d $k]" }
}
close $f
# static cells physically inside dynamic-region frames: placement summary of pipe + top-level ports
set f [open $out/pipe_place.txt w]
foreach c [get_cells -hier -filter {IS_PRIMITIVE==1 && NAME=~level0_i/ii_level0_pipe/*} ] { puts $f "$c [get_property REF_NAME $c] [get_property LOC $c] [get_property BEL $c]" }
close $f
set f [open $out/top_ports_nets.txt w]
foreach p [lsort -dictionary [get_ports]] { puts $f "$p [get_property DIRECTION $p] [get_property PACKAGE_PIN $p] [get_property IOSTANDARD $p] -> [lrange [get_cells -quiet -of [get_pins -quiet -leaf -of [get_nets -quiet -of $p]]] 0 2]" }
close $f
# timing/clock info at the boundary
report_clock_networks -file $out/clock_networks.rpt
# can sub-blocks be written out?
foreach {c name} {level0_i/blp/blp_i/ss_cmc ss_cmc level0_i/blp/blp_i/ss_cmp ss_cmp} {
  if {[catch {write_checkpoint -force -cell $c $out/carve_$name.dcp} e]} { puts "CARVE_FAIL $name: $e" } else { puts "CARVE_OK $name" }
}
if {[catch {write_verilog -force -mode synth_stub -cell level0_i/blp $out/blp_stub.v} e]} { puts "STUB_FAIL: $e" } else { puts "STUB_OK" }
puts "HIER_DONE"
