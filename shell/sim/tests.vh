else if(testname == "shell_test") begin
  // Exercises what XRT relies on: both functions' identity, the vendor-specific
  // capability and its table, the UUID ROM, the isolation gate and every register
  // block, then the paths into the dynamic region.
  TSK_SIMULATION_TIMEOUT(60000);
  cpld_to_finish = 0;
  // ---------------- management function (0) ----------------
  SH_FN(0);
  SH_CFG_RD(12'h000, "id");
  SH_CFG_RD(12'h008, "class");
  SH_CFG_RD(12'h02c, "subsys");
  // walk the extended capability list the way the kernel does; the vendor-specific
  // capability (ID 0x000B) must be reachable from 0x100
  pffn = 12'h100;
  for (pfk = 0; pfk < 12 && pffn != 0; pfk = pfk + 1) begin
    SH_CFG_RD(pffn[11:0], "ext cap");
    pffn = P_READ_DATA[31:20];
  end
  SH_CFG_RD(12'hE80, "vsec hdr");
  SH_CFG_RD(12'hE84, "vsec id");
  SH_CFG_RD(12'hE88, "vsec table ptr");
  SH_CFG_WR(12'h010, 32'hFFFFFFFF); SH_CFG_RD(12'h010, "bar0 size");
  SH_CFG_WR(12'h018, 32'hFFFFFFFF); SH_CFG_RD(12'h018, "bar2 size");
  SH_CFG_WR(12'h010, 32'h9000_0000); SH_CFG_WR(12'h014, 32'h0);
  TSK_TX_TYPE0_CONFIGURATION_WRITE(DEFAULT_TAG, 12'h004, 32'h00000007, 4'h1); DEFAULT_TAG = DEFAULT_TAG + 1;
  TSK_TX_CLK_EAT(200);
  for (pfk = 0; pfk < 9; pfk = pfk + 1) SH_RD(32'h91F2_0000 + pfk*4, "mgmt table");
  for (pfk = 0; pfk < 4; pfk = pfk + 1) SH_RD(32'h91F2_1000 + pfk*4, "uuid");
  SH_RD(32'h91F2_5000, "mgmt platform info");
  SH_RD(32'h91F2_2008, "gate readback (frozen)");
  SH_RD(32'h91F2_3000, "calib (frozen)");
  SH_RD(32'h9080_0000, "ulp mgmt0 while frozen");
  SH_WR(32'h91F2_2000, 32'h2); SH_WR(32'h91F2_2000, 32'h3);
  TSK_TX_CLK_EAT(3000);
  SH_RD(32'h91F2_2008, "gate readback (open)");
  SH_RD(32'h91F2_3000, "calib (open)");
  SH_RD(32'h91F2_6000, "status");
  SH_RD(32'h9080_0000, "ulp mgmt0 id");
  SH_WR(32'h9080_0004, 32'hCAFE0001); SH_RD(32'h9080_0004, "ulp mgmt0 scratch");
  SH_RD(32'h9100_0000, "ulp mgmt1 id");
  SH_RD(32'h9000_2000, "firewall mgmt status");
  SH_RD(32'h91E8_810C, "hwicap status");
  SH_RD(32'h91E8_8114, "hwicap wr fifo vacancy");
  SH_RD(32'h91F0_6064, "flash spi status");
  SH_RD(32'h91F1_0010, "mgmt mailbox status");
  // ---------------- user function (1) ----------------
  SH_FN(1);
  SH_CFG_RD(12'h000, "id");
  SH_CFG_RD(12'h008, "class");
  // regular capability list on the user function: MSI-X (ID 0x11) must be present with a
  // 32-entry table in BAR 2 at 0x8000, or XRT's DMA driver refuses to start
  SH_CFG_RD(12'h034, "cap ptr"); pffn = P_READ_DATA[7:0]; shmsix = 0;
  for (pfk = 0; pfk < 12 && pffn != 0; pfk = pfk + 1) begin
    SH_CFG_RD(pffn[11:0], "cap");
    shnext = P_READ_DATA[15:8];
    if (P_READ_DATA[7:0] == 8'h11) begin
      if (P_READ_DATA[26:16] == 11'h01F) shmsix = shmsix + 1;
      SH_CFG_RD(pffn[11:0] + 12'h4, "msix table"); if (P_READ_DATA == 32'h0000_8002) shmsix = shmsix + 1;
      SH_CFG_RD(pffn[11:0] + 12'h8, "msix pba");   if (P_READ_DATA == 32'h0000_8FE2) shmsix = shmsix + 1;
    end
    pffn = shnext;
  end
  $display("[%t] MSIX CAP TEST: %0d of 3 checks ok", $realtime, shmsix);
  // walk the extended capability list the way the kernel does; the vendor-specific
  // capability (ID 0x000B) must be reachable from 0x100
  pffn = 12'h100;
  for (pfk = 0; pfk < 12 && pffn != 0; pfk = pfk + 1) begin
    SH_CFG_RD(pffn[11:0], "ext cap");
    pffn = P_READ_DATA[31:20];
  end
  SH_CFG_RD(12'hE80, "vsec hdr");
  SH_CFG_RD(12'hE88, "vsec table ptr");
  SH_CFG_WR(12'h010, 32'hC000_0000); SH_CFG_WR(12'h014, 32'h0);
  TSK_TX_TYPE0_CONFIGURATION_WRITE(DEFAULT_TAG, 12'h004, 32'h00000007, 4'h1); DEFAULT_TAG = DEFAULT_TAG + 1;
  TSK_TX_CLK_EAT(200);
  for (pfk = 0; pfk < 7; pfk = pfk + 1) SH_RD(32'hC1F1_0000 + pfk*4, "user table");
  SH_RD(32'hC1F1_5000, "user platform info");
  SH_RD(32'hC1F0_0010, "user mailbox status");
  SH_RD(32'hC140_0000, "ulp user0 id");
  SH_WR(32'hC140_0004, 32'hBEEF0002); SH_RD(32'hC140_0004, "ulp user0 scratch");
  SH_RD(32'hC180_0000, "ulp user1 id");
  SH_RD(32'hC120_0000, "ulp debug id");
  // mailbox: management writes one word, user side should see it (status bit 0 = rx not empty)
  SH_FN(0);
  SH_WR(32'h91F1_0000, 32'h12345678);
  SH_FN(1);
  TSK_TX_CLK_EAT(500);
  SH_RD(32'hC1F0_0010, "user mailbox status after send");
  SH_RD(32'hC1F0_0008, "user mailbox rx data");
  // mailbox the way the XRT driver uses it: clear both FIFOs, thresholds (RIT 15, SIT 0),
  // then one full 16-word packet in each direction. The driver asserts (kernel BUG) if the
  // error register shows "full" after the 16th word, so the FIFO must really hold 16.
  shmb_bad = 0;
  SH_FN(0); SH_WR(32'h91F1_002C, 32'h3); SH_WR(32'h91F1_001C, 32'd15); SH_WR(32'h91F1_0018, 32'd0);
  SH_RD(32'h91F1_0014, "mgmt mbox err (clears)");
  SH_FN(1); SH_WR(32'hC1F0_002C, 32'h3); SH_WR(32'hC1F0_001C, 32'd15); SH_WR(32'hC1F0_0018, 32'd0);
  SH_RD(32'hC1F0_0014, "user mbox err (clears)");
  for (pfk = 0; pfk < 16; pfk = pfk + 1) SH_WR(32'hC1F0_0000, 32'hA5A5_0000 + pfk);
  SH_RD(32'hC1F0_0014, "user mbox err after 16");
  if (P_READ_DATA !== 32'h0) shmb_bad = shmb_bad + 1;
  SH_FN(0); TSK_TX_CLK_EAT(500);
  SH_RD(32'h91F1_0010, "mgmt mbox status, 16 in");
  if (P_READ_DATA[3] !== 1'b1 || P_READ_DATA[0] !== 1'b0) shmb_bad = shmb_bad + 1;
  for (pfk = 0; pfk < 16; pfk = pfk + 1) begin
    SH_RD(32'h91F1_0008, "mgmt mbox rx");
    if (P_READ_DATA !== 32'hA5A5_0000 + pfk) shmb_bad = shmb_bad + 1;
  end
  SH_RD(32'h91F1_0014, "mgmt mbox err after rx");
  if (P_READ_DATA !== 32'h0) shmb_bad = shmb_bad + 1;
  for (pfk = 0; pfk < 16; pfk = pfk + 1) SH_WR(32'h91F1_0000, 32'h5A5A_0000 + pfk);
  SH_RD(32'h91F1_0014, "mgmt mbox err after 16");
  if (P_READ_DATA !== 32'h0) shmb_bad = shmb_bad + 1;
  SH_FN(1); TSK_TX_CLK_EAT(500);
  SH_RD(32'hC1F0_0010, "user mbox status, 16 in");
  if (P_READ_DATA[3] !== 1'b1 || P_READ_DATA[0] !== 1'b0) shmb_bad = shmb_bad + 1;
  for (pfk = 0; pfk < 16; pfk = pfk + 1) begin
    SH_RD(32'hC1F0_0008, "user mbox rx");
    if (P_READ_DATA !== 32'h5A5A_0000 + pfk) shmb_bad = shmb_bad + 1;
  end
  SH_RD(32'hC1F0_0014, "user mbox err after rx");
  if (P_READ_DATA !== 32'h0) shmb_bad = shmb_bad + 1;
  $display("[%t] MBOX PACKET TEST: %0d problems", $realtime, shmb_bad);
  // ---------------- DMA loopback through the dynamic region's memory port ----------------
  // The vendor testbench's own transfer set-up: 128 bytes from host memory to AXI
  // address 0 (H2C), then the same 128 bytes back to host memory (C2H).
  begin
    TSK_INIT_DATA_H2C;
    TSK_XDMA_REG_READ(16'h0000);
    TSK_XDMA_REG_WRITE(16'h4080, 32'h00000100, 4'hF);   // H2C descriptor address
    TSK_XDMA_REG_WRITE(16'h0004, 32'h00fffe7f, 4'hF);   // run H2C
    loop_timeout = 0; desc_count = 0;
    while (desc_count == 0 && loop_timeout <= 20) begin
      TSK_XDMA_REG_READ(16'h0048);
      if (P_READ_DATA == 32'h1) desc_count = 1;
      else begin TSK_TX_CLK_EAT(200); loop_timeout = loop_timeout + 1; end
    end
    TSK_XDMA_REG_READ(16'h0040);
    $display("SHELL DMA h2c completed descriptors = %0d, status = %08x (expect 1, 00000006)", desc_count, P_READ_DATA);
    shdma_bad = 0;
    for (pfk = 0; pfk < 128; pfk = pfk + 1)
      if (board.EP.dut.level0_i.ulp.u_h2c.mem[pfk / 64][8 * (pfk % 64) +: 8] !== DATA_STORE[1024 + pfk]) shdma_bad = shdma_bad + 1;
    $display("SHELL DMA h2c bytes in dynamic-region memory differing from host data = %0d of 128", shdma_bad);
    $display("SHELL DMA memory word 0 [63:0] = %016x", board.EP.dut.level0_i.ulp.u_h2c.mem[0][63:0]);
    TSK_INIT_DATA_C2H;
    TSK_XDMA_REG_WRITE(16'h5080, 32'h00000300, 4'hF);   // C2H descriptor address
    fork
      TSK_XDMA_REG_WRITE(16'h1004, 32'h00fffe7f, 4'hF); // run C2H
      COMPARE_DATA_C2H({16'h0, DMA_BYTE_CNT});
    join
    loop_timeout = 0; desc_count = 0;
    while (desc_count == 0 && loop_timeout <= 20) begin
      TSK_XDMA_REG_READ(16'h1048);
      if (P_READ_DATA == 32'h1) desc_count = 1;
      else begin TSK_TX_CLK_EAT(200); loop_timeout = loop_timeout + 1; end
    end
    TSK_XDMA_REG_READ(16'h1040);
    $display("SHELL DMA c2h completed descriptors = %0d, status = %08x (expect 1, 00000006)", desc_count, P_READ_DATA);
  end
  // freeze again: dynamic region must drop off the bus
  SH_FN(0);
  SH_WR(32'h91F2_2000, 32'h0);
  TSK_TX_CLK_EAT(500);
  SH_RD(32'h9080_0000, "ulp mgmt0 after freeze");
  $display("SHELL DONE");
  $finish;
end
`include "sample_tests.vh"
