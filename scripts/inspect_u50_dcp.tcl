# Inspect the plain-U50 dev platform's routed static checkpoint (reference only)
set dcp [lindex $argv 0]
set out [lindex $argv 1]
file mkdir $out
open_checkpoint $dcp
set f [open $out/summary.txt w]
puts $f "PART [get_property PART [current_design]]"
puts $f "TOP [get_property TOP [current_design]]"
puts $f "=== pblocks ==="
foreach pb [get_pblocks] {
  puts $f "$pb | cells=[get_cells -quiet -of $pb] | grid=[get_property GRID_RANGES $pb] | contain=[get_property CONTAIN_ROUTING $pb] | excl=[get_property EXCLUDE_PLACEMENT $pb] | snap=[get_property SNAPPING_MODE $pb] | parent=[get_property PARENT $pb]"
}
puts $f "=== reconfigurable cells ==="
foreach c [get_cells -hier -filter {HD.RECONFIGURABLE==1}] { puts $f "$c ref=[get_property REF_NAME $c] bb=[get_property IS_BLACKBOX $c] npins=[llength [get_pins -of $c]]" }
puts $f "=== hierarchy depth<=4 ==="
proc walk {f c d} {
  if {$d > 4} return
  foreach k [lsort [get_cells -quiet -filter {IS_PRIMITIVE==0} $c/*]] {
    puts $f "[string repeat {  } $d]$k  ref=[get_property REF_NAME $k] orig=[get_property ORIG_REF_NAME $k] prims=[llength [get_cells -quiet -hier -filter {IS_PRIMITIVE==1} $k/*]]"
    walk $f $k [expr {$d+1}]
  }
}
foreach k [lsort [get_cells -filter {IS_PRIMITIVE==0}]] {
  puts $f "$k ref=[get_property REF_NAME $k] orig=[get_property ORIG_REF_NAME $k]"
  walk $f $k 1
}
puts $f "=== clocks ==="
close $f
report_clocks -file $out/clocks.rpt
set f [open $out/hardblocks.txt w]
foreach c [get_cells -hier -filter {REF_NAME=~PCIE4* || REF_NAME=~GT*_COMMON || REF_NAME=~GT*_CHANNEL || REF_NAME=~MMCM* || REF_NAME=~PLL* || REF_NAME=~BUFG* || REF_NAME=~ICAP* || REF_NAME=~STARTUP* || REF_NAME=~BSCAN* || REF_NAME=~HBM* || REF_NAME=~IBUFDS_GT*}] {
  puts $f "$c ref=[get_property REF_NAME $c] loc=[get_property LOC $c]"
}
close $f
# PCIe primitive attributes
set f [open $out/pcie_attrs.txt w]
foreach c [get_cells -hier -filter {REF_NAME=~PCIE4*}] {
  puts $f "### $c"
  foreach p [lsort [list_property $c]] { puts $f "$p = [get_property $p $c]" }
}
close $f
# boundary pins of RP cell
set f [open $out/rp_pins.txt w]
foreach c [get_cells -hier -filter {HD.RECONFIGURABLE==1}] {
  foreach p [lsort -dictionary [get_pins -of $c]] {
    puts $f "$p dir=[get_property DIRECTION $p] partpin=[get_property HD.PARTPIN_LOCS $p] ppin_loc=[get_property HD.ASSIGNED_PPLOCS $p]"
  }
}
close $f
set f [open $out/ports.txt w]
foreach p [lsort -dictionary [get_ports]] { puts $f "$p dir=[get_property DIRECTION $p] loc=[get_property PACKAGE_PIN $p] std=[get_property IOSTANDARD $p]" }
close $f
report_utilization -hierarchical -hierarchical_depth 4 -file $out/util_hier.rpt
puts "INSPECT_DONE"
