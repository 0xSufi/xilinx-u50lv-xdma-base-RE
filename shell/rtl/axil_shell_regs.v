// Small AXI4-Lite register/ROM block for the static region.
// One instance per PCIe function; 64 KB of address space split into 4 KB pages:
//
//   page 0 (0x0000): XRT capability table (read-only). Header + up to 6 entries.
//   page 1 (0x1000): UUID ROM, four words, least-significant word first.
//   page 2 (0x2000): isolation gate. 0x0 = write register, 0x8 = read-back.
//                    Same layout as the AXI GPIO AMD uses for ep_pr_isolate_ulp_00.
//   page 3 (0x3000): memory calibration status, bit 0 (read-only).
//   page 4 (0x4000): ICAP reset request, bit 0 (read/write).
//   page 5 (0x5000): platform info. 0x0 = platform type (1 = single reconfigurable stage).
//   page 6 (0x6000): status. 0x0 = HBM temperature 0, 0x4 = HBM temperature 1,
//                    0x8 = {link_up, cattrip_seen}, 0xC = build id.
//   page 7 (0x7000): PCIe link monitor (0x0 write clear, 0x8 read toggled flag).
// Unused pages read zero. Every access completes; nothing can hang the bus.
`timescale 1ps/1ps
module axil_shell_regs #(
  parameter integer N_ENTRIES = 4,
  parameter [6*128-1:0] ENTRIES = {6*128{1'b0}},   // entry i = ENTRIES[i*128 +: 128] = {dw3,dw2,dw1,dw0}
  parameter [127:0] UUID = 128'h0,
  parameter [31:0] PLATFORM_TYPE = 32'h1,
  parameter [31:0] BUILD_ID = 32'h0
) (
  input  wire        aclk,
  input  wire        aresetn,
  input  wire [15:0] s_axi_awaddr,
  input  wire        s_axi_awvalid,
  output reg         s_axi_awready,
  input  wire [31:0] s_axi_wdata,
  input  wire [3:0]  s_axi_wstrb,
  input  wire        s_axi_wvalid,
  output reg         s_axi_wready,
  output wire [1:0]  s_axi_bresp,
  output reg         s_axi_bvalid,
  input  wire        s_axi_bready,
  input  wire [15:0] s_axi_araddr,
  input  wire        s_axi_arvalid,
  output reg         s_axi_arready,
  output reg  [31:0] s_axi_rdata,
  output wire [1:0]  s_axi_rresp,
  output reg         s_axi_rvalid,
  input  wire        s_axi_rready,
  // gate
  output reg  [1:0]  gate_wr = 2'b00,  // raw value written by the driver; survives bus resets
  input  wire [1:0]  gate_rd,          // read-back of the applied state
  // status inputs (may be asynchronous; synchronised here)
  input  wire        calib_complete,
  input  wire [6:0]  hbm_temp_0,
  input  wire [6:0]  hbm_temp_1,
  input  wire        cattrip,
  input  wire        link_up,
  output reg         icap_reset_req = 1'b0
);
  assign s_axi_bresp = 2'b00;
  assign s_axi_rresp = 2'b00;

  // synchronisers
  (* ASYNC_REG = "TRUE" *) reg [1:0] calib_s = 2'b00;
  (* ASYNC_REG = "TRUE" *) reg [1:0] cat_s = 2'b00;
  (* ASYNC_REG = "TRUE" *) reg [1:0] link_s = 2'b00;
  (* ASYNC_REG = "TRUE" *) reg [6:0] t0_m = 7'd0, t0_s = 7'd0, t1_m = 7'd0, t1_s = 7'd0;
  reg cattrip_seen = 1'b0;
  reg link_d = 1'b0, link_toggled = 1'b0, link_clear = 1'b0;
  always @(posedge aclk) begin
    calib_s <= {calib_s[0], calib_complete};
    cat_s   <= {cat_s[0], cattrip};
    link_s  <= {link_s[0], link_up};
    t0_m <= hbm_temp_0; t0_s <= t0_m;
    t1_m <= hbm_temp_1; t1_s <= t1_m;
    if (cat_s[1]) cattrip_seen <= 1'b1;
    link_d <= link_s[1];
    if (link_clear) link_toggled <= 1'b0;
    else if (link_d != link_s[1]) link_toggled <= 1'b1;
  end

  // capability table
  wire [31:0] tbl_len = 32'd16 + N_ENTRIES * 32'd16;
  function [31:0] table_word(input [9:0] widx);
    reg [9:0] e;
    begin
      if (widx == 10'd0)      table_word = 32'h1000_0001;      // format, as AMD publishes it
      else if (widx == 10'd1) table_word = tbl_len;
      else if (widx == 10'd2) table_word = 32'h0000_0010;      // entry size
      else if (widx == 10'd3) table_word = 32'h0;
      else begin
        e = (widx - 10'd4) >> 2;
        if (e < N_ENTRIES) table_word = ENTRIES[(widx - 10'd4) * 32 +: 32];
        else if (e == N_ENTRIES && widx[1:0] == 2'b00) table_word = 32'h0000_00FF;  // end marker
        else table_word = 32'h0;
      end
    end
  endfunction

  // write channel: accept address and data together
  reg [15:0] waddr;
  always @(posedge aclk) begin
    if (!aresetn) begin
      // gate_wr and icap_reset_req are deliberately not reset here: a PCIe hot reset
      // must not freeze a dynamic region that is already loaded.
      s_axi_awready <= 1'b0; s_axi_wready <= 1'b0; s_axi_bvalid <= 1'b0;
      link_clear <= 1'b0;
    end else begin
      s_axi_awready <= 1'b0; s_axi_wready <= 1'b0;
      if (s_axi_awvalid && s_axi_wvalid && !s_axi_awready && !s_axi_bvalid) begin
        s_axi_awready <= 1'b1; s_axi_wready <= 1'b1; s_axi_bvalid <= 1'b1;
        if (s_axi_wstrb[0]) begin
          case (s_axi_awaddr[15:2])
            14'h0800: gate_wr        <= s_axi_wdata[1:0];   // 0x2000
            14'h1000: icap_reset_req <= s_axi_wdata[0];     // 0x4000
            14'h1C00: link_clear     <= s_axi_wdata[0];     // 0x7000
            default: ;
          endcase
        end
      end else if (s_axi_bvalid && s_axi_bready) begin
        s_axi_bvalid <= 1'b0;
      end
    end
  end

  // read channel
  always @(posedge aclk) begin
    if (!aresetn) begin
      s_axi_arready <= 1'b0; s_axi_rvalid <= 1'b0; s_axi_rdata <= 32'h0;
    end else begin
      s_axi_arready <= 1'b0;
      if (s_axi_arvalid && !s_axi_arready && !s_axi_rvalid) begin
        s_axi_arready <= 1'b1; s_axi_rvalid <= 1'b1;
        case (s_axi_araddr[15:12])
          4'h0: s_axi_rdata <= table_word(s_axi_araddr[11:2]);
          4'h1: s_axi_rdata <= (s_axi_araddr[11:4] == 8'h00) ? UUID[s_axi_araddr[3:2] * 32 +: 32] : 32'h0;
          4'h2: case (s_axi_araddr[11:2])
                  10'h000: s_axi_rdata <= {30'h0, gate_wr};
                  10'h001: s_axi_rdata <= 32'hFFFF_FFFF;       // looks like an AXI GPIO tri-state register
                  10'h002: s_axi_rdata <= {30'h0, gate_rd};
                  default: s_axi_rdata <= 32'h0;
                endcase
          4'h3: s_axi_rdata <= (s_axi_araddr[11:2] == 10'h000) ? {31'h0, calib_s[1]} : 32'h0;
          4'h4: s_axi_rdata <= (s_axi_araddr[11:2] == 10'h000) ? {31'h0, icap_reset_req} : 32'h0;
          4'h5: s_axi_rdata <= (s_axi_araddr[11:2] == 10'h000) ? PLATFORM_TYPE : 32'h0;
          4'h6: case (s_axi_araddr[11:2])
                  10'h000: s_axi_rdata <= {25'h0, t0_s};
                  10'h001: s_axi_rdata <= {25'h0, t1_s};
                  10'h002: s_axi_rdata <= {30'h0, link_s[1], cattrip_seen};
                  10'h003: s_axi_rdata <= BUILD_ID;
                  default: s_axi_rdata <= 32'h0;
                endcase
          4'h7: case (s_axi_araddr[11:2])
                  10'h000: s_axi_rdata <= {31'h0, link_clear};
                  10'h002: s_axi_rdata <= {31'h0, link_toggled};
                  default: s_axi_rdata <= 32'h0;
                endcase
          default: s_axi_rdata <= 32'h0;
        endcase
      end else if (s_axi_rvalid && s_axi_rready) begin
        s_axi_rvalid <= 1'b0;
      end
    end
  end
endmodule
