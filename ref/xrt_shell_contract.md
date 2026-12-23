# XRT 2.26 shell contract (from static read of ref/xrt-2.26.0-driver/driver/xocl) — working reference

Paths relative to `driver/xocl/`. Tree on the server is patched (10ee:5060/5061 added as xilinx_u50lv).

## Must-haves
- Both PFs need a PCIe ext-cap VSEC (cap ID 0x000B, VSEC ID 0x0020 at cap+4[15:0]; cap+8 = {table offset[31:4], BAR[3:0]}; cap+12 = offset[63:32]). rev/len unchecked (doc: rev 0, len 0x10). Parser: xocl_subdev.c:1465-1637.
- Table in BAR: +0 format(1), +4 total length incl. 16-byte header, +8 entry_sz[7:0] (use 16; 0 => BUG_ON), +0xC rsvd; entries at +0x10: dw0 = offset[15:0]<<16 | bar[15:13] | rev[12:8] | type[7:0]; dw1 = offset[47:16]; dw2[7:0] = version/flash type; dw3 rsvd.
- Types: 0x50 UUID ROM (PF0 required, omit on PF1), 0x51 flash (dw2 0/1 = SPI), 0x52 platform info (0 recovery / 1 = 1RP / 2 = 2RP; use 2), 0x53 mailbox (PF1 required). Each VSEC flash/mailbox gets a 4 KB window.
- No VSEC => legacy fixed-offset U50 board (wrong). 10ee:5020/5021 + VSEC => XOCL_BOARD_U50_{MGMT,USER}_RAPTOR2 (devices.h:3438,3500,3568-3575). mgmt probe needs extended config space visible.
- UUID ROM: 4 x 32-bit words; uuid string = %08x of word@0xC, @0x8, @0x4, @0x0 (feature_rom.c:689-732). Firmware: /lib/firmware/xilinx/<uuid>/partition.xsabin; dtb logic_uuid must equal ROM; m_featureRomTimeStamp must be 0.
- xsabin: PARTITION_METADATA mandatory; FIRMWARE only if ep_cmc_firmware_mem_00 present.

## DTB endpoints (xocl_fdt.c)
- reg = two be64 (offset,size); pcie_bar_mapping be32 (absent = BAR0); pcie_physical_function be32 mandatory; compatible = "<...>-<maj>.<min>", then bare regmap name (e.g. axi_hwicap, axi_quad_spi).
- Mandatory: ep_mailbox_user_00 (PF1; defines user PF + user BAR), ep_mailbox_mgmt_00 (PF0), ep_fpga_configuration_00 (axi_hwicap, PF0; without it mgmt never ready), ep_xdma_00 (PF1, needs a reg), ep_ddr_mem_calib_00 (if xclbin has HBM/DDR/PLRAM; bit0@0 = done, polled 20 x 500 ms).
- Needed in practice: ep_pr_isolate_ulp_00 (axigate: write reg 0x0, readback 0x8; 0 = isolated, free = write 0x2, wait, 0x3; clock flow also writes 0 then 1; readback must reflect state), ep_card_flash_program_00 (axi_quad_spi).
- Optional: ep_icap_reset_00 (1 assert / 0 release, 200 ms), ep_pcie_link_mon_00, ep_firewall_*, ep_msix_00, ep_cmc_*, ep_ert_* (no ERT => host-polled KDS), ep_p2p (BAR >= 256 MB if present).
- Ignored by driver: ep_blp_rom_00, ep_uuid_rom_*, ep_bar_layout_*, ep_platform_info_*.
- CMC: none at all is supported. ep_cmc_regmap_00 without ep_cmc_reset_00 = "minimum mode". ep_cmc_firmware_mem_00 enables firmware load (reset gpio 0 hold / 1 run). ep_cmc_mutex_00 if present must work (grant ch1 bit0, ack ch2 bit0, regmap ready ch2 bit1).
- ULP endpoints (arrive with xclbin; none required): ep_aclk_kernel_00/01, ep_aclk_hbm_00 (clk wiz: status 0x4, cfg 0x200+4n), ep_ucs_control_status_00 (write 1 @0x8 to enable kernel clocks), ep_freq_cnt_*, ep_gapping_demand_00, ep_debug_bscan_user_00.

## Mailbox IP register map (mailbox.c:269-282)
0x00 WRDATA, 0x08 RDDATA, 0x10 STATUS (0 EMPTY, 1 FULL, 2 STA, 3 RTA), 0x14 ERROR, 0x18 SIT, 0x1C RIT, 0x20 IS, 0x24 IE, 0x28 IP, 0x2C CTRL (0x3 resets FIFOs). Packets are 16 dwords: FIFO depth >= 16. Polling is default (no IRQ needed).

## xclbin download (icap.c)
freeze CMC -> destroy URP subdevs -> freeze gate (0) -> pulse icap reset -> HWICAP: read WFV 0x114, write words (byte-swapped) to WF 0x100, CR 0x10C = 1, CR bit0 must clear quickly; at end SR 0x110 & 0x5 -> open gate (2 then 3) -> create ULP clock subdevs, gate pulse (0,1), program clocks, UCS = 1 -> poll calib up to 10 s -> IP_LAYOUT subdevs.
Required sections: BITSTREAM (.bit with header), MEM_TOPOLOGY, IP_LAYOUT; PARTITION_METADATA for UUID check + ULP endpoints. Interface UUID is string-matched against shell dtb (from xsabin), no hardware register.

## Flash (flash.c)
AXI Quad SPI standard map; quad mode, 8-bit, FIFO depth 256 (writes chunked to 128 B), read cmd 0x6B, 24-bit addr + ext addr reg (0xC5), Micron 0x20 or Macronix 0xC2, slave-select readback 0x1/0x3. Char device supports arbitrary offsets (seek/read/write, 4 KB RMW), no golden-image protection.
Reload: driver never reloads FPGA from flash on x86 (IPROG path is PPC64-only and writes the wrong register). ep_iprog_ctrl_00 hook exists only for flat shells. Hot reset = secondary bus reset 100 ms + 1 s wait, SERR/fatal masked on upstream bridge; static must re-link within ~1 s.

## Interrupts / BARs
- msix_interrupt_start_index is not consumed by the driver. PF0 MSI-X optional (ep_msix_mgmt_00, up to 8 vectors).
- PF1 vectors: [H2C chans][C2H chans][user IRQs]; user IRQs = min(16, table - chans); dtb interrupt numbers are XDMA user-IRQ indices. Size table = chans + 16.
- XDMA config BAR found by content scan (ID 0x1fc2xxxx @0x2000, 0x1fc3xxxx @0x3000) over every BAR >= 32 KB in order: reads of the user BAR at 0x2000/0x3000 must complete (never hang).
- User AXI-Lite BAR = the BAR named by ep_mailbox_user_00; kernel addresses in IP_LAYOUT are offsets into it. Reference: PF1 BAR0 user (mailbox @0x1F00000 => 32 MB), BAR2 XDMA, BAR4 P2P.

## Open risks
User-space tools (xrt-smi/xbmgmt) may want more than the driver; exact compatible strings come from xclbinutil's JSON->dtb (decompile a real xsabin to compare); no CMC = no driver thermal protection; HWICAP drain timing; secure-boot hosts reject unsigned xclbins.
