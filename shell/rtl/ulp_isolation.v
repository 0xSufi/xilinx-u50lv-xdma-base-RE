// Isolation and reset control for the dynamic region (ULP).
//
// gate_wr[0] = 1 means the ULP is open for business; 0 means frozen. The XRT driver
// writes 0 before loading a partial bitstream, then 2 and 3 afterwards (or 0 then 1
// for a reset pulse), so only bit 0 matters and every "open" value has bit 0 set.
//
// While frozen: the AXI decouplers are closed, the ULP is held in reset and the
// sideband signals coming out of the ULP are forced to safe values. The HBM
// catastrophic-temperature output in particular must never glitch high during
// reconfiguration, because the satellite controller reacts by cutting power.
`timescale 1ps/1ps
module ulp_isolation (
  input  wire        clk_ctrl,          // 50 MHz control clock (gate register domain)
  input  wire        clk_pcie,          // 250 MHz PCIe user clock
  input  wire        resetn_ctrl,       // static-region reset, control domain
  input  wire        resetn_pcie,       // static-region reset, PCIe domain
  input  wire [1:0]  gate_wr,
  output wire [1:0]  gate_rd,
  output wire        decouple_ctrl,     // to decouplers on control-clock interfaces
  output wire        decouple_pcie,     // to decouplers on PCIe-clock interfaces
  output wire        ulp_resetn_ctrl,   // to ULP blp_s_aresetn_ctrl_00
  output wire        ulp_resetn_pcie,   // to ULP blp_s_aresetn_pcie_00
  // sideband from ULP
  input  wire        ulp_cattrip,
  input  wire        ulp_calib_complete,
  input  wire [6:0]  ulp_hbm_temp_0,
  input  wire [6:0]  ulp_hbm_temp_1,
  // cleaned sideband into the static region
  output wire        cattrip_pin,
  output wire        calib_complete,
  output wire [6:0]  hbm_temp_0,
  output wire [6:0]  hbm_temp_1
);
  reg open_ctrl = 1'b0;
  always @(posedge clk_ctrl) open_ctrl <= gate_wr[0];
  assign gate_rd = {gate_wr[1], open_ctrl};

  (* ASYNC_REG = "TRUE" *) reg [2:0] open_pcie_s = 3'b000;
  always @(posedge clk_pcie) open_pcie_s <= {open_pcie_s[1:0], open_ctrl};
  wire open_pcie = open_pcie_s[2];

  assign decouple_ctrl = ~open_ctrl;
  assign decouple_pcie = ~open_pcie;

  // Resets to the ULP: asserted while frozen, released a few cycles after opening.
  reg [7:0] rst_cnt_ctrl = 8'h00;
  reg       ulp_rstn_ctrl_r = 1'b0;
  always @(posedge clk_ctrl) begin
    if (!resetn_ctrl || !open_ctrl) begin rst_cnt_ctrl <= 8'h00; ulp_rstn_ctrl_r <= 1'b0; end
    else if (rst_cnt_ctrl != 8'hFF) rst_cnt_ctrl <= rst_cnt_ctrl + 8'h01;
    else ulp_rstn_ctrl_r <= 1'b1;
  end
  reg [9:0] rst_cnt_pcie = 10'h000;
  reg       ulp_rstn_pcie_r = 1'b0;
  always @(posedge clk_pcie) begin
    if (!resetn_pcie || !open_pcie) begin rst_cnt_pcie <= 10'h000; ulp_rstn_pcie_r <= 1'b0; end
    else if (rst_cnt_pcie != 10'h3FF) rst_cnt_pcie <= rst_cnt_pcie + 10'h001;
    else ulp_rstn_pcie_r <= 1'b1;
  end
  assign ulp_resetn_ctrl = ulp_rstn_ctrl_r;
  assign ulp_resetn_pcie = ulp_rstn_pcie_r;

  // Sideband cleaning (control clock). The enable lags the gate by the reset counter,
  // so nothing from the ULP is believed until it has been out of reset for a while.
  wire sb_en = ulp_rstn_ctrl_r;
  (* ASYNC_REG = "TRUE" *) reg [1:0] cat_s = 2'b00;
  (* ASYNC_REG = "TRUE" *) reg [1:0] cal_s = 2'b00;
  (* ASYNC_REG = "TRUE" *) reg [6:0] t0_m = 7'd0, t0_s = 7'd0, t1_m = 7'd0, t1_s = 7'd0;
  reg [3:0] cat_filt = 4'h0;
  reg       cat_out = 1'b0;
  always @(posedge clk_ctrl) begin
    cat_s <= {cat_s[0], ulp_cattrip & sb_en};
    cal_s <= {cal_s[0], ulp_calib_complete & sb_en};
    t0_m <= sb_en ? ulp_hbm_temp_0 : 7'd0; t0_s <= t0_m;
    t1_m <= sb_en ? ulp_hbm_temp_1 : 7'd0; t1_s <= t1_m;
    // require the trip signal to hold for 16 control-clock cycles before asserting the pin
    if (!sb_en || !cat_s[1]) cat_filt <= 4'h0;
    else if (cat_filt != 4'hF) cat_filt <= cat_filt + 4'h1;
    cat_out <= sb_en && cat_s[1] && (cat_filt == 4'hF);
  end
  assign cattrip_pin    = cat_out;
  assign calib_complete = cal_s[1];
  assign hbm_temp_0     = t0_s;
  assign hbm_temp_1     = t1_s;
endmodule
