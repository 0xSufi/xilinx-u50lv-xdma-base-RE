# Pin and clock constraints of the static region. Pin locations are the ones AMD's
# U50 shell uses for the same nets (the U50 and U50LV share one board design).
set_property PACKAGE_PIN AF9 [get_ports {io_clk_pcie_00_clk_p[0]}]
set_property PACKAGE_PIN AF8 [get_ports {io_clk_pcie_00_clk_n[0]}]
create_clock -period 10.000 -name io_clk_pcie_00 [get_ports {io_clk_pcie_00_clk_p[0]}]

set_property PACKAGE_PIN G17 [get_ports {io_clk_freerun_00_clk_p[0]}]
set_property PACKAGE_PIN G16 [get_ports {io_clk_freerun_00_clk_n[0]}]
set_property IOSTANDARD LVDS [get_ports {io_clk_freerun_00_clk_p[0] io_clk_freerun_00_clk_n[0]}]
set_property DQS_BIAS TRUE   [get_ports {io_clk_freerun_00_clk_p[0] io_clk_freerun_00_clk_n[0]}]
create_clock -period 10.000 -name io_clk_freerun_00 [get_ports {io_clk_freerun_00_clk_p[0]}]

set_property -dict {PACKAGE_PIN AW27 IOSTANDARD LVCMOS18} [get_ports io_perst_n_00]
set_false_path -from [get_ports io_perst_n_00]

# HBM catastrophic-temperature output to the satellite controller
set_property -dict {PACKAGE_PIN J18 IOSTANDARD LVCMOS18 DRIVE 8} [get_ports io_hbm_cattrip_00]
set_false_path -to [get_ports io_hbm_cattrip_00]

set_property -dict {PACKAGE_PIN C16 IOSTANDARD LVCMOS18} [get_ports {io_data_satellite_ctrl_00[0]}]
set_property -dict {PACKAGE_PIN C17 IOSTANDARD LVCMOS18} [get_ports {io_data_satellite_ctrl_00[1]}]
set_false_path -from [get_ports {io_data_satellite_ctrl_00[*]}]

# PCIe lanes 0-3 (GTY quad 227)
set_property PACKAGE_PIN AL2 [get_ports {io_gt_pcie_00_rxp[0]}]
set_property PACKAGE_PIN AM4 [get_ports {io_gt_pcie_00_rxp[1]}]
set_property PACKAGE_PIN AK4 [get_ports {io_gt_pcie_00_rxp[2]}]
set_property PACKAGE_PIN AN2 [get_ports {io_gt_pcie_00_rxp[3]}]
set_property PACKAGE_PIN Y5  [get_ports {io_gt_pcie_00_txp[0]}]
set_property PACKAGE_PIN AA7 [get_ports {io_gt_pcie_00_txp[1]}]
set_property PACKAGE_PIN AB5 [get_ports {io_gt_pcie_00_txp[2]}]
set_property PACKAGE_PIN AC7 [get_ports {io_gt_pcie_00_txp[3]}]

# The control-clock domain and the PCIe user-clock domain only meet through
# asynchronous FIFOs and synchronisers.
set_clock_groups -asynchronous -group [get_clocks -include_generated_clocks io_clk_freerun_00] -group [get_clocks -include_generated_clocks io_clk_pcie_00]

# Configuration
set_property CONFIG_VOLTAGE 1.8 [current_design]
set_property CONFIG_MODE SPIx4 [current_design]
set_property BITSTREAM.CONFIG.CONFIGFALLBACK Enable [current_design]
set_property BITSTREAM.GENERAL.COMPRESS TRUE [current_design]
set_property BITSTREAM.CONFIG.SPI_BUSWIDTH 4 [current_design]
set_property BITSTREAM.CONFIG.CONFIGRATE 63.8 [current_design]
set_property BITSTREAM.CONFIG.EXTMASTERCCLK_EN disable [current_design]
set_property BITSTREAM.CONFIG.SPI_FALL_EDGE YES [current_design]
set_property BITSTREAM.CONFIG.UNUSEDPIN Pullup [current_design]
set_property BITSTREAM.CONFIG.SPI_32BIT_ADDR Yes [current_design]
