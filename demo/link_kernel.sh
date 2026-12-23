#!/bin/bash
# link_kernel.sh <platform repo dir> <kernel .xo> <out dir> [v++ link options...]
# Links an already compiled kernel against the clean-room U50LV platform,
# e.g. with --connectivity.sp options that choose the memory banks.
REPO=$(realpath "$1"); XO=$(realpath "$2"); T=$3; shift 3
K=$(basename "$XO" .xo)
rm -rf "$T" && mkdir -p "$T" && cd "$T" || exit 1
source /data2/code/vitis/Xilinx/Vivado/2022.1/settings64.sh
export XILINX_VITIS=/data2/code/vitis/Xilinx/Vitis/2022.1
export XILINX_HLS=/data2/code/vitis/Xilinx/Vitis_HLS/2022.1
export PATH=$XILINX_VITIS/bin:$XILINX_HLS/bin:$PATH
export PLATFORM_REPO_PATHS=$REPO
PF=xilinx_u50lv_gen3x4_xdma_cr_202210_1
{
date +"START %T"; echo "OPTIONS $*"
v++ -l -t hw --platform $PF -o $K.xclbin "$XO" "$@" --temp_dir _x --log_dir logs --report_dir rpt --save-temps --jobs 8 && date +"LINK_DONE %T"
echo "EXIT rc=$?"
} > build.out 2>&1
