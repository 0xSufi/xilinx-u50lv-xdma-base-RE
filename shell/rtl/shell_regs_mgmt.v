// Management-function (PF0) instance of the shell register block, with its capability table.
// Table entry words: dw0 = offset[15:0]<<16 | bar<<13 | rev<<8 | type, dw1 = offset[47:16],
// dw2 = version word (values copied from what AMD's U50LV shell publishes), dw3 = 0.
`timescale 1ps/1ps
`include "shell_ids.vh"
module shell_regs_mgmt (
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
  input  wire        s_axi_rready,
  output wire [1:0]  gate_wr,
  input  wire [1:0]  gate_rd,
  input  wire        calib_complete,
  input  wire [6:0]  hbm_temp_0,
  input  wire [6:0]  hbm_temp_1,
  input  wire        cattrip,
  input  wire        link_up,
  output wire        icap_reset_req
);
  function [127:0] entry(input [7:0] typ, input [47:0] off, input [31:0] ver);
    entry = {32'h0, ver, off[47:16], off[15:0], 3'd0, 5'd0, typ};
  endfunction
  localparam [6*128-1:0] TABLE = {
    128'h0, 128'h0,
    entry(8'h53, `MGMT_OFF_MAILBOX,  32'h0002_0100),
    entry(8'h52, `MGMT_OFF_PLATINFO, 32'h0001_0000),
    entry(8'h51, `MGMT_OFF_FLASH,    32'h0003_0200),
    entry(8'h50, `MGMT_OFF_UUID,     32'h0001_0000)
  };
  axil_shell_regs #(
    .N_ENTRIES(4), .ENTRIES(TABLE), .UUID(`SHELL_LOGIC_UUID), .PLATFORM_TYPE(32'h1), .BUILD_ID(`SHELL_BUILD_ID)
  ) regs (
    .aclk(aclk), .aresetn(aresetn),
    .s_axi_awaddr(s_axi_awaddr), .s_axi_awvalid(s_axi_awvalid), .s_axi_awready(s_axi_awready),
    .s_axi_wdata(s_axi_wdata), .s_axi_wstrb(s_axi_wstrb), .s_axi_wvalid(s_axi_wvalid), .s_axi_wready(s_axi_wready),
    .s_axi_bresp(s_axi_bresp), .s_axi_bvalid(s_axi_bvalid), .s_axi_bready(s_axi_bready),
    .s_axi_araddr(s_axi_araddr), .s_axi_arvalid(s_axi_arvalid), .s_axi_arready(s_axi_arready),
    .s_axi_rdata(s_axi_rdata), .s_axi_rresp(s_axi_rresp), .s_axi_rvalid(s_axi_rvalid), .s_axi_rready(s_axi_rready),
    .gate_wr(gate_wr), .gate_rd(gate_rd), .calib_complete(calib_complete),
    .hbm_temp_0(hbm_temp_0), .hbm_temp_1(hbm_temp_1), .cattrip(cattrip), .link_up(link_up),
    .icap_reset_req(icap_reset_req)
  );
endmodule
