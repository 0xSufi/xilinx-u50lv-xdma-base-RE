// Minimal AXI4-Lite slave for simulation: offset 0 reads IDENT, offset 4 is a
// read/write scratch register, anything else reads the address back.
`timescale 1ps/1ps
module sim_axil_slave #(parameter [31:0] IDENT = 32'h0) (
  input  wire        clk, input wire resetn,
  input  wire [24:0] awaddr, input wire awvalid, output reg awready,
  input  wire [31:0] wdata, input wire [3:0] wstrb, input wire wvalid, output reg wready,
  output wire [1:0]  bresp, output reg bvalid, input wire bready,
  input  wire [24:0] araddr, input wire arvalid, output reg arready,
  output reg  [31:0] rdata, output wire [1:0] rresp, output reg rvalid, input wire rready
);
  reg [31:0] scratch = 32'h0;
  reg [24:0] wa; reg have_aw = 0, have_w = 0; reg [31:0] wd;
  assign bresp = 2'b00; assign rresp = 2'b00;
  always @(posedge clk) begin
    if (!resetn) begin
      awready <= 0; wready <= 0; bvalid <= 0; arready <= 0; rvalid <= 0; have_aw <= 0; have_w <= 0;
    end else begin
      awready <= !have_aw && !awready && awvalid;
      wready  <= !have_w && !wready && wvalid;
      if (awvalid && awready) begin wa <= awaddr; have_aw <= 1; end
      if (wvalid && wready) begin wd <= wdata; have_w <= 1; end
      if (have_aw && have_w && !bvalid) begin
        if (wa[11:0] == 12'h004) scratch <= wd;
        bvalid <= 1; have_aw <= 0; have_w <= 0;
        $display("ULPSIM %m write addr %07x data %08x", wa, wd);
      end
      if (bvalid && bready) bvalid <= 0;
      arready <= !arready && arvalid && !rvalid;
      if (arvalid && arready) begin
        rvalid <= 1;
        rdata <= (araddr[11:0] == 12'h000) ? IDENT : (araddr[11:0] == 12'h004) ? scratch : {7'h0, araddr};
        $display("ULPSIM %m read addr %07x", araddr);
      end
      if (rvalid && rready) rvalid <= 0;
    end
  end
endmodule
