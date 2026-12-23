#!/bin/bash
# pftest_local.sh <platform repo dir> <tag>: compile and link a test kernel against the platform.
REPO=$(realpath "$1"); TAG=$2
T=/data4/ex-cc/alveoU50/work/pftest/$TAG
rm -rf "$T" && mkdir -p "$T" && cd "$T" || exit 1
source /data2/code/vitis/Xilinx/Vivado/2022.1/settings64.sh
export XILINX_VITIS=/data2/code/vitis/Xilinx/Vitis/2022.1
export XILINX_HLS=/data2/code/vitis/Xilinx/Vitis_HLS/2022.1
export PATH=$XILINX_VITIS/bin:$XILINX_HLS/bin:$PATH
export PLATFORM_REPO_PATHS=$REPO
PF=xilinx_u50lv_gen3x4_xdma_cr_202210_1
SRC=/data4/ex-cc/alveoU50/work/pftest/src/vadd.cpp
{
platforminfo -p $PF > platforminfo.txt 2>&1 || echo PLATFORMINFO_FAILED
v++ -c -t hw --platform $PF -k vadd -o vadd.xo $SRC --temp_dir _x_c --log_dir logs_c --report_dir rpt_c && echo COMPILE_DONE
v++ -l -t hw --platform $PF -o vadd.xclbin vadd.xo --temp_dir _x --log_dir logs --report_dir rpt --save-temps --jobs 8 && echo LINK_DONE
echo "EXIT rc=$?"
} > build.out 2>&1
