// Small AXI4 slave RAM (512-bit data, full-width INCR bursts only) for simulation.
`timescale 1ps/1ps
module sim_axi_ram (
  input  wire         clk, input wire resetn,
  input  wire [3:0]   awid, input wire [38:0] awaddr, input wire [7:0] awlen, input wire awvalid, output reg awready,
  input  wire [511:0] wdata, input wire [63:0] wstrb, input wire wlast, input wire wvalid, output reg wready,
  output reg  [3:0]   bid, output wire [1:0] bresp, output reg bvalid, input wire bready,
  input  wire [3:0]   arid, input wire [38:0] araddr, input wire [7:0] arlen, input wire arvalid, output reg arready,
  output reg  [3:0]   rid, output reg [511:0] rdata, output wire [1:0] rresp, output reg rlast, output reg rvalid, input wire rready
);
  reg [511:0] mem [0:63];            // 4 KB
  reg [5:0] wptr, rptr; reg [7:0] rcnt; reg wbusy = 0, rbusy = 0;
  integer i;
  assign bresp = 2'b00; assign rresp = 2'b00;
  always @(posedge clk) begin
    if (!resetn) begin
      awready <= 0; wready <= 0; bvalid <= 0; arready <= 0; rvalid <= 0; rlast <= 0; wbusy <= 0; rbusy <= 0;
    end else begin
      awready <= !wbusy && !awready && awvalid && !bvalid;
      if (awvalid && awready) begin wptr <= awaddr[11:6]; bid <= awid; wbusy <= 1; wready <= 1;
        $display("ULPSIM h2c AW addr %010x len %0d", awaddr, awlen); end
      if (wvalid && wready) begin
        for (i = 0; i < 64; i = i + 1) if (wstrb[i]) mem[wptr][8*i +: 8] <= wdata[8*i +: 8];
        wptr <= wptr + 1;
        if (wlast) begin wready <= 0; bvalid <= 1; wbusy <= 0; end
      end
      if (bvalid && bready) bvalid <= 0;
      arready <= !rbusy && !arready && arvalid;
      if (arvalid && arready) begin rptr <= araddr[11:6]; rcnt <= arlen; rid <= arid; rbusy <= 1;
        $display("ULPSIM h2c AR addr %010x len %0d", araddr, arlen); end
      if (rbusy && (!rvalid || rready)) begin
        rvalid <= 1; rdata <= mem[rptr]; rlast <= (rcnt == 0); rptr <= rptr + 1;
        if (rcnt == 0) rbusy <= 0; else rcnt <= rcnt - 1;
      end else if (rvalid && rready) begin rvalid <= 0; rlast <= 0; end
    end
  end
endmodule
