# Demo: a SHA-256 accelerator on the U50LV

A custom design written for this platform, built with the clean-room dev platform
(`xilinx_u50lv_gen3x4_xdma_cr_202210_1`) and run on the card.

![The kernel's logic as Vivado draws it](img/schematic_pipeline_dark.png)

*Part of the kernel's schematic, exported from Vivado (recoloured). Every small box is
an adder, XOR, multiplexer or register of the SHA-256 rounds.*

**Result on the card:** 3,145,728 random messages hashed, 3,145,728 digests equal to
`hashlib`'s. One hash leaves the pipeline every clock cycle at 290 MHz.

---

## What it does

`sha256_batch(in, out, n)` reads `n` 32-byte messages from the card's HBM memory,
computes SHA-256 of each, and writes the 32-byte digests back.

A 32-byte message fits in one SHA-256 block, so one hash is one pass through the 64
rounds. The source ([`sha256_batch.cpp`](sha256_batch.cpp), 86 lines of C++) unrolls
the rounds inside a pipelined loop. High-level synthesis turned that into a pipeline
143 clock cycles deep that accepts a new message every cycle: at any moment 143
different messages are in flight, each at a different point of the algorithm.

![Architecture](img/architecture.png)

## On the chip

The routed design in Vivado's device view. **Yellow** is this kernel. Teal is the
rest of the dynamic region (memory subsystem and plumbing the platform adds), orange
is the static shell on the right, the dashed purple boxes are the floorplan regions.

![Whole device, kernel highlighted](img/device_full.png)

Zoomed in on the kernel, with the routed wires (green) switched on:

![Kernel with routing](img/device_kernel.png)

Closer: individual logic slices in their columns, with the clock and data tracks
running between them.

![Slices](img/device_closeup_slices.png)

Closer still: two slices (left) and the switch boxes (right) where their signals are
connected to the routing tracks.

![Slices and switch boxes](img/device_closeup_switchbox.png)

### The pipeline, laid out in silicon

Each dot is one register of the pipeline at its real position on the chip, coloured
by the pipeline stage it belongs to. A message enters at the dark blue registers and
works its way round to the dark red ones, 143 clock cycles later. The placer has
folded the pipeline across the fabric so that each stage sits near the one it feeds.

![Registers coloured by pipeline stage](img/stage_map.png)

## The circuit

Top level of the kernel as Vivado elaborates it: the AXI-Lite control block, the two
AXI memory adapters (read messages, write digests) and the hash pipeline.

![Top-level schematic](img/schematic_top.png)

The hash pipeline itself, all of it, left to right (105,399 cells in the elaborated
netlist; open the image and zoom):

![Whole pipeline schematic](img/schematic_pipeline_strip.png)

A detail of it:

![Pipeline schematic detail](img/schematic_pipeline_detail.png)

## Numbers

| | |
|---|---|
| Kernel clock | 290 MHz (300 MHz was requested; the worst path missed by 0.105 ns and Vitis lowered the clock) |
| Pipeline | 143 stages, one new message per cycle |
| Logic | 29,076 LUTs, 54,568 registers, 11 block RAMs — 3.5 % of the dynamic region |
| Build time | 1.5 min high-level synthesis, 36 min link |
| xclbin | 28.9 MB |

![Speed](img/speed.png)

How to read the chart:

* *Pipeline rate* is what the logic can do: one hash per clock cycle.
* *Kernel run only* is the measured time from starting the kernel to its completion,
  including start-up and the memory interface.
* *End to end* adds getting the messages to the card and the digests back: 32 bytes
  in and 32 bytes out per hash, over a PCIe Gen3 x4 link.
* The CPU bars are OpenSSL (which uses the SHA instructions of the processor) on the
  host's EPYC 7532.

### Overlapping the copies with the computation

Run one batch at a time, the card waits on copies for most of the wall time.
`sha256_stream.cpp` removes that wait: filling, copy in, kernel, copy out and checking
are separate threads working on a ring of buffer pairs, so the link, the kernel and
the host are busy at the same time. Measured on the card, 33,554,432 messages per run,
every digest checked against OpenSSL, 0 wrong in every run:

| Run | Hashes per second | Each way over PCIe |
|---|---|---|
| one batch at a time | 30.9 M | 1.0 GB/s |
| 3 buffer pairs of 1 M messages | 74.3 M | 2.4 GB/s |
| 7 pairs of 512 k, 2 threads per stage | 97.0 M | 3.1 GB/s |
| 24 pairs of 256 k, 2 threads per stage | **101.1 M** | **3.2 GB/s** |

These figures are from a relink that puts the input on memory banks HBM[0:3] and the
output on HBM[4:7] (`../link_kernel.sh` with two `--connectivity.sp` options; kernel
clock 275.6 MHz). With both buffers on one bank, as in the first build, the best run
was 81.0 M hashes/s.

### What this says

* Overlapping gives 3.3 times the throughput of the simple loop. What remains is the
  link: at 3.2 GB/s each way a Gen3 x4 connection is full, and the kernel is idle
  more than half of the time.
* For this workload the processor wins. With 32 threads the host hashes 275 M
  messages a second (8.6 M per thread) without moving any data. An FPGA on a narrow
  link cannot beat that when every input and output has to cross the link.
* The card pays off when the data stays on it: inputs generated on the card and only
  rare results sent back. The [collision search](../collider/) is that kind of design.

## The run

```
$ sudo python3 run_sha256.py 0000:21:00.1 sha256_batch.xclbin 1048576
messages          : 1048576
kernel state      : ert_cmd_state.ERT_CMD_STATE_COMPLETED
first message     : 1c39875f9a204d3ed7da9bfe059538a0cca28b38a7357c0dff5283991340e1a5
  digest from card: 0e3f5ef79a0efca632c232f42792b7ed85188e56ac335465c4278b8dd92d309c
  digest hashlib  : 0e3f5ef79a0efca632c232f42792b7ed85188e56ac335465c4278b8dd92d309c
wrong digests     : 0 of 1048576
card  : kernel 0.008 s (137.2 M hashes/s), copy in 0.010 s, copy out 0.013 s
host  : hashlib, one core, 0.869 s (1.2 M hashes/s)
SHA256_PASS
```

And with 3,145,728 messages: `wrong digests : 0 of 3145728`, kernel 0.018 s
(174.8 M hashes/s), copy in 0.031 s, copy out 0.041 s.

## Build and run it yourself

```
# 1. check the source natively (no FPGA tools needed beyond the HLS headers)
g++ -O1 -std=c++14 -I$XILINX_HLS/include sha256_batch.cpp tb.cpp -o tb
head -c 3200 /dev/urandom | ./tb | xxd | head        # digests of 100 random messages

# 2. build for the card (about 40 minutes)
../build_kernel.sh <platform repo> sha256_batch.cpp sha256_batch <out dir>

# 3. on the host with the card, running the clean-room base image
sudo python3 run_sha256.py 0000:21:00.1 <out dir>/sha256_batch.xclbin 0x300000
```

It has been run with up to 3,145,728 messages (96 MB per buffer); one memory bank
holds 256 MB.

The overlapped host program:

```
g++ -O2 -std=c++17 sha256_stream.cpp -o sha256_stream \
    -I/opt/xilinx/xrt/include -L/opt/xilinx/xrt/lib -lxrt_coreutil -lcrypto -pthread
sudo env LD_LIBRARY_PATH=/opt/xilinx/xrt/lib ./sha256_stream 0000:21:00.1 sha256_batch.xclbin \
    --total 0x2000000 --batch 0x40000 --slots 24 --writers 2 --readers 2 --fillers 2
```

## Files

| | |
|---|---|
| `sha256_batch.cpp` | the kernel |
| `tb.cpp` | native testbench: messages on stdin, digests on stdout |
| `run_sha256.py` | host program: loads the xclbin, runs it, checks every digest |
| `sha256_stream.cpp` | host program with overlapped stages (C++, XRT native API) |
| `img/` | the pictures above |

## How the pictures were made

* Device views: the routed checkpoint from the link
  (`_x/link/vivado/vpl/prj/prj.runs/impl_1/level0_wrapper_routed.dcp`) opened in the
  Vivado GUI on a virtual display, the kernel's cells marked with
  `highlight_objects -color yellow`, the window captured with `xwd`.
* Schematics: the Verilog that high-level synthesis generated, elaborated with
  `synth_design -rtl`, drawn with `show_schematic` and exported with
  `write_schematic -format pdf`. The dark image at the top is a crop of that export
  with the colours changed.
* Stage map: cell names and locations exported from the routed checkpoint; the stage
  is the `iterN` index in the names HLS gives its pipeline registers. Registers
  without such an index and the combinational logic are drawn dark.
