// Vendor-specific extended capability (VSEC ID 0x0020) for both PCIe functions.
// Sits on the PCIe hard block's extended-configuration interface, which hands
// config registers 0xE80..0xFFF to user logic. XRT reads this capability to find
// a table in a BAR that lists the UUID ROM, flash controller, mailbox, etc.
//
//   0xE80: [15:0] cap ID 0x000B, [19:16] cap version 1, [31:20] next pointer (0)
//   0xE84: [15:0] VSEC ID 0x0020, [19:16] VSEC rev 0, [31:20] VSEC length 0x010
//   0xE88: [3:0] BAR index, [31:4] table offset [31:4]
//   0xE8C: table offset [63:32]
`timescale 1ps/1ps
module pcie_vsec #(
  parameter [31:0] PF0_TABLE = 32'h0000_0000,  // {offset[31:4], bar[3:0]} for function 0
  parameter [31:0] PF1_TABLE = 32'h0000_0000   // same for function 1
) (
  input  wire        clk,
  (* X_INTERFACE_INFO = "xilinx.com:interface:pcie3_cfg_ext:1.0 cfg_ext read_received" *) (* X_INTERFACE_MODE = "slave" *)
  input  wire        cfg_ext_read_received,
  (* X_INTERFACE_INFO = "xilinx.com:interface:pcie3_cfg_ext:1.0 cfg_ext write_received" *)
  input  wire        cfg_ext_write_received,
  (* X_INTERFACE_INFO = "xilinx.com:interface:pcie3_cfg_ext:1.0 cfg_ext register_number" *)
  input  wire [9:0]  cfg_ext_register_number,
  (* X_INTERFACE_INFO = "xilinx.com:interface:pcie3_cfg_ext:1.0 cfg_ext function_number" *)
  input  wire [7:0]  cfg_ext_function_number,
  (* X_INTERFACE_INFO = "xilinx.com:interface:pcie3_cfg_ext:1.0 cfg_ext write_data" *)
  input  wire [31:0] cfg_ext_write_data,
  (* X_INTERFACE_INFO = "xilinx.com:interface:pcie3_cfg_ext:1.0 cfg_ext write_byte_enable" *)
  input  wire [3:0]  cfg_ext_write_byte_enable,
  (* X_INTERFACE_INFO = "xilinx.com:interface:pcie3_cfg_ext:1.0 cfg_ext read_data" *)
  output reg  [31:0] cfg_ext_read_data = 32'h0,
  (* X_INTERFACE_INFO = "xilinx.com:interface:pcie3_cfg_ext:1.0 cfg_ext read_data_valid" *)
  output reg         cfg_ext_read_data_valid = 1'b0
);
  localparam [9:0] REG_BASE = 10'h3A0;   // 0xE80 >> 2

  wire [31:0] table_ptr = (cfg_ext_function_number[1:0] == 2'd1) ? PF1_TABLE : PF0_TABLE;
  wire        fn_ok     = (cfg_ext_function_number[7:1] == 7'd0);

  always @(posedge clk) begin
    cfg_ext_read_data_valid <= cfg_ext_read_received;
    if (cfg_ext_read_received) begin
      if (!fn_ok) cfg_ext_read_data <= 32'h0;
      else case (cfg_ext_register_number)
        REG_BASE + 10'd0: cfg_ext_read_data <= 32'h0001_000B;
        REG_BASE + 10'd1: cfg_ext_read_data <= 32'h0100_0020;
        REG_BASE + 10'd2: cfg_ext_read_data <= table_ptr;
        default:          cfg_ext_read_data <= 32'h0;
      endcase
    end
  end
endmodule
