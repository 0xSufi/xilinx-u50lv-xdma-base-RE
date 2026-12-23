# Block design of the static region ("blp") of the clean-room U50LV shell.
# Sourced inside a project whose part is xcu50-fsvh2104-2LV-e and which already
# contains the RTL in shell/rtl (module references below).
#
# Address plan (offsets inside each function's BAR0, 32 MB):
#   management function (PF0)                 user function (PF1)
#     0x0002000 firewall, ULP mgmt control       0x1200000 ULP debug control   (2 MB)
#     0x0003000 firewall, ULP user control       0x1400000 ULP user control 0  (4 MB)
#     0x0004000 firewall, ULP debug control      0x1800000 ULP user control 1  (4 MB)
#     0x0005000 firewall, DMA data               0x1F00000 mailbox, user side
#     0x0800000 ULP mgmt control 0 (8 MB)        0x1F10000 shell registers (64 KB)
#     0x1000000 ULP mgmt control 1 (2 MB)
#     0x1E88000 HWICAP
#     0x1F06000 flash controller (AXI Quad SPI)
#     0x1F10000 mailbox, management side
#     0x1F20000 shell registers (64 KB)
# Behind pf_route the user function appears at USER_BASE and the
# management function at MGMT_BASE.

if {![info exists USER_BASE]} { set USER_BASE 0x00000000 }
if {![info exists MGMT_BASE]} { set MGMT_BASE 0x02000000 }
# Bit position of the function number in the DMA core AXI4-Lite user sideband.
if {![info exists PF_ROUTE_FN_LSB]} { set PF_ROUTE_FN_LSB 0 }

create_bd_design blp

proc cell {vlnv name {cfg {}}} {
  set c [create_bd_cell -type ip -vlnv $vlnv $name]
  if {[llength $cfg]} { set_property -dict $cfg $c }
  return $c
}
proc mref {mod name {cfg {}}} {
  set c [create_bd_cell -type module -reference $mod $name]
  if {[llength $cfg]} { set_property -dict $cfg $c }
  return $c
}
proc net {args} {
  set objs {}
  foreach p $args {
    if {[llength [get_bd_pins -quiet $p]]} { lappend objs [get_bd_pins $p] } else { lappend objs [get_bd_ports $p] }
  }
  connect_bd_net {*}$objs
}
proc inet {a b} {
  set pa [expr {[llength [get_bd_intf_pins -quiet $a]] ? [get_bd_intf_pins $a] : [get_bd_intf_ports $a]}]
  set pb [expr {[llength [get_bd_intf_pins -quiet $b]] ? [get_bd_intf_pins $b] : [get_bd_intf_ports $b]}]
  connect_bd_intf_net $pa $pb
}

# ---------------------------------------------------------------- external ports
create_bd_intf_port -mode Slave  -vlnv xilinx.com:interface:diff_clock_rtl:1.0 io_clk_pcie_00
set_property CONFIG.FREQ_HZ 100000000 [get_bd_intf_ports io_clk_pcie_00]
create_bd_intf_port -mode Slave  -vlnv xilinx.com:interface:diff_clock_rtl:1.0 io_clk_freerun_00
set_property CONFIG.FREQ_HZ 100000000 [get_bd_intf_ports io_clk_freerun_00]
create_bd_intf_port -mode Master -vlnv xilinx.com:interface:pcie_7x_mgt_rtl:1.0 io_gt_pcie_00
create_bd_port -dir I -type rst io_perst_n_00
set_property CONFIG.POLARITY ACTIVE_LOW [get_bd_ports io_perst_n_00]
create_bd_port -dir O io_hbm_cattrip_00
create_bd_port -dir I -from 1 -to 0 io_data_satellite_ctrl_00

# ---------------------------------------------------------------- clocks
cell xilinx.com:ip:util_ds_buf:2.2 pcie_refclk_ibuf {CONFIG.C_BUF_TYPE {IBUFDSGTE}}
inet io_clk_pcie_00 pcie_refclk_ibuf/CLK_IN_D

create_bd_cell -type hier freerun_clk
cell xilinx.com:ip:util_ds_buf:2.2 freerun_clk/freerun_clk_ibufds {CONFIG.C_BUF_TYPE {IBUFDS}}
cell xilinx.com:ip:util_ds_buf:2.2 freerun_clk/bufg_div  {CONFIG.C_BUF_TYPE {BUFGCE_DIV} CONFIG.C_BUFGCE_DIV {1}}
cell xilinx.com:ip:util_ds_buf:2.2 freerun_clk/bufg_ctrl {CONFIG.C_BUF_TYPE {BUFGCE_DIV} CONFIG.C_BUFGCE_DIV {2}}
cell xilinx.com:ip:xlconstant:1.1 one  {CONFIG.CONST_VAL {1} CONFIG.CONST_WIDTH {1}}
cell xilinx.com:ip:xlconstant:1.1 zero {CONFIG.CONST_VAL {0} CONFIG.CONST_WIDTH {1}}
inet io_clk_freerun_00 freerun_clk/freerun_clk_ibufds/CLK_IN_D
net freerun_clk/freerun_clk_ibufds/IBUF_OUT freerun_clk/bufg_div/BUFGCE_I freerun_clk/bufg_ctrl/BUFGCE_I
net one/dout freerun_clk/bufg_div/BUFGCE_CE freerun_clk/bufg_ctrl/BUFGCE_CE
net zero/dout freerun_clk/bufg_div/BUFGCE_CLR freerun_clk/bufg_ctrl/BUFGCE_CLR
set CLK_FREERUN freerun_clk/bufg_div/BUFGCE_O
set CLK_CTRL    freerun_clk/bufg_ctrl/BUFGCE_O

# ---------------------------------------------------------------- PCIe hard block
cell xilinx.com:ip:pcie4c_uscale_plus:1.0 pcie [list \
  CONFIG.mode_selection {Advanced} \
  CONFIG.PL_LINK_CAP_MAX_LINK_WIDTH {X4} CONFIG.PL_LINK_CAP_MAX_LINK_SPEED {8.0_GT/s} \
  CONFIG.axisten_if_width {128_bit} CONFIG.axisten_freq {250} \
  CONFIG.AXISTEN_IF_CQ_ALIGNMENT_MODE {Address_Aligned} CONFIG.axisten_if_enable_client_tag {true} \
  CONFIG.plltype {QPLL1} CONFIG.en_ext_clk {false} \
  CONFIG.pcie_blk_locn {X1Y0} CONFIG.select_quad {GTY_Quad_227} \
  CONFIG.TL_PF_ENABLE_REG {2} CONFIG.copy_pf0 {false} \
  CONFIG.PF0_DEVICE_ID {5060} CONFIG.PF1_DEVICE_ID {5061} \
  CONFIG.PF0_SUBSYSTEM_ID {000E} CONFIG.PF1_SUBSYSTEM_ID {000E} \
  CONFIG.pf0_class_code_base {12} CONFIG.pf0_class_code_sub {00} CONFIG.pf0_class_code_interface {00} \
  CONFIG.pf1_class_code_base {12} CONFIG.pf1_class_code_sub {00} CONFIG.pf1_class_code_interface {00} \
  CONFIG.PF0_CLASS_CODE {120000} CONFIG.PF1_CLASS_CODE {120000} \
  CONFIG.PF0_INTERRUPT_PIN {NONE} \
  CONFIG.pf0_bar0_enabled {true} CONFIG.pf0_bar0_64bit {true} CONFIG.pf0_bar0_prefetchable {true} \
  CONFIG.pf0_bar0_scale {Megabytes} CONFIG.pf0_bar0_size {32} \
  CONFIG.pf0_msi_enabled {false} \
  CONFIG.pf1_bar0_enabled {true} CONFIG.pf1_bar0_64bit {true} CONFIG.pf1_bar0_prefetchable {true} \
  CONFIG.pf1_bar0_scale {Megabytes} CONFIG.pf1_bar0_size {32} \
  CONFIG.pf1_bar2_enabled {true} CONFIG.pf1_bar2_type {Memory} CONFIG.pf1_bar2_64bit {true} CONFIG.pf1_bar2_prefetchable {true} \
  CONFIG.pf1_bar2_scale {Kilobytes} CONFIG.pf1_bar2_size {128} \
  CONFIG.pf1_msi_enabled {true} \
  CONFIG.ext_pcie_cfg_space_enabled {true} \
  CONFIG.type1_membase_memlimit_enable {Disabled} CONFIG.type1_prefetchable_membase_memlimit {Disabled} \
]
# MSI-X on the user function (PF1). XRT's DMA driver refuses to start without it. The
# table (32 entries) and pending bits live inside the DMA core's register block: BAR 2,
# offsets 0x8000 / 0x8FE0. Sizes go last: the other settings reset them.
set_property -dict [list CONFIG.pf1_msix_enabled {true} CONFIG.MSI_X_OPTIONS {MSI-X_External}] [get_bd_cells pcie]
set_property -dict [list CONFIG.pf0_msix_enabled {false} CONFIG.pf0_msi_enabled {false}] [get_bd_cells pcie]
set_property -dict [list CONFIG.PF1_MSIX_CAP_TABLE_SIZE {01F} CONFIG.PF1_MSIX_CAP_TABLE_BIR {BAR_3:2} CONFIG.PF1_MSIX_CAP_TABLE_OFFSET {00008000} \
  CONFIG.PF1_MSIX_CAP_PBA_BIR {BAR_3:2} CONFIG.PF1_MSIX_CAP_PBA_OFFSET {00008FE0}] [get_bd_cells pcie]
foreach {k v} {pf1_msix_enabled true PF1_MSIX_CAP_TABLE_SIZE 01F PF1_MSIX_CAP_TABLE_BIR BAR_3:2 PF1_MSIX_CAP_TABLE_OFFSET 00008000 PF1_MSIX_CAP_PBA_OFFSET 00008FE0 pf0_msix_enabled false} {
  if {[get_property CONFIG.$k [get_bd_cells pcie]] ne $v} { error "pcie CONFIG.$k is [get_property CONFIG.$k [get_bd_cells pcie]], wanted $v" }
}
net pcie_refclk_ibuf/IBUF_OUT pcie/sys_clk_gt
net pcie_refclk_ibuf/IBUF_DS_ODIV2 pcie/sys_clk
net io_perst_n_00 pcie/sys_reset
inet pcie/pcie4_mgt io_gt_pcie_00

# ---------------------------------------------------------------- DMA core (split, two functions)
cell xilinx.com:ip:xdma:4.1 dma [list \
  CONFIG.mode_selection {Advanced} CONFIG.split_dma {true} \
  CONFIG.pl_link_cap_max_link_width {X4} CONFIG.pl_link_cap_max_link_speed {8.0_GT/s} \
  CONFIG.axi_data_width {128_bit} CONFIG.axisten_freq {250} \
  CONFIG.tl_pf_enable_reg {2} CONFIG.pf_swap {true} \
  CONFIG.axilite_master_en {true} CONFIG.axilite_master_size {32} CONFIG.axilite_master_scale {Megabytes} \
  CONFIG.xdma_num_usr_irq {16} CONFIG.xdma_rnum_chnl {2} CONFIG.xdma_wnum_chnl {2} \
  CONFIG.pf1_msix_enabled {true} \
]
foreach {k v} {pf1_msix_cap_table_size 01F pf1_msix_cap_table_bir BAR_3:2 pf1_msix_cap_table_offset 00008000 pf1_msix_cap_pba_offset 00008FE0} {
  if {[get_property CONFIG.$k [get_bd_cells dma]] ne $v} { error "dma CONFIG.$k is [get_property CONFIG.$k [get_bd_cells dma]], wanted $v" }
}
foreach i {m_axis_cq m_axis_rc s_axis_cc s_axis_rq pcie4_cfg_control pcie4_cfg_fc pcie4_cfg_interrupt pcie4_cfg_mesg_rcvd pcie4_cfg_mesg_tx pcie4_cfg_msi pcie4_cfg_msix_external pcie4_cfg_status} {
  inet pcie/$i dma/$i
}
inet dma/pcie_cfg_mgmt_sd pcie/pcie4_cfg_mgmt
net pcie/user_clk dma/user_clk_sd
net pcie/user_reset dma/user_reset_sd
net pcie/user_lnk_up dma/user_lnk_up_sd
net pcie/phy_rdy_out dma/phy_rdy_out_sd
net io_perst_n_00 dma/sys_rst_n
set CLK_PCIE dma/axi_aclk
set RSTN_PCIE dma/axi_aresetn

# vendor-specific capability on the extended configuration interface
mref pcie_vsec vsec
set_property -dict [list CONFIG.PF0_TABLE 0x01F20000 CONFIG.PF1_TABLE 0x01F10000] [get_bd_cells vsec]
inet pcie/pcie4_cfg_ext vsec/cfg_ext
net pcie/user_clk vsec/clk

# ---------------------------------------------------------------- resets
cell xilinx.com:ip:proc_sys_reset:5.0 psr_ctrl
net $CLK_CTRL psr_ctrl/slowest_sync_clk
net $RSTN_PCIE psr_ctrl/ext_reset_in
net one/dout psr_ctrl/dcm_locked
set RSTN_CTRL psr_ctrl/peripheral_aresetn

# ---------------------------------------------------------------- ports to the dynamic region
foreach {p src} [list blp_s_aclk_ctrl_00 $CLK_CTRL blp_s_aclk_freerun_ref_00 $CLK_FREERUN blp_s_aclk_pcie_00 $CLK_PCIE] {
  create_bd_port -dir O -type clk $p
  net $src $p
}
create_bd_port -dir O -from 0 -to 0 -type rst blp_s_aresetn_ctrl_00
create_bd_port -dir O -from 0 -to 0 -type rst blp_s_aresetn_pcie_00
create_bd_port -dir I -from 6 -to 0 blp_m_data_hbm_temp_00
create_bd_port -dir I -from 6 -to 0 blp_m_data_hbm_temp_01
create_bd_port -dir I -from 0 -to 0 blp_m_data_memory_calib_complete_00
create_bd_port -dir I -from 0 -to 0 blp_m_irq_hbm_cattrip_00
create_bd_port -dir I -from 127 -to 0 blp_m_irq_cu_00
create_bd_port -dir O -from 1 -to 0 blp_s_data_satellite_ctrl_data_00
net io_data_satellite_ctrl_00 blp_s_data_satellite_ctrl_data_00

# ---------------------------------------------------------------- shell registers and isolation
mref shell_regs_mgmt regs_mgmt
mref shell_regs_user regs_user
mref ulp_isolation isolation
net $CLK_CTRL regs_mgmt/aclk isolation/clk_ctrl
net $CLK_PCIE regs_user/aclk isolation/clk_pcie
net $RSTN_CTRL regs_mgmt/aresetn isolation/resetn_ctrl
net $RSTN_PCIE regs_user/aresetn isolation/resetn_pcie
net regs_mgmt/gate_wr isolation/gate_wr
net isolation/gate_rd regs_mgmt/gate_rd
net blp_m_irq_hbm_cattrip_00 isolation/ulp_cattrip
net blp_m_data_memory_calib_complete_00 isolation/ulp_calib_complete
net blp_m_data_hbm_temp_00 isolation/ulp_hbm_temp_0
net blp_m_data_hbm_temp_01 isolation/ulp_hbm_temp_1
net isolation/cattrip_pin io_hbm_cattrip_00 regs_mgmt/cattrip
net isolation/calib_complete regs_mgmt/calib_complete
net isolation/hbm_temp_0 regs_mgmt/hbm_temp_0
net isolation/hbm_temp_1 regs_mgmt/hbm_temp_1
net pcie/user_lnk_up regs_mgmt/link_up
net isolation/ulp_resetn_ctrl blp_s_aresetn_ctrl_00
net isolation/ulp_resetn_pcie blp_s_aresetn_pcie_00

# ---------------------------------------------------------------- management peripherals
cell xilinx.com:ip:axi_hwicap:3.0 hwicap {CONFIG.C_WRITE_FIFO_DEPTH {64} CONFIG.C_READ_FIFO_DEPTH {128} CONFIG.C_ICAP_EXTERNAL {0} CONFIG.C_INCLUDE_STARTUP {0}}
cell xilinx.com:ip:axi_quad_spi:3.2 flash_programmer {CONFIG.C_SPI_MODE {2} CONFIG.C_SPI_MEMORY {2} CONFIG.C_FIFO_DEPTH {256} CONFIG.C_NUM_SS_BITS {1} CONFIG.C_SCK_RATIO {2} CONFIG.C_USE_STARTUP {1} CONFIG.C_USE_STARTUP_INT {1}}
cell xilinx.com:ip:mailbox:2.1 mailbox {CONFIG.C_ASYNC_CLKS {1} CONFIG.C_IMPL_STYLE {0} CONFIG.C_MAILBOX_DEPTH {64}}
net $CLK_CTRL hwicap/s_axi_aclk hwicap/icap_clk flash_programmer/s_axi_aclk flash_programmer/ext_spi_clk mailbox/S0_AXI_ACLK
net $RSTN_CTRL hwicap/s_axi_aresetn flash_programmer/s_axi_aresetn mailbox/S0_AXI_ARESETN
net $CLK_PCIE mailbox/S1_AXI_ACLK
net $RSTN_PCIE mailbox/S1_AXI_ARESETN
if {[llength [get_bd_pins -quiet flash_programmer/eos]]} { net flash_programmer/eos hwicap/eos_in } else { net one/dout hwicap/eos_in }

# ---------------------------------------------------------------- firewalls, fan-out and gates
foreach {n clk rstn} [list mgmt $CLK_CTRL $RSTN_CTRL user $CLK_PCIE $RSTN_PCIE debug $CLK_CTRL $RSTN_CTRL] {
  cell xilinx.com:ip:axi_firewall:1.2 fw_ctrl_$n {CONFIG.PROTOCOL {AXI4LITE} CONFIG.ADDR_WIDTH {32} CONFIG.DATA_WIDTH {32}}
  net $clk fw_ctrl_$n/aclk
  net $rstn fw_ctrl_$n/aresetn
}
proc lite_leg {name src clk rstn dec port} {
  # register slice -> gate -> external port
  cell xilinx.com:ip:axi_register_slice:2.1 rs_$name
  mref axil_gate gate_$name {CONFIG.ADDR_WIDTH {25}}
  inet $src rs_$name/S_AXI
  inet rs_$name/M_AXI gate_$name/s_axi
  net $clk rs_$name/aclk gate_$name/aclk
  net $rstn rs_$name/aresetn
  net $dec gate_$name/decouple
  make_bd_intf_pins_external -name $port [get_bd_intf_pins gate_$name/m_axi]
}
foreach n {mgmt user} clk [list $CLK_CTRL $CLK_PCIE] rstn [list $RSTN_CTRL $RSTN_PCIE] dec {isolation/decouple_ctrl isolation/decouple_pcie} {
  cell xilinx.com:ip:axi_crossbar:2.1 xbar_$n {CONFIG.NUM_MI {2} CONFIG.PROTOCOL {AXI4LITE}}
  net $clk xbar_$n/aclk
  net $rstn xbar_$n/aresetn
  inet fw_ctrl_$n/M_AXI xbar_$n/S00_AXI
  set U [string toupper $n]
  lite_leg ${n}0 xbar_$n/M00_AXI $clk $rstn $dec BLP_S_AXI_CTRL_${U}_00
  lite_leg ${n}1 xbar_$n/M01_AXI $clk $rstn $dec BLP_S_AXI_CTRL_${U}_01
}
lite_leg debug fw_ctrl_debug/M_AXI $CLK_CTRL $RSTN_CTRL isolation/decouple_ctrl BLP_S_AXI_CTRL_USER_DEBUG_00

# ---------------------------------------------------------------- AXI4-Lite distribution
cell xilinx.com:ip:axi_interconnect:2.1 ic_lite {CONFIG.NUM_SI {1} CONFIG.NUM_MI {5}}
cell xilinx.com:ip:axi_interconnect:2.1 ic_mgmt {CONFIG.NUM_SI {1} CONFIG.NUM_MI {9}}
# The DMA core forwards both functions' register BARs here with raw PCIe addresses;
# pf_route turns that into "user at 0, management at 32 MB" using the function sideband.
mref axil_pf_route pf_route
set_property -dict [list CONFIG.FN_LSB $PF_ROUTE_FN_LSB CONFIG.MGMT_FN 0] [get_bd_cells pf_route]
inet dma/M_AXI_LITE pf_route/s_axi
# fully registered stage between the DMA core and the control interconnect
cell xilinx.com:ip:axi_register_slice:2.1 rs_lite {CONFIG.REG_AW {1} CONFIG.REG_AR {1} CONFIG.REG_W {1} CONFIG.REG_R {1} CONFIG.REG_B {1}}
inet pf_route/m_axi rs_lite/S_AXI
inet rs_lite/M_AXI ic_lite/S00_AXI
net $CLK_PCIE pf_route/aclk rs_lite/aclk
net $RSTN_PCIE pf_route/aresetn rs_lite/aresetn
net $CLK_PCIE ic_lite/ACLK ic_lite/S00_ACLK ic_lite/M00_ACLK ic_lite/M01_ACLK ic_lite/M02_ACLK
net $RSTN_PCIE ic_lite/ARESETN ic_lite/S00_ARESETN ic_lite/M00_ARESETN ic_lite/M01_ARESETN ic_lite/M02_ARESETN
net $CLK_CTRL ic_lite/M03_ACLK ic_lite/M04_ACLK
net $RSTN_CTRL ic_lite/M03_ARESETN ic_lite/M04_ARESETN
inet ic_lite/M00_AXI fw_ctrl_user/S_AXI
inet ic_lite/M01_AXI mailbox/S1_AXI
inet ic_lite/M02_AXI regs_user/s_axi
inet ic_lite/M03_AXI fw_ctrl_debug/S_AXI
inet ic_lite/M04_AXI ic_mgmt/S00_AXI
set ctrl_m {0 1 3 5 6 7 8}
net $CLK_CTRL ic_mgmt/ACLK ic_mgmt/S00_ACLK
net $RSTN_CTRL ic_mgmt/ARESETN ic_mgmt/S00_ARESETN
foreach i $ctrl_m { net $CLK_CTRL ic_mgmt/M0${i}_ACLK; net $RSTN_CTRL ic_mgmt/M0${i}_ARESETN }
foreach i {2 4} { net $CLK_PCIE ic_mgmt/M0${i}_ACLK; net $RSTN_PCIE ic_mgmt/M0${i}_ARESETN }
inet ic_mgmt/M00_AXI fw_ctrl_mgmt/S_AXI
inet ic_mgmt/M01_AXI fw_ctrl_mgmt/S_AXI_CTL
inet ic_mgmt/M02_AXI fw_ctrl_user/S_AXI_CTL
inet ic_mgmt/M03_AXI fw_ctrl_debug/S_AXI_CTL
inet ic_mgmt/M05_AXI hwicap/S_AXI_LITE
inet ic_mgmt/M06_AXI flash_programmer/AXI_LITE
inet ic_mgmt/M07_AXI mailbox/S0_AXI
inet ic_mgmt/M08_AXI regs_mgmt/s_axi

# ---------------------------------------------------------------- DMA data path into the dynamic region
cell xilinx.com:ip:axi_firewall:1.2 fw_data_h2c
cell xilinx.com:ip:axi_dwidth_converter:2.1 dwc_h2c {CONFIG.SI_DATA_WIDTH {128} CONFIG.MI_DATA_WIDTH {512} CONFIG.PACKING_LEVEL {2}}
cell xilinx.com:ip:axi_register_slice:2.1 rs_h2c
mref axi4_gate_to_ulp gate_h2c {CONFIG.ID_WIDTH {4} CONFIG.ADDR_WIDTH {39} CONFIG.DATA_WIDTH {512}}
inet dma/M_AXI fw_data_h2c/S_AXI
inet fw_data_h2c/M_AXI dwc_h2c/S_AXI
inet dwc_h2c/M_AXI rs_h2c/S_AXI
inet rs_h2c/M_AXI gate_h2c/s_axi
inet ic_mgmt/M04_AXI fw_data_h2c/S_AXI_CTL
net $CLK_PCIE fw_data_h2c/aclk dwc_h2c/s_axi_aclk rs_h2c/aclk gate_h2c/aclk
net $RSTN_PCIE fw_data_h2c/aresetn dwc_h2c/s_axi_aresetn rs_h2c/aresetn
net isolation/decouple_pcie gate_h2c/decouple
make_bd_intf_pins_external -name BLP_S_AXI_DATA_H2C_00 [get_bd_intf_pins gate_h2c/m_axi]

# host-memory port of the dynamic region: gated, then terminated with an error responder
mref axi4_gate_from_ulp gate_c2h {CONFIG.ID_WIDTH {2} CONFIG.ADDR_WIDTH {39} CONFIG.DATA_WIDTH {512}}
mref axi_err_slave c2h_term {CONFIG.ID_WIDTH {2} CONFIG.ADDR_WIDTH {39} CONFIG.DATA_WIDTH {512}}
make_bd_intf_pins_external -name BLP_M_AXI_DATA_C2H_00 [get_bd_intf_pins gate_c2h/s_axi]
# Registers on every channel right behind the gate: the dynamic region drives this
# port from logic that can sit far from the static region, at 250 MHz.
cell xilinx.com:ip:axi_register_slice:2.1 rs_c2h
inet gate_c2h/m_axi rs_c2h/S_AXI
inet rs_c2h/M_AXI c2h_term/s_axi
net $CLK_PCIE gate_c2h/aclk rs_c2h/aclk c2h_term/aclk
net $RSTN_PCIE rs_c2h/aresetn c2h_term/aresetn
net isolation/decouple_pcie gate_c2h/decouple

# interrupts from the DMA core's user-interrupt inputs are unused in this version
cell xilinx.com:ip:xlconstant:1.1 irq_zero {CONFIG.CONST_VAL {0} CONFIG.CONST_WIDTH {16}}
net irq_zero/dout dma/usr_irq_req

# clock association for external interfaces
set_property CONFIG.ASSOCIATED_BUSIF {BLP_S_AXI_CTRL_MGMT_00:BLP_S_AXI_CTRL_MGMT_01:BLP_S_AXI_CTRL_USER_DEBUG_00} [get_bd_ports blp_s_aclk_ctrl_00]
set_property CONFIG.ASSOCIATED_BUSIF {BLP_S_AXI_CTRL_USER_00:BLP_S_AXI_CTRL_USER_01:BLP_S_AXI_DATA_H2C_00:BLP_M_AXI_DATA_C2H_00} [get_bd_ports blp_s_aclk_pcie_00]

# ---------------------------------------------------------------- addresses
proc amap {space seg offset range} {
  assign_bd_address -force -offset $offset -range $range -target_address_space [get_bd_addr_spaces $space] [get_bd_addr_segs $seg]
}
set K4 0x1000; set K64 0x10000; set M2 0x200000; set M4 0x400000; set M8 0x800000; set M32 0x2000000; set G512 0x8000000000
# user function
amap dma/M_AXI_LITE pf_route/s_axi/reg0 0 0x100000000
amap pf_route/m_axi gate_debug/s_axi/reg0        [expr {$USER_BASE + 0x1200000}] $M2
amap pf_route/m_axi gate_user0/s_axi/reg0        [expr {$USER_BASE + 0x1400000}] $M4
amap pf_route/m_axi gate_user1/s_axi/reg0        [expr {$USER_BASE + 0x1800000}] $M4
amap pf_route/m_axi mailbox/S1_AXI/Reg           [expr {$USER_BASE + 0x1F00000}] $K4
amap pf_route/m_axi regs_user/s_axi/reg0         [expr {$USER_BASE + 0x1F10000}] $K64
# management function
amap pf_route/m_axi fw_ctrl_mgmt/S_AXI_CTL/Control  [expr {$MGMT_BASE + 0x0002000}] $K4
amap pf_route/m_axi fw_ctrl_user/S_AXI_CTL/Control  [expr {$MGMT_BASE + 0x0003000}] $K4
amap pf_route/m_axi fw_ctrl_debug/S_AXI_CTL/Control [expr {$MGMT_BASE + 0x0004000}] $K4
amap pf_route/m_axi fw_data_h2c/S_AXI_CTL/Control   [expr {$MGMT_BASE + 0x0005000}] $K4
amap pf_route/m_axi gate_mgmt0/s_axi/reg0        [expr {$MGMT_BASE + 0x0800000}] $M8
amap pf_route/m_axi gate_mgmt1/s_axi/reg0        [expr {$MGMT_BASE + 0x1000000}] $M2
amap pf_route/m_axi hwicap/S_AXI_LITE/Reg        [expr {$MGMT_BASE + 0x1E88000}] $K4
amap pf_route/m_axi flash_programmer/AXI_LITE/Reg [expr {$MGMT_BASE + 0x1F06000}] $K4
amap pf_route/m_axi mailbox/S0_AXI/Reg           [expr {$MGMT_BASE + 0x1F10000}] $K4
amap pf_route/m_axi regs_mgmt/s_axi/reg0         [expr {$MGMT_BASE + 0x1F20000}] $K64
# data
amap dma/M_AXI gate_h2c/s_axi/reg0 0 $G512
amap gate_h2c/m_axi BLP_S_AXI_DATA_H2C_00/Reg 0 $G512
amap BLP_M_AXI_DATA_C2H_00 gate_c2h/s_axi/reg0 0 $G512
amap gate_c2h/m_axi c2h_term/s_axi/reg0 0 $G512
foreach {g p} {gate_mgmt0 BLP_S_AXI_CTRL_MGMT_00 gate_mgmt1 BLP_S_AXI_CTRL_MGMT_01 gate_user0 BLP_S_AXI_CTRL_USER_00 gate_user1 BLP_S_AXI_CTRL_USER_01 gate_debug BLP_S_AXI_CTRL_USER_DEBUG_00} {
  amap $g/m_axi $p/Reg 0 $M32
}
