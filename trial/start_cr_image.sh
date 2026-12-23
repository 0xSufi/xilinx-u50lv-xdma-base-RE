#!/bin/bash
# start_cr_image.sh
#
# Run as root after a power cycle (the card then runs AMD's image): restarts the
# FPGA from the clean-room image in the trial flash range and loads XRT's drivers.
# The PCIe link of the card drops for about a second. Nothing is written to flash.
set -u
cd "$(dirname "$(readlink -f "$0")")"
[ "$(id -u)" = 0 ] || { echo "run as root"; exit 1; }
./trial_boot.sh 0x04000000 GO > boot.log 2>&1; rc=$?
/usr/bin/grep -E "link down|link up|BOOT_DONE" boot.log
[ $rc = 0 ] || { echo "restart failed, see $(pwd)/boot.log"; exit 1; }
./bringup.sh mgmt | /usr/bin/grep -E "BRINGUP|trouble" 
./bringup.sh user | /usr/bin/grep -E "BRINGUP|trouble"
rm -f /run/modprobe.d/u50trial.conf
/opt/xilinx/xrt/bin/xrt-smi examine 2>/dev/null | /usr/bin/grep -A3 -E "^Device" | tail -4
