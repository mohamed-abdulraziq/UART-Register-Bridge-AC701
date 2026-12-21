# wave_parser.do - waveform configuration for cmd_parser_tb.

add wave -noupdate -divider {Clock and reset}
add wave -noupdate /cmd_parser_tb/clk
add wave -noupdate /cmd_parser_tb/rst_n

add wave -noupdate -divider {FIFO a2b (rx stream)}
add wave -noupdate -radix hex    /cmd_parser_tb/rx_data
add wave -noupdate               /cmd_parser_tb/rx_empty
add wave -noupdate               /cmd_parser_tb/rx_rd_en

add wave -noupdate -divider {Parser FSM}
add wave -noupdate -radix binary /cmd_parser_tb/dut/state
add wave -noupdate -radix binary /cmd_parser_tb/dut/next_state
add wave -noupdate -radix hex    /cmd_parser_tb/dut/addr_latch
add wave -noupdate -radix hex    /cmd_parser_tb/dut/data_latch

add wave -noupdate -divider {Register file interface}
add wave -noupdate               /cmd_parser_tb/reg_wr_en
add wave -noupdate -radix hex    /cmd_parser_tb/reg_addr
add wave -noupdate -radix hex    /cmd_parser_tb/reg_wdata
add wave -noupdate -radix hex    /cmd_parser_tb/reg_raddr
add wave -noupdate -radix hex    /cmd_parser_tb/reg_rdata

add wave -noupdate -divider {Response to fifo b2a}
add wave -noupdate               /cmd_parser_tb/resp_full
add wave -noupdate               /cmd_parser_tb/resp_wr_en
add wave -noupdate -radix hex    /cmd_parser_tb/resp_data

add wave -noupdate -divider {Scoreboard}
add wave -noupdate -radix unsigned /cmd_parser_tb/wr_pulses
add wave -noupdate -radix unsigned /cmd_parser_tb/errors

configure wave -namecolwidth 250
configure wave -valuecolwidth 90
configure wave -timelineunits us
update
