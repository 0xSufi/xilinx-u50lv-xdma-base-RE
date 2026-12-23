#!/bin/bash
# Rebuild the base (static synth, then DFX implementation) into build6, one job after the other.
R=/data4/ex-cc/alveoU50; B=$R/build6
mkdir -p $B
[ -d $B/ipcache ] || cp -r $R/build5/ipcache $B/ipcache 2>/dev/null
$R/work/run_local_tcl.sh $B static_synth $R/shell/tcl/build_static_synth.tcl $B 8
[ -s $B/static_synth.dcp ] || { echo "CHAIN_FAIL static" > $B/chain.out; exit 1; }
$R/work/run_local_tcl.sh $B dfx $R/shell/tcl/build_dfx.tcl $B 8
/usr/bin/grep -q IMPL_DONE $B/dfx.out && echo "CHAIN_OK $(date +%T)" > $B/chain.out || echo "CHAIN_FAIL dfx" > $B/chain.out
