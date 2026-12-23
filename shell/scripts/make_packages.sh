#!/bin/bash
# Build the two packages from a finished implementation:
#   xilinx-u50lv-gen3x4-xdma-cr-base  (flash image + metadata for XRT, goes on the host with the card)
#   xilinx-u50lv-gen3x4-xdma-cr-dev   (Vitis development platform, goes on the build machine)
# Usage: make_packages.sh <build dir with base_full.bit and hw_bb_locked.dcp> <ref dir> <out dir>
# Needs: Vivado (write_cfgmem), XRT's xclbinutil, dpkg-deb.
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd)
BUILD=$(realpath "$1"); REF=$(realpath "$2"); OUT=$(realpath -m "$3")
. "$ROOT/ids.env"
VERSION=1
RELEASE=$(date +%Y%m%d)
FAMILY=gen3x4-xdma-cr
PF=xilinx_u50lv_gen3x4_xdma_cr_202210_1
XCLBINUTIL=${XCLBINUTIL:-/opt/xilinx/xrt/bin/xclbinutil}
mkdir -p "$OUT"

# ---------- base ----------
B="$OUT/base_root"; rm -rf "$B"
FW="$B/lib/firmware/xilinx/$LOGIC_UUID"
HUMAN="$B/opt/xilinx/firmware/u50lv/$FAMILY/base"
mkdir -p "$FW/license" "$HUMAN" "$B/DEBIAN"
vivado -mode batch -nojournal -nolog -source "$ROOT/tcl/make_mcs.tcl" -tclargs "$BUILD/base_full.bit" "$FW/partition.mcs" | grep MCS_DONE
rm -f "$FW/partition.prm"
python3 "$ROOT/scripts/gen_partition_metadata.py" --ids "$ROOT/rtl/shell_ids.vh" --logic-uuid "$LOGIC_UUID" \
    --interface-uuid "$INTERFACE_UUID" --version "$VERSION" --release "$RELEASE" --family "$FAMILY" \
    --out "$FW/partition_metadata.json"
"$XCLBINUTIL" --force --add-section MCS-PRIMARY:RAW:"$FW/partition.mcs" \
    --add-section PARTITION_METADATA:JSON:"$FW/partition_metadata.json" \
    --key-value SYS:PlatformVBNV:xilinx:u50lv:${FAMILY//-/_}_base:$VERSION \
    --output "$FW/partition.xsabin" > "$OUT/xclbinutil_base.log" 2>&1
cp "$ROOT/pkg/LICENSE" "$FW/license/LICENSE"
ln -s "/lib/firmware/xilinx/$LOGIC_UUID/partition.xsabin" "$HUMAN/partition.xsabin"
ln -s "/lib/firmware/xilinx/$LOGIC_UUID/partition_metadata.json" "$HUMAN/partition_metadata.json"
cat > "$B/DEBIAN/control" <<CTL
Package: xilinx-u50lv-$FAMILY-base
Architecture: all
Version: $VERSION-$RELEASE
Priority: optional
Section: devel
Maintainer: clean-room U50LV shell (not an AMD/Xilinx release)
Depends: xrt (>= 2.6.0)
Description: Clean-room base shell for the Alveo U50LV (Gen3 x4, XDMA).
 Independent re-implementation, not an AMD release and not interchangeable
 with xilinx-u50lv-gen3x4-xdma-base.
 Logic UUID: $LOGIC_UUID
 Interface UUID(s):
   $INTERFACE_UUID
CTL
dpkg-deb --root-owner-group --build "$B" "$OUT/xilinx-u50lv-$FAMILY-base_$VERSION-${RELEASE}_all.deb" > /dev/null

# ---------- dev ----------
D="$OUT/dev_root"; rm -rf "$D"
mkdir -p "$D/opt/xilinx/platforms" "$D/DEBIAN" "$OUT/hooks"
rm -rf "$OUT/hooks"; cp -r "$ROOT/hooks" "$OUT/hooks"
python3 "$ROOT/scripts/make_platform.py" --ref "$REF/u50_hw_xsa" \
    --ref-platform "$REF/platforms/xilinx_u50_gen3x16_xdma_5_202210_1" \
    --dcp "$BUILD/hw_bb_locked.dcp" --bd-dir "$ROOT/ulp_bd" --board "$ROOT/board" --iprepo "$ROOT/iprepo" \
    --hooks "$OUT/hooks" --interface-uuid "$INTERFACE_UUID" --out "$D/opt/xilinx/platforms"
mkdir -p "$D/opt/xilinx/platforms/$PF/license"
cp "$ROOT/pkg/LICENSE" "$D/opt/xilinx/platforms/$PF/license/LICENSE"
cat > "$D/DEBIAN/control" <<CTL
Package: xilinx-u50lv-$FAMILY-202210-1-dev
Architecture: all
Version: $VERSION-$RELEASE
Priority: optional
Section: devel
Maintainer: clean-room U50LV shell (not an AMD/Xilinx release)
Description: Vitis 2022.1 development platform for the clean-room U50LV base shell.
 Platform name: $PF
 Use with base package xilinx-u50lv-$FAMILY-base, logic UUID $LOGIC_UUID.
CTL
dpkg-deb --root-owner-group --build "$D" "$OUT/xilinx-u50lv-$FAMILY-202210-1-dev_$VERSION-${RELEASE}_all.deb" > /dev/null
ls -la "$OUT"/*.deb
