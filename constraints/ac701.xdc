## AC701 (xc7a200tfbg676-2) constraints for uart_register_bridge
## Clocking: 200 MHz LVDS (R3/P3) -> clk_wiz_0 (instance u_clk_wiz) -> clk_a 100 MHz, clk_b 70 MHz

# Configuration bank voltage (QSPI / JTAG)
set_property CFGBVS VCCO [current_design]
set_property CONFIG_VOLTAGE 3.3 [current_design]

# 200 MHz differential system clock (SiT9102, 100 ohm terminated on board)
set_property PACKAGE_PIN R3 [get_ports sys_clk_p]
set_property IOSTANDARD LVDS_25 [get_ports sys_clk_p]
set_property PACKAGE_PIN P3 [get_ports sys_clk_n]
set_property IOSTANDARD LVDS_25 [get_ports sys_clk_n]
create_clock -period 5.000 -name sys_clk [get_ports sys_clk_p]
set_input_jitter [get_clocks sys_clk] 0.050

# CPU_RESET pushbutton SW8 (active high, bank 15)
set_property PACKAGE_PIN U4 [get_ports cpu_reset]
set_property IOSTANDARD LVCMOS15 [get_ports cpu_reset]

# CP2103 USB-UART bridge (bank 13, 1.8 V)
set_property PACKAGE_PIN T19 [get_ports uart_rx]
set_property IOSTANDARD LVCMOS18 [get_ports uart_rx]
set_property PACKAGE_PIN U19 [get_ports uart_tx]
set_property IOSTANDARD LVCMOS18 [get_ports uart_tx]

# User LEDs DS2..DS5 (active high, bank 14)
set_property PACKAGE_PIN M26 [get_ports {led[0]}]
set_property IOSTANDARD LVCMOS33 [get_ports {led[0]}]
set_property PACKAGE_PIN T24 [get_ports {led[1]}]
set_property IOSTANDARD LVCMOS33 [get_ports {led[1]}]
set_property PACKAGE_PIN T25 [get_ports {led[2]}]
set_property IOSTANDARD LVCMOS33 [get_ports {led[2]}]
set_property PACKAGE_PIN R26 [get_ports {led[3]}]
set_property IOSTANDARD LVCMOS33 [get_ports {led[3]}]

# 16x2 LCD, 4-bit mode, lcd_data = {DB7, DB6, DB5, DB4} (bank 14)
set_property PACKAGE_PIN L22 [get_ports {lcd_data[3]}]
set_property IOSTANDARD LVCMOS33 [get_ports {lcd_data[3]}]
set_property PACKAGE_PIN M25 [get_ports {lcd_data[2]}]
set_property IOSTANDARD LVCMOS33 [get_ports {lcd_data[2]}]
set_property PACKAGE_PIN M24 [get_ports {lcd_data[1]}]
set_property IOSTANDARD LVCMOS33 [get_ports {lcd_data[1]}]
set_property PACKAGE_PIN L25 [get_ports {lcd_data[0]}]
set_property IOSTANDARD LVCMOS33 [get_ports {lcd_data[0]}]
set_property PACKAGE_PIN L23 [get_ports lcd_rs]
set_property IOSTANDARD LVCMOS33 [get_ports lcd_rs]
set_property PACKAGE_PIN L24 [get_ports lcd_rw]
set_property IOSTANDARD LVCMOS33 [get_ports lcd_rw]
set_property PACKAGE_PIN L20 [get_ports lcd_en]
set_property IOSTANDARD LVCMOS33 [get_ports lcd_en]

# MMCM-generated clocks: clk_a (CLKOUT0 = 100 MHz), clk_b (CLKOUT1 = 70 MHz)
# u_clk_wiz instantiates clk_wiz_0; its MMCM primitive is inst/mmcm_adv_inst.
set_clock_groups -asynchronous \
    -group [get_clocks -of_objects [get_pins u_clk_wiz/inst/mmcm_adv_inst/CLKOUT0]] \
    -group [get_clocks -of_objects [get_pins u_clk_wiz/inst/mmcm_adv_inst/CLKOUT1]]

# Asynchronous board inputs (CPU_RESET and UART RX go through reset/2FF synchronizers)
set_false_path -from [get_ports cpu_reset]
set_false_path -from [get_ports uart_rx]

# Slow board outputs: uart_tx is launched from clk_a, LEDs/LCD from clk_b
set_output_delay -clock [get_clocks -of_objects [get_pins u_clk_wiz/inst/mmcm_adv_inst/CLKOUT0]] \
    -max 0.500 [get_ports uart_tx]
set_output_delay -clock [get_clocks -of_objects [get_pins u_clk_wiz/inst/mmcm_adv_inst/CLKOUT0]] \
    -min -0.500 [get_ports uart_tx]
set_output_delay -clock [get_clocks -of_objects [get_pins u_clk_wiz/inst/mmcm_adv_inst/CLKOUT1]] \
    -max 2.000 \
    [get_ports {led[0] led[1] led[2] led[3] lcd_data[0] lcd_data[1] lcd_data[2] lcd_data[3] lcd_rs lcd_rw lcd_en}]
set_output_delay -clock [get_clocks -of_objects [get_pins u_clk_wiz/inst/mmcm_adv_inst/CLKOUT1]] \
    -min -0.500 \
    [get_ports {led[0] led[1] led[2] led[3] lcd_data[0] lcd_data[1] lcd_data[2] lcd_data[3] lcd_rs lcd_rw lcd_en}]
