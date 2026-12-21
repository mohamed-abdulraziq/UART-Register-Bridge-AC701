# wave_top.do - waveform configuration for uart_register_bridge_tb.

add wave -noupdate -divider {Board pins}
add wave -noupdate /uart_register_bridge_tb/sys_clk_p
add wave -noupdate /uart_register_bridge_tb/cpu_reset
add wave -noupdate /uart_register_bridge_tb/uart_rx
add wave -noupdate /uart_register_bridge_tb/uart_tx
add wave -noupdate -radix binary /uart_register_bridge_tb/led
add wave -noupdate -radix hex    /uart_register_bridge_tb/lcd_data
add wave -noupdate /uart_register_bridge_tb/lcd_rs
add wave -noupdate /uart_register_bridge_tb/lcd_rw
add wave -noupdate /uart_register_bridge_tb/lcd_en

add wave -noupdate -divider {Clocks and resets}
add wave -noupdate /uart_register_bridge_tb/dut/pll_locked
add wave -noupdate /uart_register_bridge_tb/dut/clk_a
add wave -noupdate /uart_register_bridge_tb/dut/clk_b
add wave -noupdate /uart_register_bridge_tb/dut/rst_a_n
add wave -noupdate /uart_register_bridge_tb/dut/rst_b_n

add wave -noupdate -divider {UART RX / FIFO a2b}
add wave -noupdate -radix hex    /uart_register_bridge_tb/dut/rx_data
add wave -noupdate /uart_register_bridge_tb/dut/rx_valid
add wave -noupdate /uart_register_bridge_tb/dut/rx_stop_err
add wave -noupdate /uart_register_bridge_tb/dut/rx_start_err
add wave -noupdate /uart_register_bridge_tb/dut/rx_frame_done
add wave -noupdate /uart_register_bridge_tb/dut/a2b_full
add wave -noupdate /uart_register_bridge_tb/dut/a2b_empty
add wave -noupdate /uart_register_bridge_tb/dut/a2b_rd_en
add wave -noupdate -radix hex    /uart_register_bridge_tb/dut/a2b_rdata

add wave -noupdate -divider {Parser and register file}
add wave -noupdate -radix binary /uart_register_bridge_tb/dut/u_parser/state
add wave -noupdate -radix hex    /uart_register_bridge_tb/dut/u_parser/addr_latch
add wave -noupdate -radix hex    /uart_register_bridge_tb/dut/u_parser/data_latch
add wave -noupdate /uart_register_bridge_tb/dut/reg_wr_en
add wave -noupdate -radix hex    /uart_register_bridge_tb/dut/reg_addr
add wave -noupdate -radix hex    /uart_register_bridge_tb/dut/reg_wdata
add wave -noupdate -radix hex    /uart_register_bridge_tb/dut/reg_raddr
add wave -noupdate -radix hex    /uart_register_bridge_tb/dut/reg_rdata
add wave -noupdate -radix hex    /uart_register_bridge_tb/dut/led_reg

add wave -noupdate -divider {LCD driver}
add wave -noupdate -radix binary /uart_register_bridge_tb/dut/u_lcd/state
add wave -noupdate -radix unsigned /uart_register_bridge_tb/dut/u_lcd/cnt
add wave -noupdate /uart_register_bridge_tb/dut/lcd_start
add wave -noupdate /uart_register_bridge_tb/dut/lcd_busy
add wave -noupdate /uart_register_bridge_tb/dut/lcd_rs
add wave -noupdate -radix hex    /uart_register_bridge_tb/dut/lcd_data
add wave -noupdate /uart_register_bridge_tb/dut/lcd_en

add wave -noupdate -divider {FIFO b2a / UART TX}
add wave -noupdate /uart_register_bridge_tb/dut/b2a_full
add wave -noupdate /uart_register_bridge_tb/dut/b2a_empty
add wave -noupdate /uart_register_bridge_tb/dut/tx_valid
add wave -noupdate /uart_register_bridge_tb/dut/tx_busy
add wave -noupdate -radix hex    /uart_register_bridge_tb/dut/b2a_rdata
add wave -noupdate -radix binary /uart_register_bridge_tb/dut/u_uart_tx/u_fsm/state

add wave -noupdate -divider {Testbench scoreboard}
add wave -noupdate -radix unsigned /uart_register_bridge_tb/checks
add wave -noupdate -radix unsigned /uart_register_bridge_tb/errors
add wave -noupdate -radix unsigned /uart_register_bridge_tb/cnt_rx_good
add wave -noupdate -radix unsigned /uart_register_bridge_tb/cnt_a2b_wr
add wave -noupdate -radix unsigned /uart_register_bridge_tb/cnt_a2b_rd
add wave -noupdate -radix unsigned /uart_register_bridge_tb/cnt_b2a_wr
add wave -noupdate -radix unsigned /uart_register_bridge_tb/cnt_b2a_rd
add wave -noupdate -radix unsigned /uart_register_bridge_tb/cnt_lcd_start
add wave -noupdate -radix unsigned /uart_register_bridge_tb/cnt_lcd_drop
add wave -noupdate -radix unsigned /uart_register_bridge_tb/lcd_mon_nibbles
add wave -noupdate -radix unsigned /uart_register_bridge_tb/tx_frames

configure wave -namecolwidth 280
configure wave -valuecolwidth 90
configure wave -timelineunits us
update
