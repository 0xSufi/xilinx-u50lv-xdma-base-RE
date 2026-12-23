// User-function (PF1) instance of the shell register block: capability table with the
// mailbox and platform-info entries only (the user function has no UUID ROM of its own).
`timescale 1ps/1ps
`include "shell_ids.vh"
module shell_regs_user (
  input  wire        aclk,
  input  wire        aresetn,
  input  wire [15:0] s_axi_awaddr,
  input  wire        s_axi_awvalid,
  output wire        s_axi_awready,
  input  wire [31:0] s_axi_wdata,
  input  wire [3:0]  s_axi_wstrb,
  input  wire        s_axi_wvalid,
  output wire        s_axi_wready,
  output wire [1:0]  s_axi_bresp,
  output wire        s_axi_bvalid,
  input  wire        s_axi_bready,
  input  wire [15:0] s_axi_araddr,
  input  wire        s_axi_arvalid,
  output wire        s_axi_arready,
  output wire [31:0] s_axi_rdata,
  output wire [1:0]  s_axi_rresp,
  output wire        s_axi_rvalid,
  input  wire        s_axi_rready
);
  function [127:0] entry(input [7:0] typ, input [47:0] off, input [31:0] ver);
    entry = {32'h0, ver, off[47:16], off[15:0], 3'd0, 5'd0, typ};
  endfunction
  localparam [6*128-1:0] TABLE = {
    128'h0, 128'h0, 128'h0, 128'h0,
    entry(8'h52, `USER_OFF_PLATINFO, 32'h0001_0000),
    entry(8'h53, `USER_OFF_MAILBOX,  32'h0002_0100)
  };
  axil_shell_regs #(
    .N_ENTRIES(2), .ENTRIES(TABLE), .UUID(128'h0), .PLATFORM_TYPE(32'h1), .BUILD_ID(`SHELL_BUILD_ID)
  ) regs (
    .aclk(aclk), .aresetn(aresetn),
    .s_axi_awaddr(s_axi_awaddr), .s_axi_awvalid(s_axi_awvalid), .s_axi_awready(s_axi_awready),
    .s_axi_wdata(s_axi_wdata), .s_axi_wstrb(s_axi_wstrb), .s_axi_wvalid(s_axi_wvalid), .s_axi_wready(s_axi_wready),
    .s_axi_bresp(s_axi_bresp), .s_axi_bvalid(s_axi_bvalid), .s_axi_bready(s_axi_bready),
    .s_axi_araddr(s_axi_araddr), .s_axi_arvalid(s_axi_arvalid), .s_axi_arready(s_axi_arready),
    .s_axi_rdata(s_axi_rdata), .s_axi_rresp(s_axi_rresp), .s_axi_rvalid(s_axi_rvalid), .s_axi_rready(s_axi_rready),
    .gate_wr(), .gate_rd(2'b00), .calib_complete(1'b0),
    .hbm_temp_0(7'd0), .hbm_temp_1(7'd0), .cattrip(1'b0), .link_up(1'b0),
    .icap_reset_req()
  );
endmodule
