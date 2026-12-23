#!/bin/bash
# build_kernel.sh <platform repo dir> <kernel source> <kernel name> <out dir>
# Compiles one HLS kernel and links it against the clean-room U50LV platform.
REPO=$(realpath "$1"); SRC=$(realpath "$2"); K=$3; T=$4
rm -rf "$T" && mkdir -p "$T" && cd "$T" || exit 1
source /data2/code/vitis/Xilinx/Vivado/2022.1/settings64.sh
export XILINX_VITIS=/data2/code/vitis/Xilinx/Vitis/2022.1
export XILINX_HLS=/data2/code/vitis/Xilinx/Vitis_HLS/2022.1
export PATH=$XILINX_VITIS/bin:$XILINX_HLS/bin:$PATH
export PLATFORM_REPO_PATHS=$REPO
PF=xilinx_u50lv_gen3x4_xdma_cr_202210_1
{
date +"START %T"
v++ -c -t hw --platform $PF -k $K -o $K.xo "$SRC" --temp_dir _x_c --log_dir logs_c --report_dir rpt_c && date +"COMPILE_DONE %T" &&
v++ -l -t hw --platform $PF -o $K.xclbin $K.xo --temp_dir _x --log_dir logs --report_dir rpt --save-temps --jobs 8 && date +"LINK_DONE %T"
echo "EXIT rc=$?"
} > build.out 2>&1
