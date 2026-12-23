// Full AXI4 gate for the port where the static region is the master (H2C data into the ULP).
// s_axi faces the static region, m_axi faces the ULP. decouple = 1 forces every handshake
// signal low in both directions. The ULP side carries no AxSIZE: the dynamic region assumes
// full-width beats, so the upstream width converter must always repack (see axi4_force_modifiable).
`timescale 1ps/1ps
module axi4_gate_to_ulp #(
  parameter integer ID_WIDTH = 4,
  parameter integer ADDR_WIDTH = 39,
  parameter integer DATA_WIDTH = 512
) (
  (* X_INTERFACE_INFO = "xilinx.com:signal:clock:1.0 aclk CLK" *)
  (* X_INTERFACE_PARAMETER = "ASSOCIATED_BUSIF s_axi:m_axi" *)
  input  wire aclk,
  input  wire decouple,
  input  wire [ID_WIDTH-1:0] s_axi_awid,
  input  wire [ADDR_WIDTH-1:0] s_axi_awaddr,
  input  wire [7:0] s_axi_awlen,
  input  wire [2:0] s_axi_awsize,
  input  wire [1:0] s_axi_awburst,
  input  wire s_axi_awlock,
  input  wire [3:0] s_axi_awcache,
  input  wire [2:0] s_axi_awprot,
  input  wire s_axi_awvalid,
  output wire s_axi_awready,
  input  wire [DATA_WIDTH-1:0] s_axi_wdata,
  input  wire [DATA_WIDTH/8-1:0] s_axi_wstrb,
  input  wire s_axi_wlast,
  input  wire s_axi_wvalid,
  output wire s_axi_wready,
  output wire [ID_WIDTH-1:0] s_axi_bid,
  output wire [1:0] s_axi_bresp,
  output wire s_axi_bvalid,
  input  wire s_axi_bready,
  input  wire [ID_WIDTH-1:0] s_axi_arid,
  input  wire [ADDR_WIDTH-1:0] s_axi_araddr,
  input  wire [7:0] s_axi_arlen,
  input  wire [2:0] s_axi_arsize,
  input  wire [1:0] s_axi_arburst,
  input  wire s_axi_arlock,
  input  wire [3:0] s_axi_arcache,
  input  wire [2:0] s_axi_arprot,
  input  wire s_axi_arvalid,
  output wire s_axi_arready,
  output wire [ID_WIDTH-1:0] s_axi_rid,
  output wire [DATA_WIDTH-1:0] s_axi_rdata,
  output wire [1:0] s_axi_rresp,
  output wire s_axi_rlast,
  output wire s_axi_rvalid,
  input  wire s_axi_rready,
  output wire [ID_WIDTH-1:0] m_axi_awid,
  output wire [ADDR_WIDTH-1:0] m_axi_awaddr,
  output wire [7:0] m_axi_awlen,
  output wire [1:0] m_axi_awburst,
  output wire m_axi_awlock,
  output wire [3:0] m_axi_awcache,
  output wire [2:0] m_axi_awprot,
  output wire m_axi_awvalid,
  input  wire m_axi_awready,
  output wire [DATA_WIDTH-1:0] m_axi_wdata,
  output wire [DATA_WIDTH/8-1:0] m_axi_wstrb,
  output wire m_axi_wlast,
  output wire m_axi_wvalid,
  input  wire m_axi_wready,
  input  wire [ID_WIDTH-1:0] m_axi_bid,
  input  wire [1:0] m_axi_bresp,
  input  wire m_axi_bvalid,
  output wire m_axi_bready,
  output wire [ID_WIDTH-1:0] m_axi_arid,
  output wire [ADDR_WIDTH-1:0] m_axi_araddr,
  output wire [7:0] m_axi_arlen,
  output wire [1:0] m_axi_arburst,
  output wire m_axi_arlock,
  output wire [3:0] m_axi_arcache,
  output wire [2:0] m_axi_arprot,
  output wire m_axi_arvalid,
  input  wire m_axi_arready,
  input  wire [ID_WIDTH-1:0] m_axi_rid,
  input  wire [DATA_WIDTH-1:0] m_axi_rdata,
  input  wire [1:0] m_axi_rresp,
  input  wire m_axi_rlast,
  input  wire m_axi_rvalid,
  output wire m_axi_rready
);
  // Local copy of the decouple level (slow, quasi-static): keeps the control's fan-out
  // and routing distance off the boundary handshake paths. Powers up decoupled.
  (* dont_touch = "true" *) reg dec_q = 1'b1;
  always @(posedge aclk) dec_q <= decouple;
  wire en = ~dec_q;
  assign m_axi_awid = s_axi_awid;       assign m_axi_awaddr = s_axi_awaddr;
  assign m_axi_awlen = s_axi_awlen;
  assign m_axi_awburst = s_axi_awburst; assign m_axi_awlock = s_axi_awlock;
  assign m_axi_awcache = s_axi_awcache; assign m_axi_awprot = s_axi_awprot;
  assign m_axi_awvalid = s_axi_awvalid & en;
  assign s_axi_awready = m_axi_awready & en;
  assign m_axi_wdata = s_axi_wdata;     assign m_axi_wstrb = s_axi_wstrb;
  assign m_axi_wlast = s_axi_wlast;
  assign m_axi_wvalid = s_axi_wvalid & en;
  assign s_axi_wready = m_axi_wready & en;
  assign s_axi_bid = m_axi_bid;         assign s_axi_bresp = m_axi_bresp;
  assign s_axi_bvalid = m_axi_bvalid & en;
  assign m_axi_bready = s_axi_bready & en;
  assign m_axi_arid = s_axi_arid;       assign m_axi_araddr = s_axi_araddr;
  assign m_axi_arlen = s_axi_arlen;
  assign m_axi_arburst = s_axi_arburst; assign m_axi_arlock = s_axi_arlock;
  assign m_axi_arcache = s_axi_arcache; assign m_axi_arprot = s_axi_arprot;
  assign m_axi_arvalid = s_axi_arvalid & en;
  assign s_axi_arready = m_axi_arready & en;
  assign s_axi_rid = m_axi_rid;         assign s_axi_rdata = m_axi_rdata;
  assign s_axi_rresp = m_axi_rresp;     assign s_axi_rlast = m_axi_rlast;
  assign s_axi_rvalid = m_axi_rvalid & en;
  assign m_axi_rready = s_axi_rready & en;
endmodule
