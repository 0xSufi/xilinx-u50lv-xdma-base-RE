#!/bin/bash
# When the kernel link ends, start the next base build and the simulation.
while systemctl --user is-active -q u50pf; do sleep 15; done
/usr/bin/grep -E 'LINK_DONE|EXIT' /data4/ex-cc/alveoU50/work/pftest/b5/build.out | tail -2
systemd-run --user --collect --unit u50b6 -p MemoryMax=62G /data4/ex-cc/alveoU50/work/build6_chain.sh
systemd-run --user --collect --unit u50sim -p MemoryMax=20G /data4/ex-cc/alveoU50/work/run_shellsim.sh
echo "STARTED build6 and sim $(date +%T)"
