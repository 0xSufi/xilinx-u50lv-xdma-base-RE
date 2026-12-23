#!/bin/bash
cd /data4/ex-cc/alveoU50/work/xdma_ex
source /data2/code/vitis/Xilinx/Vivado/2022.1/settings64.sh
vivado -mode batch -nojournal -log sim_vivado.log -source sim.tcl > sim.out 2>&1
echo "SIM_EXIT rc=$?" >> sim.out
