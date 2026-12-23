// Drop-in replacement for the vendor example's endpoint in the vendor PCIe testbench
// (board.v): the device under test is the whole shell (level0_wrapper) with the
// behavioural dynamic region from gen_ulp_sim.py.
`timescale 1ps/1ps
module sim_irq_stub; reg [15:0] usr_irq_req = 0; endmodule

module xilinx_dma_pcie_ep #(parameter C_NUM_USR_IRQ = 16) (
  input  wire       sys_clk_p, sys_clk_n, sys_rst_n,
  output wire [3:0] pci_exp_txp, pci_exp_txn,
  input  wire [3:0] pci_exp_rxp, pci_exp_rxn
);
  // signals some vendor testbench tasks reach into; unused by the shell tests
  wire [511:0] m_axi_wdata = 0; wire [63:0] m_axi_wstrb = 0;
  wire m_axi_wready = 0, m_axi_wvalid = 0, user_clk = 0;
  reg  [15:0] usr_irq_req = 0; wire [15:0] usr_irq_ack = 0;
  sim_irq_stub xdma_0_i ();

  reg clk100 = 0; always #5000 clk100 = ~clk100;
  wire cattrip;
  level0_wrapper dut (
    .io_clk_qsfp_refclka_00_clk_n(1'b1), .io_clk_qsfp_refclka_00_clk_p(1'b0),
    .io_clk_qsfp_refclkb_00_clk_n(1'b1), .io_clk_qsfp_refclkb_00_clk_p(1'b0),
    .io_gt_qsfp_00_grx_n(4'hF), .io_gt_qsfp_00_grx_p(4'h0), .io_gt_qsfp_00_gtx_n(), .io_gt_qsfp_00_gtx_p(),
    .io_clk_freerun_00_clk_n(~clk100), .io_clk_freerun_00_clk_p(clk100),
    .io_clk_pcie_00_clk_n(sys_clk_n), .io_clk_pcie_00_clk_p(sys_clk_p),
    .io_data_satellite_ctrl_00(2'b00),
    .io_gt_pcie_00_rxn(pci_exp_rxn), .io_gt_pcie_00_rxp(pci_exp_rxp),
    .io_gt_pcie_00_txn(pci_exp_txn), .io_gt_pcie_00_txp(pci_exp_txp),
    .io_hbm_cattrip_00(cattrip), .io_perst_n_00(sys_rst_n)
  );
  always @(cattrip) $display("SHELL [%t] cattrip pin = %b", $realtime, cattrip);
endmodule
