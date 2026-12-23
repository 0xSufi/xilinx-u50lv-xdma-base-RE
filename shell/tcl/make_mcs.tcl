# Flash image for the base package: the full bitstream at the user-image offset
# AMD uses on the U50/U50LV (the golden image below 0x01002000 is left alone).
# Usage: vivado -mode batch -source make_mcs.tcl -tclargs <base_full.bit> <partition.mcs>
set bit [lindex $argv 0]
set mcs [lindex $argv 1]
write_cfgmem -force -format mcs -size 128 -interface SPIx4 -loadbit "up 0x01002000 $bit" -file $mcs
puts "MCS_DONE [file exists $mcs]"
