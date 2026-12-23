#!/bin/bash
# After trial_boot.sh: load XRT's drivers on the new image one at a time, stopping at the first sign of trouble.
#   bringup.sh mgmt | user | status
S=/sys/bus/pci/devices; B0=0000:21:00.0; B1=0000:21:00.1
log(){ echo "[$(date +%T)] $*"; sync -f /data2/alveoU50/trial 2>/dev/null; }
bad(){ dmesg | tail -400 | /usr/bin/grep -cE 'kernel BUG|Oops|Call Trace|mailbox error detected'; }
case "$1" in
 mgmt) log "loading xclmgmt"; modprobe xclmgmt; sleep 8
       lspci -k -s $B0 | /usr/bin/grep 'in use'; log "trouble lines in kernel log: $(bad)"
       dmesg | /usr/bin/grep xclmgmt | tail -400 | /usr/bin/grep -iE 'fail|error|bad|firmware|uuid|ready|Created subdev' | tail -40 | cut -c1-200 ;;
 user) log "loading xocl"; modprobe xocl; sleep 10
       lspci -k -s $B1 | /usr/bin/grep 'in use'; log "trouble lines in kernel log: $(bad)"
       dmesg | /usr/bin/grep 'xocl 0000' | tail -400 | /usr/bin/grep -iE 'fail|error|bad|uuid|ready|Created subdev|peer' | tail -40 | cut -c1-200 ;;
 status) lspci -nnk -s 21:00; log "trouble lines in kernel log: $(bad)"; sysctl kernel.panic_on_oops; ls /run/modprobe.d/ 2>/dev/null ;;
esac
log "BRINGUP_$1_DONE"
