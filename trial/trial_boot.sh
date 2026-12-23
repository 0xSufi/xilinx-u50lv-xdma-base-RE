#!/bin/bash
# Warm-restart the U50LV FPGA from a chosen flash address, then re-enumerate it.
# Run as root on the server. Nothing here writes to the flash.
#   trial_boot.sh <wbstar> dry|GO
# wbstar 0x04000000 = trial image; 0x0 = factory header (which jumps to AMD's image).
set -u
WB=${1:?wbstar}; MODE=${2:?dry|GO}
B0=0000:21:00.0; B1=0000:21:00.1; BR=0000:20:03.1; ICAP=0x1e88000
T=/data2/alveoU50/trial; S=/sys/bus/pci/devices
log(){ echo "[$(date +%T.%N | cut -c1-12)] $*"; sync -f /data2/alveoU50/trial 2>/dev/null; }
dl(){ local v; v=$(setpci -s $BR CAP_EXP+12.w); echo $(( (0x$v >> 13) & 1 )); }
log "start wbstar=$WB mode=$MODE"
lspci -nn -s 21:00 || true
[ -e $S/$B0 ] || { log "ABORT: $B0 missing"; exit 1; }
[ "$(cat $S/$B0/vendor)" = 0x10ee ] || { log "ABORT: not a Xilinx device"; exit 1; }
# Leave the flash's extended-address register at 0, so a 3-byte read from address 0 still finds the factory image.
F=$(ls /dev/xfpga/flash.m* 2>/dev/null | head -1)
[ -n "$F" ] && { dd if=$F of=/dev/null bs=4096 count=1 2>/dev/null && log "flash address register reset via read @0"; }
AP=$(cat /sys/bus/pci/drivers_autoprobe); echo 0 > /sys/bus/pci/drivers_autoprobe
restore_ap(){ echo $AP > /sys/bus/pci/drivers_autoprobe; }
D1=$(basename "$(readlink $S/$B1/driver 2>/dev/null)" 2>/dev/null); D0=$(basename "$(readlink $S/$B0/driver 2>/dev/null)" 2>/dev/null)
log "drivers: $B0=${D0:-none} $B1=${D1:-none}"
[ -n "${D1:-}" ] && { echo $B1 > $S/$B1/driver/unbind; log "unbound $B1"; }
[ -n "${D0:-}" ] && { echo $B0 > $S/$B0/driver/unbind; log "unbound $B0"; }
sleep 1
setpci -s $B0 COMMAND=2:2
log "command reg: $(setpci -s $B0 COMMAND)"
$T/icapjump $S/$B0/resource0 $ICAP $WB probe || { log "ABORT: probe failed"; rebind=1; }
if [ -z "${rebind:-}" ]; then $T/icapjump $S/$B0/resource0 $ICAP $WB fifo || { log "ABORT: fifo test failed"; rebind=1; }; fi
if [ "$MODE" != GO ] || [ -n "${rebind:-}" ]; then
  log "not sending; rebinding drivers"
  [ -n "${D0:-}" ] && echo $B0 > /sys/bus/pci/drivers/$D0/bind
  sleep 3
  [ -n "${D1:-}" ] && [ ! -e $S/$B1/driver ] && echo $B1 > /sys/bus/pci/drivers/$D1/bind
  restore_ap; sleep 2; lspci -k -s 21:00 | /usr/bin/grep -E '^21|in use'; log "DRY_DONE"; exit 0
fi
# PCI rescan binds drivers regardless of drivers_autoprobe, so take the XRT modules out
# until the new image has been inspected (load them by hand afterwards).
# udev would auto-load them again when the device re-appears; block that until reboot or
# until /run/modprobe.d/u50trial.conf is removed ("modprobe xclmgmt" by name still works).
mkdir -p /run/modprobe.d && printf 'blacklist xocl\nblacklist xclmgmt\n' > /run/modprobe.d/u50trial.conf
rmmod xocl 2>/dev/null; rmmod xclmgmt 2>/dev/null
if lsmod | /usr/bin/grep -qE '^(xocl|xclmgmt) '; then log "ABORT: XRT modules still loaded"; restore_ap; exit 1; fi
log "XRT modules unloaded"
DEVCTL=$(setpci -s $BR CAP_EXP+8.w); BCTL=$(setpci -s $BR BRIDGE_CONTROL)
log "bridge devctl=$DEVCTL bctl=$BCTL link=$(dl)"
setpci -s $BR CAP_EXP+8.w=0:000f          # no error reporting from the port while the link drops
setpci -s $BR BRIDGE_CONTROL=0:0002      # no SERR forwarding
$T/icapjump $S/$B0/resource0 $ICAP $WB GO
echo 1 > $S/$B1/remove; echo 1 > $S/$B0/remove
log "removed functions; watching link"
down=0
for i in $(seq 1 100); do l=$(dl); [ $l = 0 ] && [ $down = 0 ] && { down=1; log "link down (t=${i}00ms)"; }; [ $l = 1 ] && [ $down = 1 ] && { log "link up (t=${i}00ms)"; break; }; sleep 0.1; done
[ $down = 0 ] && log "WARNING: link never went down"
sleep 1
setpci -s $BR BRIDGE_CONTROL=40:40; sleep 0.5; setpci -s $BR BRIDGE_CONTROL=0:40; sleep 1.5
log "after hot reset: link=$(dl) lnksta=$(setpci -s $BR CAP_EXP+12.w) devsta=$(setpci -s $BR CAP_EXP+a.w)"
setpci -s $BR CAP_EXP+a.w=000f           # clear latched status bits
setpci -s $BR CAP_EXP+8.w=$DEVCTL; setpci -s $BR BRIDGE_CONTROL=$BCTL
echo 1 > $S/$BR/rescan; sleep 2
restore_ap
lspci -nn -s 21:00 || true
lspci -k -s 21:00 | /usr/bin/grep -E 'in use' && log "WARNING: a driver bound"
for b in $B0 $B1; do [ -e $S/$b ] && lspci -vv -s $b | /usr/bin/grep -E 'Region|LnkSta:|Vendor Specific|Subsystem|in use'; done
log "BOOT_DONE"
