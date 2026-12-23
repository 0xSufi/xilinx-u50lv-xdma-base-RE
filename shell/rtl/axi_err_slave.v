// AXI4 slave that completes every transaction with SLVERR and never stalls.
// Terminates the dynamic region's host-memory master port (not supported by this shell).
`timescale 1ps/1ps
module axi_err_slave #(
  parameter integer ID_WIDTH = 2,
  parameter integer ADDR_WIDTH = 64,
  parameter integer DATA_WIDTH = 512
) (
  input  wire                    aclk,
  input  wire                    aresetn,
  input  wire [ID_WIDTH-1:0]     s_axi_awid,
  input  wire [ADDR_WIDTH-1:0]   s_axi_awaddr,
  input  wire [7:0]              s_axi_awlen,
  input  wire [2:0]              s_axi_awsize,
  input  wire [1:0]              s_axi_awburst,
  input  wire                    s_axi_awlock,
  input  wire [3:0]              s_axi_awcache,
  input  wire [2:0]              s_axi_awprot,
  input  wire [3:0]              s_axi_awqos,
  input  wire [3:0]              s_axi_awregion,
  input  wire                    s_axi_awvalid,
  output wire                    s_axi_awready,
  input  wire [DATA_WIDTH-1:0]   s_axi_wdata,
  input  wire [DATA_WIDTH/8-1:0] s_axi_wstrb,
  input  wire                    s_axi_wlast,
  input  wire                    s_axi_wvalid,
  output wire                    s_axi_wready,
  output reg  [ID_WIDTH-1:0]     s_axi_bid,
  output wire [1:0]              s_axi_bresp,
  output reg                     s_axi_bvalid,
  input  wire                    s_axi_bready,
  input  wire [ID_WIDTH-1:0]     s_axi_arid,
  input  wire [ADDR_WIDTH-1:0]   s_axi_araddr,
  input  wire [7:0]              s_axi_arlen,
  input  wire [2:0]              s_axi_arsize,
  input  wire [1:0]              s_axi_arburst,
  input  wire                    s_axi_arlock,
  input  wire [3:0]              s_axi_arcache,
  input  wire [2:0]              s_axi_arprot,
  input  wire [3:0]              s_axi_arqos,
  input  wire [3:0]              s_axi_arregion,
  input  wire                    s_axi_arvalid,
  output wire                    s_axi_arready,
  output reg  [ID_WIDTH-1:0]     s_axi_rid,
  output wire [DATA_WIDTH-1:0]   s_axi_rdata,
  output wire [1:0]              s_axi_rresp,
  output wire                    s_axi_rlast,
  output reg                     s_axi_rvalid,
  input  wire                    s_axi_rready
);
  assign s_axi_bresp = 2'b10;
  assign s_axi_rresp = 2'b10;
  assign s_axi_rdata = {DATA_WIDTH{1'b0}};

  // write: one transaction at a time
  reg w_busy;   // address taken, collecting data
  assign s_axi_awready = !w_busy && !s_axi_bvalid;
  assign s_axi_wready  = w_busy;
  always @(posedge aclk) begin
    if (!aresetn) begin
      w_busy <= 1'b0; s_axi_bvalid <= 1'b0; s_axi_bid <= {ID_WIDTH{1'b0}};
    end else begin
      if (s_axi_awvalid && s_axi_awready) begin w_busy <= 1'b1; s_axi_bid <= s_axi_awid; end
      if (s_axi_wvalid && s_axi_wready && s_axi_wlast) begin w_busy <= 1'b0; s_axi_bvalid <= 1'b1; end
      if (s_axi_bvalid && s_axi_bready) s_axi_bvalid <= 1'b0;
    end
  end

  // read
  reg [7:0] r_left;
  assign s_axi_arready = !s_axi_rvalid;
  assign s_axi_rlast   = (r_left == 8'd0);
  always @(posedge aclk) begin
    if (!aresetn) begin
      s_axi_rvalid <= 1'b0; r_left <= 8'd0; s_axi_rid <= {ID_WIDTH{1'b0}};
    end else begin
      if (s_axi_arvalid && s_axi_arready) begin
        s_axi_rvalid <= 1'b1; r_left <= s_axi_arlen; s_axi_rid <= s_axi_arid;
      end else if (s_axi_rvalid && s_axi_rready) begin
        if (r_left == 8'd0) s_axi_rvalid <= 1'b0;
        else r_left <= r_left - 8'd1;
      end
    end
  end
endmodule
