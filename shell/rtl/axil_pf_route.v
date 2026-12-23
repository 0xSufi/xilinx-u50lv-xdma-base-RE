// Sorts the DMA core's single AXI4-Lite master into two address windows.
//
// With two PCIe functions the core forwards the register BARs of both on one
// AXI4-Lite port, carrying the untranslated PCIe address plus a sideband word that
// names the function. This block keeps the offset inside the 32 MB BAR and puts the
// management function's accesses 32 MB above the user function's:
//     user function        -> 0x0000_0000 + offset
//     management function  -> 0x0200_0000 + offset
// Error responses from below (unmapped address, isolated dynamic region, firewall
// block) are turned into a normal completion that reads all ones, the way an absent
// device reads on PCI: the DMA core would otherwise answer the host with an error
// completion, which hosts log as a PCIe error and some treat as fatal.
// Purely combinational; no state.
`timescale 1ps/1ps
module axil_pf_route #(
  parameter integer FN_LSB  = 0,          // position of the function number in AxUSER
  parameter integer FN_BITS = 8,
  parameter [7:0]   MGMT_FN = 8'd0        // function number of the management function
) (
  (* X_INTERFACE_INFO = "xilinx.com:signal:clock:1.0 aclk CLK" *)
  (* X_INTERFACE_PARAMETER = "ASSOCIATED_BUSIF s_axi:m_axi, ASSOCIATED_RESET aresetn" *)
  input  wire        aclk,
  input  wire        aresetn,

  input  wire [31:0] s_axi_awaddr,
  input  wire [10:0] s_axi_awuser,
  input  wire [2:0]  s_axi_awprot,
  input  wire        s_axi_awvalid,
  output wire        s_axi_awready,
  input  wire [31:0] s_axi_wdata,
  input  wire [3:0]  s_axi_wstrb,
  input  wire        s_axi_wvalid,
  output wire        s_axi_wready,
  output wire [1:0]  s_axi_bresp,
  output wire        s_axi_bvalid,
  input  wire        s_axi_bready,
  input  wire [31:0] s_axi_araddr,
  input  wire [10:0] s_axi_aruser,
  input  wire [2:0]  s_axi_arprot,
  input  wire        s_axi_arvalid,
  output wire        s_axi_arready,
  output wire [31:0] s_axi_rdata,
  output wire [1:0]  s_axi_rresp,
  output wire        s_axi_rvalid,
  input  wire        s_axi_rready,

  output wire [31:0] m_axi_awaddr,
  output wire [2:0]  m_axi_awprot,
  output wire        m_axi_awvalid,
  input  wire        m_axi_awready,
  output wire [31:0] m_axi_wdata,
  output wire [3:0]  m_axi_wstrb,
  output wire        m_axi_wvalid,
  input  wire        m_axi_wready,
  input  wire [1:0]  m_axi_bresp,
  input  wire        m_axi_bvalid,
  output wire        m_axi_bready,
  output wire [31:0] m_axi_araddr,
  output wire [2:0]  m_axi_arprot,
  output wire        m_axi_arvalid,
  input  wire        m_axi_arready,
  input  wire [31:0] m_axi_rdata,
  input  wire [1:0]  m_axi_rresp,
  input  wire        m_axi_rvalid,
  output wire        m_axi_rready
);
  wire aw_mgmt = (s_axi_awuser[FN_LSB +: FN_BITS] == MGMT_FN[FN_BITS-1:0]);
  wire ar_mgmt = (s_axi_aruser[FN_LSB +: FN_BITS] == MGMT_FN[FN_BITS-1:0]);
  assign m_axi_awaddr  = {6'b0, aw_mgmt, s_axi_awaddr[24:0]};
  assign m_axi_araddr  = {6'b0, ar_mgmt, s_axi_araddr[24:0]};
  assign m_axi_awprot  = s_axi_awprot;   assign m_axi_awvalid = s_axi_awvalid; assign s_axi_awready = m_axi_awready;
  assign m_axi_wdata   = s_axi_wdata;    assign m_axi_wstrb   = s_axi_wstrb;
  assign m_axi_wvalid  = s_axi_wvalid;   assign s_axi_wready  = m_axi_wready;
  assign s_axi_bresp   = 2'b00;          assign s_axi_bvalid  = m_axi_bvalid;  assign m_axi_bready  = s_axi_bready;
  assign m_axi_arprot  = s_axi_arprot;   assign m_axi_arvalid = s_axi_arvalid; assign s_axi_arready = m_axi_arready;
  assign s_axi_rdata   = m_axi_rresp[1] ? 32'hFFFF_FFFF : m_axi_rdata;
  assign s_axi_rresp   = 2'b00;
  assign s_axi_rvalid  = m_axi_rvalid;   assign m_axi_rready  = s_axi_rready;
  // synthesis translate_off
  always @(posedge aclk) begin
    if (s_axi_awvalid && s_axi_awready) $display("PFROUTE [%t] AW %x user %b -> %x", $realtime, s_axi_awaddr, s_axi_awuser, m_axi_awaddr);
    if (s_axi_arvalid && s_axi_arready) $display("PFROUTE [%t] AR %x user %b -> %x", $realtime, s_axi_araddr, s_axi_aruser, m_axi_araddr);
  end
  // synthesis translate_on
endmodule
