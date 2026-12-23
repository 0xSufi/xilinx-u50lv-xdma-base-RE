#!/bin/bash
# local run of the full-shell simulation (single simulation process)
O=/data4/ex-cc/alveoU50/work/shellsim
mkdir -p $O && cd $O
source /data2/code/vitis/Xilinx/Vivado/2022.1/settings64.sh
vivado -mode batch -nojournal -log $O/sim_vivado.log -source /data4/ex-cc/alveoU50/shell/sim/sim_shell.tcl -tclargs $O /data4/ex-cc/alveoU50/work/xdma_ex2/exdes/xdma_0_ex/imports > $O/sim.out 2>&1
echo "SIM_EXIT rc=$?" >> $O/sim.out
