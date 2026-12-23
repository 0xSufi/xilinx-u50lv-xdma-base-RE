#!/bin/bash
# waits for the running SHA-256 relink, then links the collider with 8 compute units
while systemctl --user is-active -q u50sha2; do sleep 20; done
sleep 30
exec /data4/ex-cc/alveoU50/demo/link_kernel.sh /data4/ex-cc/alveoU50/packages/dev_root/opt/xilinx/platforms /data4/ex-cc/alveoU50/work/demo_collider/collider.xo /data4/ex-cc/alveoU50/work/demo_collider_x8 --connectivity.nk collider:8
