# wave_rx.do - waveform configuration for uart_rx_tb (modular RX).

add wave -noupdate -divider {Clock and reset}
add wave -noupdate /uart_rx_tb/clk
add wave -noupdate /uart_rx_tb/rst_n

add wave -noupdate -divider {Configuration and input}
add wave -noupdate /uart_rx_tb/par_en
add wave -noupdate /uart_rx_tb/par_typ
add wave -noupdate /uart_rx_tb/rx_in

add wave -noupdate -divider {Outputs}
add wave -noupdate -radix hex /uart_rx_tb/p_data
add wave -noupdate /uart_rx_tb/data_valid
add wave -noupdate /uart_rx_tb/parity_error
add wave -noupdate /uart_rx_tb/stop_error
add wave -noupdate /uart_rx_tb/start_error

add wave -noupdate -divider {Synchronizer and oversampling}
add wave -noupdate /uart_rx_tb/dut/rx_meta
add wave -noupdate /uart_rx_tb/dut/rx_sync
add wave -noupdate -radix unsigned /uart_rx_tb/dut/phase_acc
add wave -noupdate /uart_rx_tb/dut/sample_tick

add wave -noupdate -divider {RX FSM}
add wave -noupdate -radix binary /uart_rx_tb/dut/u_rx_fsm/state
add wave -noupdate /uart_rx_tb/dut/u_rx_fsm/rx_prev
add wave -noupdate /uart_rx_tb/dut/u_rx_fsm/cnt_clr
add wave -noupdate /uart_rx_tb/dut/u_rx_fsm/cnt_data
add wave -noupdate /uart_rx_tb/dut/u_rx_fsm/deser_en
add wave -noupdate /uart_rx_tb/dut/u_rx_fsm/start_val
add wave -noupdate /uart_rx_tb/dut/u_rx_fsm/stop_val
add wave -noupdate /uart_rx_tb/dut/u_rx_fsm/par_val
add wave -noupdate /uart_rx_tb/dut/u_rx_fsm/par_calc
add wave -noupdate /uart_rx_tb/dut/u_rx_fsm/par_bad

add wave -noupdate -divider {Oversampling counter}
add wave -noupdate -radix unsigned /uart_rx_tb/dut/u_counter/edge_cnt
add wave -noupdate -radix unsigned /uart_rx_tb/dut/u_counter/bit_cnt

add wave -noupdate -divider {Majority sampler}
add wave -noupdate /uart_rx_tb/dut/u_sampler/samp
add wave -noupdate /uart_rx_tb/dut/u_sampler/sampl_bit
add wave -noupdate /uart_rx_tb/dut/u_sampler/valid_bit

add wave -noupdate -divider {Deserializer}
add wave -noupdate -radix hex /uart_rx_tb/dut/u_deser/shift_reg
add wave -noupdate -radix hex /uart_rx_tb/dut/u_deser/P_data

configure wave -namecolwidth 250
configure wave -valuecolwidth 90
configure wave -timelineunits us
update
