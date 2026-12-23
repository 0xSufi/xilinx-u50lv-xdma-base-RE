// Helper tasks for the shell tests; included at module scope of the vendor usrapp_tx.
integer pfk, pffn, shdma_bad, shmb_bad, shmsix, shnext;
task SH_FN; input [1:0] fn; begin EP_BUS_DEV_FNS = {EP_BUS_DEV_FNS_INIT[15:2], fn}; end endtask
task SH_CFG_RD; input [11:0] a; input [8*20-1:0] label;
  begin
    P_READ_DATA = 32'hdeadc0de;
    TSK_TX_TYPE0_CONFIGURATION_READ(DEFAULT_TAG, a, 4'hF); TSK_WAIT_FOR_READ_DATA;
    $display("SHELL CFG fn%0d %0s @%03x = %08x", EP_BUS_DEV_FNS[1:0], label, a, P_READ_DATA);
    DEFAULT_TAG = DEFAULT_TAG + 1;
  end
endtask
task SH_CFG_WR; input [11:0] a; input [31:0] d;
  begin
    TSK_TX_TYPE0_CONFIGURATION_WRITE(DEFAULT_TAG, a, d, 4'hF); DEFAULT_TAG = DEFAULT_TAG + 1;
    TSK_TX_CLK_EAT(100);
  end
endtask
task SH_RD; input [31:0] a; input [8*24-1:0] label;
  begin
    cpld_to = 0; P_READ_DATA = 32'hdeadc0de;
    fork
      TSK_TX_MEMORY_READ_32(DEFAULT_TAG, 3'h0, 11'd1, a, 4'h0, 4'hF);
      TSK_WAIT_FOR_READ_DATA;
    join
    $display("SHELL RD %0s @%08x = %08x%0s", label, a, P_READ_DATA, cpld_to ? " (TIMEOUT)" : "");
    DEFAULT_TAG = DEFAULT_TAG + 1;
  end
endtask
task SH_WR; input [31:0] a; input [31:0] d;
  begin
    DATA_STORE[0] = d[7:0]; DATA_STORE[1] = d[15:8]; DATA_STORE[2] = d[23:16]; DATA_STORE[3] = d[31:24];
    TSK_TX_MEMORY_WRITE_32(DEFAULT_TAG, 3'h0, 11'd1, a, 4'h0, 4'hF, 1'b0); DEFAULT_TAG = DEFAULT_TAG + 1;
    TSK_TX_CLK_EAT(200);
    $display("SHELL WR @%08x = %08x", a, d);
  end
endtask
