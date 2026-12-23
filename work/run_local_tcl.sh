#!/bin/bash
# run_local_tcl.sh <build dir> <name> <tcl> [args...] : one Vivado batch job on the workstation
b=$1; name=$2; tcl=$3; shift 3
source /data2/code/vitis/Xilinx/Vivado/2022.1/settings64.sh
mkdir -p $b/$name.run && cd $b/$name.run
vivado -mode batch -nojournal -log $b/$name.log -source $tcl -tclargs "$@" > $b/$name.out 2>&1
echo "EXIT rc=$?" >> $b/$name.out
