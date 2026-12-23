// AXI4-Lite isolation gate at the static/dynamic boundary.
// s_axi faces the static region, m_axi faces the dynamic region (ULP).
// With decouple = 1 every handshake signal coming from the ULP is ignored, no request
// is presented to it, and requests from the static side are answered here with an
// error response. Register slices sit on the static side of this gate.
`timescale 1ps/1ps
module axil_gate #(
  parameter integer ADDR_WIDTH = 25
) (
  (* X_INTERFACE_INFO = "xilinx.com:signal:clock:1.0 aclk CLK" *)
  (* X_INTERFACE_PARAMETER = "ASSOCIATED_BUSIF s_axi:m_axi" *)
  input  wire                  aclk,
  input  wire                  decouple,
  input  wire [ADDR_WIDTH-1:0] s_axi_awaddr,
  input  wire [2:0]            s_axi_awprot,
  input  wire                  s_axi_awvalid,
  output wire                  s_axi_awready,
  input  wire [31:0]           s_axi_wdata,
  input  wire [3:0]            s_axi_wstrb,
  input  wire                  s_axi_wvalid,
  output wire                  s_axi_wready,
  output wire [1:0]            s_axi_bresp,
  output wire                  s_axi_bvalid,
  input  wire                  s_axi_bready,
  input  wire [ADDR_WIDTH-1:0] s_axi_araddr,
  input  wire [2:0]            s_axi_arprot,
  input  wire                  s_axi_arvalid,
  output wire                  s_axi_arready,
  output wire [31:0]           s_axi_rdata,
  output wire [1:0]            s_axi_rresp,
  output wire                  s_axi_rvalid,
  input  wire                  s_axi_rready,
  output wire [ADDR_WIDTH-1:0] m_axi_awaddr,
  output wire [2:0]            m_axi_awprot,
  output wire                  m_axi_awvalid,
  input  wire                  m_axi_awready,
  output wire [31:0]           m_axi_wdata,
  output wire [3:0]            m_axi_wstrb,
  output wire                  m_axi_wvalid,
  input  wire                  m_axi_wready,
  input  wire [1:0]            m_axi_bresp,
  input  wire                  m_axi_bvalid,
  output wire                  m_axi_bready,
  output wire [ADDR_WIDTH-1:0] m_axi_araddr,
  output wire [2:0]            m_axi_arprot,
  output wire                  m_axi_arvalid,
  input  wire                  m_axi_arready,
  input  wire [31:0]           m_axi_rdata,
  input  wire [1:0]            m_axi_rresp,
  input  wire                  m_axi_rvalid,
  output wire                  m_axi_rready
);
  // While decoupled the dynamic region is cut off and this block answers by itself
  // (error response, read data all ones) so that the host never waits on a region
  // that is being reconfigured. A local answer that has started is always finished,
  // also if the gate opens in the meantime.
  // Local copy of the decouple level (slow, quasi-static): keeps the control's fan-out
  // and routing distance off the boundary handshake paths. Powers up decoupled.
  (* dont_touch = "true" *) reg dec_q = 1'b1;
  always @(posedge aclk) dec_q <= decouple;
  wire en = ~dec_q;
  reg aw_got = 1'b0, w_got = 1'b0, b_local = 1'b0, r_local = 1'b0;
  // a write is handled locally from the moment either half of it is taken locally
  wire local_w = dec_q | aw_got | w_got;
  always @(posedge aclk) begin
    if (local_w && s_axi_awvalid && s_axi_awready) aw_got <= 1'b1;
    if (local_w && s_axi_wvalid  && s_axi_wready)  w_got  <= 1'b1;
    if (aw_got && w_got) begin aw_got <= 1'b0; w_got <= 1'b0; b_local <= 1'b1; end
    if (b_local && s_axi_bready) b_local <= 1'b0;
    if (dec_q && s_axi_arvalid && s_axi_arready) r_local <= 1'b1;
    if (r_local && s_axi_rready) r_local <= 1'b0;
  end

  assign m_axi_awaddr  = s_axi_awaddr;
  assign m_axi_awprot  = s_axi_awprot;
  assign m_axi_awvalid = s_axi_awvalid & ~local_w & ~b_local;
  assign s_axi_awready = local_w ? (~aw_got & ~b_local) : (m_axi_awready & ~b_local);
  assign m_axi_wdata   = s_axi_wdata;
  assign m_axi_wstrb   = s_axi_wstrb;
  assign m_axi_wvalid  = s_axi_wvalid & ~local_w & ~b_local;
  assign s_axi_wready  = local_w ? (~w_got & ~b_local) : (m_axi_wready & ~b_local);
  assign s_axi_bresp   = b_local ? 2'b10 : m_axi_bresp;
  assign s_axi_bvalid  = b_local | (m_axi_bvalid & en);
  assign m_axi_bready  = s_axi_bready & en & ~b_local;
  assign m_axi_araddr  = s_axi_araddr;
  assign m_axi_arprot  = s_axi_arprot;
  assign m_axi_arvalid = s_axi_arvalid & en & ~r_local;
  assign s_axi_arready = en ? (m_axi_arready & ~r_local) : ~r_local;
  assign s_axi_rdata   = r_local ? 32'hFFFF_FFFF : m_axi_rdata;
  assign s_axi_rresp   = r_local ? 2'b10 : m_axi_rresp;
  assign s_axi_rvalid  = r_local | (m_axi_rvalid & en);
  assign m_axi_rready  = s_axi_rready & en & ~r_local;
endmodule
