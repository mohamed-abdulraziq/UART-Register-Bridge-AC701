# wave_regfile.do - waveform configuration for reg_file_tb.

add wave -noupdate -divider {Clock and reset}
add wave -noupdate /reg_file_tb/clk
add wave -noupdate /reg_file_tb/rst_n

add wave -noupdate -divider {Write port}
add wave -noupdate /reg_file_tb/w_en
add wave -noupdate -radix unsigned /reg_file_tb/w_addr
add wave -noupdate -radix hex /reg_file_tb/w_data

add wave -noupdate -divider {Read port}
add wave -noupdate -radix unsigned /reg_file_tb/r_addr
add wave -noupdate -radix hex /reg_file_tb/r_data
add wave -noupdate -radix hex /reg_file_tb/model

add wave -noupdate -divider {Scoreboard}
add wave -noupdate -radix unsigned /reg_file_tb/writes
add wave -noupdate -radix unsigned /reg_file_tb/errors

configure wave -namecolwidth 250
configure wave -valuecolwidth 90
configure wave -timelineunits ns
update
