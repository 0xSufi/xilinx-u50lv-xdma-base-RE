# Status (2026-12-23)

## What exists

Built from this tree with Vivado/Vitis 2022.1 (build directory `build6/`, packages in `packages/`):

| File | What |
|---|---|
| `xilinx-u50lv-gen3x4-xdma-cr-base_1-20261223_all.deb` | flash image (`partition.mcs`, starts at flash address 0x01002000 like AMD's), `partition_metadata.json`, `partition.xsabin` under `/lib/firmware/xilinx/6e2069a3557b4b6cba15ca56364a57d6/` |
| `xilinx-u50lv-gen3x4-xdma-cr-202210-1-dev_1-20261223_all.deb` | Vitis platform `xilinx_u50lv_gen3x4_xdma_cr_202210_1` under `/opt/xilinx/platforms/` |

Logic UUID `6e2069a3557b4b6cba15ca56364a57d6`, interface UUID `1082d9c257094141812e6f9851e24757`.

## Result on the card (2026-12-23)

A U50LV (`xcu50-fsvh2104-2LV-e`) in a server with XRT 2.26, image from `build6/` written
into unused flash at 0x04000000 and started from there (`../trial/`, AMD's image untouched):

| Step | Result |
|---|---|
| Configuration from flash, PCIe link | up within 1 s of the restart, 8 GT/s x4, both functions with the right IDs |
| Shell registers read by hand, no driver | capability table, UUID ROM, gate, HWICAP, flash controller as designed; 16-word mailbox packets both ways without error |
| `xclmgmt` (management function) | finds the metadata by UUID, creates its sub-devices, "device fully initialized"; `xbmgmt examine` shows shell `xilinx_u50lv_gen3x4_xdma_cr_base_1`, Device Ready |
| `xocl` (user function) | loads, gets the device tree over the mailbox, XDMA opens with MSI-X (4 channels, 16 user vectors); `xrt-smi examine` Device Ready |
| Flash read through this shell's flash controller | trial range equals the written image, AMD's range equals the earlier backup |
| Kernel load (`xrt-smi program`, kernel built with the dev platform) | partial reconfiguration through HWICAP, gate freeze/release and clock set-up (300/500/400 MHz) succeed |
| Kernel run with data (`trial/vadd_test.py`) | `VADD_PASS`: 65,536 elements; then 25 runs of 4,194,304 elements (16 MB per buffer, in HBM), 0 failed runs |
| Second design: SHA-256 pipeline (`demo/sha256`, 29,076 LUTs, kernel clock 290 MHz after Vitis scaled it from 300) | `SHA256_PASS`: 3,145,728 digests, all equal to hashlib's |
| `xrt-smi validate` | pcie-link and sc-version pass; the others are skipped or report "No xclbin specified" because no validate package exists for this platform |

Three images went onto the card. The first (`build4`) took the host down: the mailbox
could not hold a 16-word packet and `xocl` hit a `BUG_ON`. The second (`build5`) fixed
that; the DMA driver then refused to start for lack of MSI-X. The third (`build6`) is
the one above.

## What has been checked, and how

| Check | Result |
|---|---|
| Base build (`tcl/build_dfx.tcl`): static region + empty dynamic region, part `xcu50-fsvh2104-2LV-e` | fully routed (216,642 nets, 0 with errors), timing met: WNS +0.001 ns, WHS +0.009 ns |
| Simulation of the whole static region against the vendor PCIe root-port model (`sim/sim_shell.tcl`, same RTL as the build) | ran to `SHELL DONE`; see below |
| Vitis link (`v++ -l`) of a test kernel against an earlier build of the platform (first routed static) | completed, `vadd.xclbin` written, timing met (WNS +0.062 ns) |
| Vitis compile + link (`v++ -c`, `v++ -l`) of the same test kernel against the packaged platform from `build6/` | completed, `vadd.xclbin` written, timing met (WNS +0.195 ns, WHS +0.010 ns, 0 failing endpoints), interface UUID in the xclbin equals the base package's |
| Reference: the same kernel linked against AMD's plain-U50 platform with this toolchain copy | completed (toolchain proven) |

Simulation results (read over PCIe by the root-port model):

* Function 0: ID `10ee:5060`, class `0x120000`, subsystem `10ee:000e`; function 1: ID `10ee:5061`.
* The vendor-specific capability (ID 0x000B, VSEC ID 0x0020) is reachable through the
  extended capability chain on both functions (0x100 → … → 0xE80) and points to the
  capability table in BAR 0.
* Capability tables, UUID ROM (reads back the logic UUID), platform information,
  HWICAP, flash controller and mailbox registers answer with the expected values;
  a full 16-word packet goes through the mailbox in each direction without error.
* Function 1 advertises MSI-X: 32 entries, table at BAR 2 + 0x8000, pending bits at 0x8FE0.
* Isolation gate: while frozen, reads of the dynamic region complete at once with
  all-ones; after writing 2 then 3 the gate reads back open and all five control
  ports into the dynamic region work (ID and scratch registers of the model);
  freezing again cuts them off.
* DMA loopback with the vendor testbench's transfer set-up: 128 bytes host → memory
  port of the dynamic region (0 of 128 bytes differ), then back to the host
  (`C2H Transfer Data MATCHES`); both engines end with status 6 and one completed
  descriptor.


## What has NOT been checked

* **Power-on from this image.** It has only been started by a warm restart from the
  trial range. It has not been written to the slot the card loads at power-on, so
  cold-boot behaviour (PCIe link timing after power-on, the factory image handing
  over to it) is untested.
* Flashing through XRT (`xbmgmt program --base`) with this package.
* More than one small kernel: large designs, both kernel clocks under load, long runs.
* Returning to AMD's image through this shell's HWICAP (`trial_boot.sh 0x0 GO`);
  a power cycle does it in any case.
* The static timing margin is thin (WNS +0.001 ns).

## Known limits of this version

* No card management controller: no sensor readout, no satellite-controller firmware
  update through XRT. The card's own satellite controller keeps running.
* No embedded scheduler; kernel interrupts are not routed to the host (XRT polls).
* Host-memory access from kernels (slave bridge) is terminated with an error response.
* No validate package (`verify.xclbin`, `bandwidth.xclbin`), so `xrt-smi validate`
  ends with "Validation failed" although nothing it could run failed.
* The power report carries two critical warnings inherited from the U50 board model:
  the HBM IP asks for VCCINT 0.85 V (rejected, the -2LV part runs at 0.72 V), and the
  estimated 3.3 V slot current (3.5 A) is above the 3.0 A budget of that model. The
  rail model was written for the plain U50; treat the estimate as unverified.

## Making it the card's default image

Not done; it needs the owner's decision. Two ways:

1. **Redirect page (prepared, tested as far as possible without doing it).** The
   factory header jumps to flash 0x01002000, a blank 4 KiB page in front of AMD's
   image (0x01003000). `trial/make_redirect.py` builds a page that is the factory
   header with the jump address changed to the trial image at 0x04000000;
   `trial/redirect_page.py ... WRITE` puts it into that one page, `ERASE` removes it.
   AMD's image stays in flash byte for byte. Checked on the card:
   * the same page written at 0x06000000 and the FPGA restarted from there: it
     followed the redirect and came up on the trial image, drivers and kernel test fine;
   * single-page write and erase through this shell's flash controller leave the
     neighbouring pages untouched;
   * `redirect_page.py ... check`: the page is blank and the flash around it equals
     the backup.
   Not checked: a real power-on (PCIe link timing after power-up with this image).
   If the image did not enumerate after power-on, the page could not be removed
   from the host; recovery would then need the factory image's fallback or JTAG.
2. **Standard:** overwrite AMD's image at 0x01002000 with this one
   (`xbmgmt program --base`). Same power-on risk, and AMD's image is gone from the
   card (it can be restored from the stock package or the flash backup).

The configuration settings in this image's header equal AMD's except the flash read
clock: 63.8 MHz here, one or two steps faster in AMD's (so loading takes ~1.0 s
instead of ~0.75 s).
