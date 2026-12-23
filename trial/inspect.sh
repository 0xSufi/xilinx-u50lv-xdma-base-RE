#!/bin/bash
# Read-only look at whatever shell is on the card, without any driver bound.
B0=0000:21:00.0; B1=0000:21:00.1; T=/data2/alveoU50/trial; S=/sys/bus/pci/devices
for b in $B0 $B1; do
  echo "== $b id=$(setpci -s $b 0.l) class=$(setpci -s $b 8.l) subsys=$(setpci -s $b 2c.l) cmd=$(setpci -s $b COMMAND)"
  echo "   vsec@e80: $(setpci -s $b e80.l) $(setpci -s $b e84.l) $(setpci -s $b e88.l) $(setpci -s $b e8c.l)"
done
setpci -s $B0 COMMAND=2:2; setpci -s $B1 COMMAND=2:2
R=$S/$B0/resource0
echo "-- mgmt cap table @0x1f20000"; $T/regio $R r 0x1f20000 12
echo "-- uuid rom @0x1f21000 (mine) / 0x1f04000 (AMD)"; $T/regio $R r 0x1f21000 8; $T/regio $R r 0x1f04000 8
echo "-- gate @0x1f22000";            $T/regio $R r 0x1f22000 4
echo "-- hwicap SR/WFV";              $T/regio $R r 0x1e88110 2
echo "-- flash ctrl @0x1f06060";      $T/regio $R r 0x1f06060 3
