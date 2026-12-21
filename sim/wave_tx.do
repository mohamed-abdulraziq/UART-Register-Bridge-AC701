# wave_tx.do - waveform configuration for uart_tx_tb.

add wave -noupdate -divider {Clock and reset}
add wave -noupdate /uart_tx_tb/clk
add wave -noupdate /uart_tx_tb/rst_n

add wave -noupdate -divider {Configuration and input}
add wave -noupdate /uart_tx_tb/par_en
add wave -noupdate /uart_tx_tb/par_typ
add wave -noupdate -radix hex /uart_tx_tb/p_data
add wave -noupdate /uart_tx_tb/data_valid

add wave -noupdate -divider {Outputs}
add wave -noupdate /uart_tx_tb/tx_out
add wave -noupdate /uart_tx_tb/busy

add wave -noupdate -divider {FSM and baud timing}
add wave -noupdate -radix binary /uart_tx_tb/dut/u_fsm/state
add wave -noupdate -radix unsigned /uart_tx_tb/dut/u_fsm/baud_cnt
add wave -noupdate /uart_tx_tb/dut/u_fsm/bit_tick
add wave -noupdate /uart_tx_tb/dut/u_fsm/ser_en
add wave -noupdate /uart_tx_tb/dut/u_fsm/ser_done
add wave -noupdate -radix binary /uart_tx_tb/dut/u_fsm/mux_sel

add wave -noupdate -divider {Datapath}
add wave -noupdate -radix hex /uart_tx_tb/dut/u_serializer/shift_reg
add wave -noupdate -radix unsigned /uart_tx_tb/dut/u_serializer/bit_count
add wave -noupdate /uart_tx_tb/dut/u_serializer/ser_data
add wave -noupdate /uart_tx_tb/dut/u_parity/par_bit

configure wave -namecolwidth 250
configure wave -valuecolwidth 90
configure wave -timelineunits us
update
