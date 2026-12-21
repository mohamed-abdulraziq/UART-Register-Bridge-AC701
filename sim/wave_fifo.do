# wave_fifo.do - waveform configuration for async_fifo_tb.

add wave -noupdate -divider {Clocks and resets}
add wave -noupdate /async_fifo_tb/w_clk
add wave -noupdate /async_fifo_tb/r_clk
add wave -noupdate /async_fifo_tb/w_rst_n
add wave -noupdate /async_fifo_tb/r_rst_n

add wave -noupdate -divider {Write side (100 MHz, clk_a)}
add wave -noupdate /async_fifo_tb/w_inc
add wave -noupdate -radix hex /async_fifo_tb/w_data
add wave -noupdate /async_fifo_tb/w_full
add wave -noupdate -radix unsigned /async_fifo_tb/dut/w_addr
add wave -noupdate -radix binary /async_fifo_tb/dut/w_ptr_gray
add wave -noupdate -radix binary /async_fifo_tb/dut/r_ptr_gray_sync
add wave -noupdate /async_fifo_tb/dut/w_en

add wave -noupdate -divider {Read side (70 MHz, clk_b)}
add wave -noupdate /async_fifo_tb/rd_enable
add wave -noupdate /async_fifo_tb/r_inc
add wave -noupdate -radix hex /async_fifo_tb/r_data
add wave -noupdate /async_fifo_tb/r_empty
add wave -noupdate -radix unsigned /async_fifo_tb/dut/r_addr
add wave -noupdate -radix binary /async_fifo_tb/dut/r_ptr_gray
add wave -noupdate -radix binary /async_fifo_tb/dut/w_ptr_gray_sync

add wave -noupdate -divider {Scoreboard}
add wave -noupdate -radix unsigned /async_fifo_tb/w_count
add wave -noupdate -radix unsigned /async_fifo_tb/r_count
add wave -noupdate -radix unsigned /async_fifo_tb/max_occ
add wave -noupdate -radix unsigned /async_fifo_tb/errors

configure wave -namecolwidth 250
configure wave -valuecolwidth 90
configure wave -timelineunits us
update
