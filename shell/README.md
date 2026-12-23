# Clean-room Vitis platform for the Alveo U50LV

AMD withdrew `xilinx-u50lv-gen3x4-xdma-2-202010-1-dev`, the package Vitis needs to build
accelerators for the U50LV. This tree rebuilds that capability from scratch:

| Package | Role | Goes on |
|---|---|---|
| `xilinx-u50lv-gen3x4-xdma-cr-base` | flash image of the static region + metadata XRT reads | the host with the card |
| `xilinx-u50lv-gen3x4-xdma-cr-202210-1-dev` | Vitis 2022.1 platform `xilinx_u50lv_gen3x4_xdma_cr_202210_1` | the build machine |

It is **not** bit-compatible with AMD's `xilinx_u50lv_gen3x4_xdma_base_2`. An xclbin built
with this platform only loads on a card running this base image (XRT checks the
interface UUID), and xclbins built for AMD's shell do not load on it.

## How it is put together

* **Static region** (`rtl/`, `tcl/blp_bd.tcl`): PCIe Gen3 x4 hard block, two functions
  (0 = management `10ee:5060`, 1 = user `10ee:5061`), Xilinx DMA core in split mode,
  and the blocks XRT's drivers require: the vendor-specific capability and its table,
  UUID ROM, isolation gate, HWICAP (partial reconfiguration), flash programmer,
  mailbox between the two functions, AXI firewalls. All written for this project.
* **Dynamic region** (`ulp_bd/`, `iprepo/`, `hooks/`): the block design, IP repository
  and link hooks of AMD's plain-U50 2022.1 platform, retargeted to the U50LV part
  (`xcu50-fsvh2104-2LV-e`, HBM clock 400 MHz instead of 450). The boundary between
  the two regions (`ulp_pins_u50_202210.txt`, 180 buses) is therefore the U50 one, and
  the footprint of the dynamic region is the U50 one (`xdc/dynamic_region.xdc`).
* Register offsets are defined once in `rtl/shell_ids.vh`; the UUIDs in `ids.env`.

Not implemented in this version: card management controller (no sensor readout in
`xbmgmt examine`; the satellite controller keeps protecting the card on its own),
embedded scheduler (XRT falls back to host polling), kernel interrupts to the host,
host-memory (slave bridge) access — the port is terminated with an error response.

Two things XRT's drivers need that are easy to get wrong (both found on hardware):
the mailbox must hold a full 16-word packet (the IP with asynchronous clocks holds
depth-1 words, so depth 16 is too small — the driver then hits a `BUG_ON`), and the
user function must offer MSI-X, or the DMA driver does not start.

## Build (Vivado/Vitis 2022.1)

```
vivado -mode batch -source tcl/build_static_synth.tcl -tclargs <out> [jobs]
vivado -mode batch -source tcl/build_dfx.tcl          -tclargs <out> [jobs]
scripts/make_packages.sh <out> <ref dir> <package out>     # needs XRT's xclbinutil
```

`build_dfx.tcl` assembles the design the way the Vitis linker does (a DFX project:
the static checkpoint plus the dynamic region's block design as reconfigurable
module), so that the block design's IP constraints are evaluated against the real
clocks. It writes `base_full.bit` (flash image), `base_ulp_partial.bit` and
`hw_bb_locked.dcp` (the routed, locked static region with an empty dynamic region,
which is what Vitis links kernels against). `<ref dir>` holds the unpacked AMD U50
platform (`u50_hw_xsa/`, `platforms/xilinx_u50_gen3x16_xdma_5_202210_1/`).

A new static build needs a new `LOGIC_UUID` and `INTERFACE_UUID` in `ids.env` and
`rtl/shell_ids.vh` (`scripts/check_ids.py` checks they agree); the flash image, the
base package and the dev platform must always come from the same implementation run,
and kernels linked against one build do not load on another.

## Verification

* `sim/sim_shell.tcl`: the whole static region against the vendor PCIe root-port
  model, with a behavioural dynamic region (`scripts/gen_ulp_sim.py`). The test
  (`sim/tests.vh`) checks both functions' identity, capability list, tables, UUID
  ROM, gate behaviour, every register block, the paths into the dynamic region and
  a DMA transfer to and from the dynamic region's memory port.
* A Vitis link of a test kernel against the assembled platform (`v++ -l`).
* On the card: `../trial/` (see below).

## Trying an image on the card without replacing AMD's

`../trial/` holds the tools used to test on hardware while AMD's base image stays the
one the card loads at power-on:

1. `mcs2bin.py` turns `partition.mcs` into a flat image.
2. `flash_write.py <flash device> <image> 0x04000000 check|WRITE|verify|ERASE` writes it
   into unused flash through the xclmgmt driver's flash device (`/dev/xfpga/flash.m*`).
   It refuses any address outside 0x04000000–0x07000000 and verifies by read-back.
   (`xbmgmt program --base` is not used: it writes AMD's slot and XRT's metadata at
   the end of the flash.)
3. `trial_boot.sh 0x04000000 GO` unloads and blacklists XRT's drivers, tells the FPGA
   through HWICAP to reconfigure from that address, and rescans PCIe. The link drops
   for about a second. A power cycle returns the card to AMD's image.
4. `inspect.sh` reads the shell's identity and registers with no driver bound;
   `bringup.sh mgmt` then `bringup.sh user` load the drivers one at a time (install the
   base package first, so xclmgmt finds the metadata for this UUID).
5. `vadd_test.py <user function> <xclbin> [elements] [runs]` loads a kernel and checks
   its results.

`make_redirect.py` and `redirect_page.py` are for making the trial image the power-on
default without overwriting AMD's image (see `STATUS.md`); `redirect_page.py` writes
outside the trial range and must only be used deliberately.

Before step 3 set `kernel.panic_on_oops=0` if the host has it at 1: a driver assertion
then kills one process instead of the machine. Restore it afterwards.

See `STATUS.md` for what has been run and with what result.
