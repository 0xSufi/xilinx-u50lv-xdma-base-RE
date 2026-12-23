#!/bin/bash
# Copy Vivado/Vitis 2022.1 to the server (skips the 49 GB Versal interconnect data, not needed for xcu50).
cd /data2/code/vitis
rsync -a compat Xilinx.lic server:/data2/code/vitis/
rsync -a Xilinx/Vitis Xilinx/Vitis_HLS server:/data2/code/vitis/Xilinx/
rsync -a --exclude 'data/parts/xilinx/devint/vault/versal' Xilinx/Vivado/2022.1 server:/data2/code/vitis/Xilinx/Vivado/
echo "RSYNC_DONE rc=$?"
