# A replacement Vitis platform for the Alveo U50LV

AMD withdrew `xilinx-u50lv-gen3x4-xdma-2-202010-1-dev`, the development platform Vitis
needs to build accelerators for the Alveo U50LV. Without it the card can run existing
xclbins but no new ones can be built. No copy of the package was found (AMD's download
servers return 404 for it, the apt repository needs a login, the Wayback Machine never
archived it).

This repository is a replacement built from scratch: a base image for the card and a
matching Vitis platform. It has been run on a real U50LV: a kernel built with the
platform loads through XRT and returns correct data.

> **It is not AMD's platform.** It is not bit-compatible with
> `xilinx_u50lv_gen3x4_xdma_base_2`. Kernels built here only load on a card running
> this base image, and xclbins built for AMD's shell do not load on it. Rebuilding
> AMD's own platform is not possible without the routed checkpoint of their static
> region, which only shipped inside the withdrawn package.

## It runs: a custom design on the card

A SHA-256 accelerator written for this platform, built with it, and run on the U50LV:
3,145,728 messages hashed, every digest equal to the CPU's, one hash per clock cycle
at 290 MHz. Full write-up with more pictures: [`demo/sha256/`](demo/sha256/README.md).

![The kernel highlighted on the routed FPGA](demo/sha256/img/device_full.png)

*Vivado's view of the routed chip. Yellow: the SHA-256 kernel. Teal: the rest of the
dynamic region. Orange: the clean-room static shell.*

![Pipeline registers coloured by stage](demo/sha256/img/stage_map.png)

*The 143-stage hash pipeline at its real position on the chip, one dot per register.*

![Part of the kernel's schematic](demo/sha256/img/schematic_pipeline_dark.png)

*Part of the kernel's schematic as exported from Vivado (recoloured).*

## Contents

0. [It runs: a custom design on the card](#it-runs-a-custom-design-on-the-card)
1. [What you get](#what-you-get)
2. [Status](#status)
3. [Repository layout](#repository-layout)
4. [Requirements](#requirements)
5. [Using the card](#using-the-card)
6. [Building and running a kernel](#building-and-running-a-kernel)
7. [Rebuilding the platform](#rebuilding-the-platform)
8. [Testing an image on the card without replacing AMD's](#testing-an-image-on-the-card-without-replacing-amds)
9. [Flash layout of the card](#flash-layout-of-the-card)
10. [How the shell is put together](#how-the-shell-is-put-together)
11. [Limits](#limits)
12. [Troubleshooting](#troubleshooting)
13. [Lessons from bring-up](#lessons-from-bring-up)
14. [Support the project](#support-the-project)
15. [License](#license)

## What you get

| Package | Role | Installs to |
|---|---|---|
| `xilinx-u50lv-gen3x4-xdma-cr-base_1-<date>_all.deb` | base image of the card (`partition.mcs`) and the metadata XRT reads | `/lib/firmware/xilinx/<logic uuid>/`, `/opt/xilinx/firmware/u50lv/gen3x4-xdma-cr/base/` |
| `xilinx-u50lv-gen3x4-xdma-cr-202210-1-dev_1-<date>_all.deb` | Vitis 2022.1 platform `xilinx_u50lv_gen3x4_xdma_cr_202210_1` | `/opt/xilinx/platforms/` |

Names as XRT and Vitis show them:

| | |
|---|---|
| Platform (for `v++ --platform`) | `xilinx_u50lv_gen3x4_xdma_cr_202210_1` |
| Shell (in `xbmgmt examine`) | `xilinx_u50lv_gen3x4_xdma_cr_base_1` |
| Part | `xcu50-fsvh2104-2LV-e` |
| PCI IDs | `10ee:5060` (management), `10ee:5061` (user), subsystem `10ee:000e` |
| Current build | `build6`: logic UUID `6e2069a3557b4b6cba15ca56364a57d6`, interface UUID `1082d9c257094141812e6f9851e24757` |

The platform offers what AMD's U50 platforms offer to a kernel: a 300 MHz kernel
clock and a second 500 MHz one, AXI-Lite control, the card's HBM memory in 256 MB
banks, PLRAM, and DMA transfers between host buffers and card memory.

The packages are build outputs and are not in git; they are in `packages/` after a
build (see [Rebuilding the platform](#rebuilding-the-platform)).

## Status

Details and the exact checks are in [`shell/STATUS.md`](shell/STATUS.md). In short:

| | |
|---|---|
| Base image builds, fully routed, timing met | yes (worst setup slack +0.001 ns — thin) |
| Whole static region simulated against a PCIe root-port model | yes |
| Image configures the FPGA from flash, PCIe link comes up | yes (warm restart) |
| XRT 2.26 drivers `xclmgmt` and `xocl` come up, device "Ready" | yes |
| Kernel built with the platform loads (partial reconfiguration) | yes |
| Kernel returns correct data over DMA | yes (25 runs × 16 MB buffers, 0 failures) |
| A second, larger design (SHA-256 pipeline, 29k LUTs, 290 MHz) | yes (3.1 million digests, all correct) |
| Card boots this image at power-on | **not tried** — it is not the card's default image |
| Large designs, long runs, both clocks under load | not tried |

The image lives in an unused part of the card's flash. AMD's image is untouched and
is what the card loads at power-on; this image is started by hand afterwards.

## Repository layout

```
shell/            the platform
  rtl/            static-region logic written for this project
  tcl/            block design of the static region, build scripts
  xdc/            pins, the dynamic region's footprint, implementation constraints
  sim/            simulation of the whole static region
  scripts/        metadata generation, platform assembly, packaging
  ulp_bd/ iprepo/ hooks/   dynamic region, taken from AMD's U50 2022.1 platform
  ids.env         UUIDs and names of the current build
  README.md       how the shell is built and verified
  STATUS.md       what has been checked, with results
trial/            tools for running an image on the card from unused flash
demo/             example designs and the kernel build script
ref/              xrt_shell_contract.md: what XRT's drivers expect from a shell
scripts/          bitstream and checkpoint inspection helpers
work/             helper scripts used during development (paths are site-specific)
```

Ignored by git: build directories (`build*/`), packages, flash images and backups,
downloads, and AMD/XRT reference material.

## Requirements

* Vivado and Vitis **2022.1** (the dynamic region comes from the 2022.1 U50 platform).
* For rebuilding the platform: the unpacked AMD **U50** (not U50LV) 2022.1 development
  platform `xilinx_u50_gen3x16_xdma_5_202210_1` as reference input, and XRT's
  `xclbinutil`.
* On the host with the card: XRT (tested with 2.26), root access.
* Memory: a platform build or a kernel link needs tens of GB of RAM. Run one at a time.

## Using the card

The state after the bring-up described here: this image is stored in flash at
0x04000000, AMD's image is the power-on default.

**After a power cycle** the card runs AMD's image. Switch to this one:

```
sudo /data2/alveoU50/trial/start_cr_image.sh
```

It tells the FPGA to reconfigure from the trial image, rescans PCIe and loads XRT's
drivers. The card's PCIe link drops for about a second; nothing is written to flash.
The base package must be installed on the host (`dpkg -i xilinx-u50lv-gen3x4-xdma-cr-base_*.deb`),
or `xclmgmt` will not find the metadata for this image.

**Check it:**

```
sudo /opt/xilinx/xrt/bin/xbmgmt examine        # Shell: xilinx_u50lv_gen3x4_xdma_cr_base_1
/opt/xilinx/xrt/bin/xrt-smi examine -d 21:00.1 # Device Ready: Yes
```

**Going back to AMD's image:** power-cycle the host.

A reboot without power loss should keep the card on this image (an FPGA only
reloads at power-up); this has not been tested.

## Building and running a kernel

On the build machine, with the dev package installed or `PLATFORM_REPO_PATHS`
pointing at the platform directory:

```
v++ -c -t hw --platform xilinx_u50lv_gen3x4_xdma_cr_202210_1 -k vadd -o vadd.xo vadd.cpp
v++ -l -t hw --platform xilinx_u50lv_gen3x4_xdma_cr_202210_1 -o vadd.xclbin vadd.xo
```

`demo/build_kernel.sh <platform repo> <source> <kernel name> <out dir>` does both.
A small kernel links in about 25 minutes.

On the host:

```
sudo xrt-smi program -d 21:00.1 -u vadd.xclbin
sudo python3 trial/vadd_test.py 0000:21:00.1 vadd.xclbin 0x400000 25
```

The xclbin must have been linked against the same build of the base image that is
on the card: XRT compares the interface UUID. After rebuilding the base image,
relink the kernels.

Examples:

* `work/pftest/src/vadd.cpp` with `trial/vadd_test.py` — vector add, used for bring-up.
* [`demo/sha256/`](demo/sha256/README.md) — a pipelined SHA-256 accelerator with a host
  program that checks every digest against `hashlib`; run on the card, with pictures.

## Rebuilding the platform

```
cd shell
# 1. new UUIDs for a new static build (both files must agree)
$EDITOR ids.env rtl/shell_ids.vh && python3 scripts/check_ids.py

# 2. static region synthesis (~6 min), then the DFX build (~45 min)
vivado -mode batch -source tcl/build_static_synth.tcl -tclargs <out> 8
vivado -mode batch -source tcl/build_dfx.tcl          -tclargs <out> 8

# 3. packages
XCLBINUTIL=<vitis>/bin/xclbinutil scripts/make_packages.sh <out> <ref dir> <package dir>
```

`<ref dir>` holds the unpacked AMD U50 platform (`u50_hw_xsa/`,
`platforms/xilinx_u50_gen3x16_xdma_5_202210_1/`).

Check before using a build: `TIMING wns=… whs=…` in `<out>/dfx.out` both positive,
`<out>/impl_route_status.rpt` shows 0 nets with routing errors.

The flash image, the base package and the dev platform must come from the same
implementation run. See [`shell/README.md`](shell/README.md) for how the build is
structured and why.

Simulation (about 50 minutes, needs the XDMA example design's root-port model):

```
vivado -mode batch -source shell/sim/sim_shell.tcl -tclargs <out> <xdma example imports dir>
```

It must end with `MSIX CAP TEST: 3 of 3 checks ok`, `MBOX PACKET TEST: 0 problems`,
`*** C2H Transfer Data MATCHES ***` and `SHELL DONE`.

## Testing an image on the card without replacing AMD's

The tools in `trial/` put an image into unused flash and start the FPGA from it.
AMD's image stays the power-on default, so a power cycle always returns to a known
state.

| Tool | What it does |
|---|---|
| `mcs2bin.py <mcs> <bin>` | converts `partition.mcs` to a flat image |
| `flash_write.py <flash dev> <bin> <addr> check\|WRITE\|verify\|ERASE` | writes through the `xclmgmt` flash device; refuses addresses outside 0x04000000–0x07000000; WRITE needs a blank target and verifies by read-back |
| `trial_boot.sh <addr> dry\|GO` | unloads XRT's drivers, sends the reconfiguration command through HWICAP, rescans PCIe |
| `inspect.sh` | reads IDs, capability and shell registers with no driver bound |
| `bringup.sh mgmt\|user\|status` | loads `xclmgmt`, then `xocl`, and scans the kernel log |
| `start_cr_image.sh` | the three steps above in one go, for daily use |
| `vadd_test.py` | loads a kernel and checks its results |
| `regio.c`, `icapjump.c` | register access and the HWICAP command sequence (compile with `cc -O2`) |
| `make_redirect.py`, `redirect_page.py` | for making the trial image the power-on default — see below |

Procedure for a new image:

```
python3 trial/mcs2bin.py <package>/partition.mcs new.bin
F=/dev/xfpga/flash.m*                                    # needs xclmgmt loaded
sudo python3 trial/flash_write.py $F old.bin 0x04000000 ERASE   # remove the previous image
sudo python3 trial/flash_write.py $F new.bin 0x04000000 WRITE   # ~3 min, verified
sudo dpkg -i xilinx-u50lv-gen3x4-xdma-cr-base_*.deb
sudo sysctl kernel.panic_on_oops=0                       # see Lessons
sudo trial/trial_boot.sh 0x04000000 GO
sudo trial/inspect.sh                                    # look before any driver does
sudo trial/bringup.sh mgmt && sudo trial/bringup.sh user
sudo sysctl kernel.panic_on_oops=1
```

`xbmgmt program --base` is deliberately not used for this: it writes AMD's slot and
XRT's metadata at the end of the flash.

### Making it the power-on default

Not done on the card this was developed on. Two ways, both described with their
risks in [`shell/STATUS.md`](shell/STATUS.md):

* **Redirect page.** The card's factory header jumps to flash 0x01002000, a blank
  4 KiB page in front of AMD's image. `redirect_page.py … WRITE` puts a copy of the
  factory header there with the jump address changed to the trial image; `ERASE`
  removes it. AMD's image stays in flash. Tested by placing the same page elsewhere
  in flash and restarting the FPGA through it.
* **Standard.** Overwrite AMD's image with `xbmgmt program --base`.

Either way, power-on with this image is untested. If the image did not appear on
PCIe after power-on, recovery would need the card's factory fallback or JTAG.

## Flash layout of the card

Read from the card (128 MB quad-SPI flash):

| Range | Content |
|---|---|
| 0x00000000 – 0x0049e000 | factory ("golden") image; its header jumps to 0x01002000 |
| 0x00800000 – 0x00c9e000 | copy of the factory image |
| 0x01002000 – 0x01003000 | blank page |
| 0x01003000 – 0x02a62000 | AMD base image `xilinx_u50lv_gen3x4_xdma_base_2` |
| 0x04000000 – 0x05d32000 | this project's image (trial range is 0x04000000 – 0x07000000) |
| 0x06000000 – 0x06001000 | test copy of the redirect page |
| 0x07f92000 – end | XRT metadata |
| everything else | blank |

A full backup taken before anything was written is kept outside git
(`flashdump/flash_before.bin`).

## How the shell is put together

* **Static region** — written for this project: PCIe Gen3 x4 hard block with two
  functions, the Xilinx DMA core in split mode on the user function, and the blocks
  XRT's drivers look for: the vendor-specific PCIe capability and its table, UUID
  ROM, isolation gate, HWICAP (partial reconfiguration), flash controller, mailbox
  between the functions, AXI firewalls, clock control. What the drivers expect is
  written down in [`ref/xrt_shell_contract.md`](ref/xrt_shell_contract.md).
* **Dynamic region** — the block design, IP and linker hooks of AMD's plain-U50
  2022.1 platform, retargeted to the U50LV part (HBM clock 400 MHz instead of 450).
  The boundary between the regions is the U50 one (180 buses).
* **Build** — the base image is assembled the way the Vitis linker assembles a
  kernel build (a DFX project with the dynamic region as reconfigurable module), so
  the same constraints apply in both.

## Limits

* No card management controller: XRT shows no temperatures or power, and cannot
  update the satellite controller. The card's own controller keeps protecting it.
* No embedded scheduler and no kernel interrupts to the host; XRT polls.
* No host-memory access from kernels.
* No validate package, so `xrt-smi validate` ends with "Validation failed" although
  the tests it can run pass.
* Static timing margin of the current build is +0.001 ns.
* One build of the base image matches only kernels linked against that build.

## Troubleshooting

| Symptom | Cause |
|---|---|
| `xbmgmt examine` shows AMD's shell after `start_cr_image.sh` | the base package for the image's UUID is not installed; `xclmgmt` fell back to the metadata in flash |
| `xrt-smi program` refuses the xclbin | interface UUID mismatch: the kernel was linked against another build of the base image |
| `XDMA Device Open failed`, "Invalid number of interrupts" | the image has no MSI-X on the user function (builds before `build6`) |
| Host panics when `xocl` loads | mailbox too small (builds before `build5`), see below |
| `xbutil` not found | XRT 2.26 calls it `xrt-smi` |
| Drivers bind by themselves after a rescan | PCI rescan ignores `drivers_autoprobe`; unload the modules and blacklist them first (`trial_boot.sh` does) |

Normal noise from XRT 2.26 with this and with AMD's shell: warnings at
`fdt_sw.c:248` / `fdt_rw.c:382`, `failed to post msg, err=-108`,
`Failed to create VSEC devices`, `firmware node is not in ep_ert_firmware_mem_00`.

## Lessons from bring-up

Three images went onto the card.

1. **`build4` took the host down.** The mailbox IP with asynchronous clocks holds
   one word less than its depth. With depth 16, the last word of XRT's 16-word
   packet raised the "full" error and `xocl` hit a `BUG_ON`; with
   `kernel.panic_on_oops=1` that is a machine panic. Fixed with depth 64. Set
   `panic_on_oops=0` while trying a new image.
2. **`build5` had no data path.** XRT's XDMA driver needs MSI-X vectors on the user
   function. Fixed by enabling a 32-entry MSI-X table on function 1.
3. **`build6`** is the working one.

Neither problem showed in simulation, which read the registers but did not behave
like the driver. Both now have a test (`shell/sim/tests.vh`).

## Support the project

This project is free, the work written for it is MIT-licensed, and nothing in it is held back for supporters. If you have found the work useful and would like to help it continue, a donation is welcome. There is no obligation.

| Network | Address |
| --- | --- |
| Bitcoin | `bc1q6qyfdxsnlpn43sptg5llp9zx3a29rknsuz7t7e` |
| Ethereum and all EVM chains | `0xE24dC8945346E7B5abbb47E3A398364E421800e4` |
| Solana | `42jPGBgQWzWs4sArSAzVhsmL9zqZwWnTBRGEu3UWYXG2` |
| Ripple (XRP) | `rJd5Q3rd4MkX376MuU2M7RNzzdsvnRoRT5` |
| Tron | `TMaKZHEqDwAKFG2RKYqRKzJE1ykfd71sSR` |
| Monero | `45NbVYdW2AwXv8zw8G9chNXztpjtXkoJSVZ1TwwoAVbvXxxeeWqXAZR62o5AbX26k5Sg58c4BxQc4BiZzBU7mB9a5FN4GUX` |

## License

The material written for this project is under the [MIT license](LICENSE).

That does not include the parts taken or adapted from AMD's Alveo U50 development
platform (`shell/iprepo/`, `shell/ulp_bd/`, `shell/hooks/` and a few files listed in
[`NOTICE`](NOTICE)), nor the build outputs, which contain AMD IP cores. Those remain
under AMD's terms (`shell/pkg/LICENSE`).
