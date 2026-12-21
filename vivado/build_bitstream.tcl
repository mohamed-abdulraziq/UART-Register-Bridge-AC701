# build_bitstream.tcl - complete Vivado 2018.2 flow for the AC701 UART bridge.
#
# Run through run_build.bat (or: vivado -mode batch -source build_bitstream.tcl).
# Generates: vivado/project/ (Vivado project), vivado/reports/*.rpt,
#            vivado/out/uart_register_bridge.bit.

set SCRIPT_DIR [file normalize [file dirname [info script]]]
set ROOT_DIR   [file normalize [file join $SCRIPT_DIR ..]]

set PROJ_DIR   [file join $SCRIPT_DIR project]
set REPORT_DIR [file join $SCRIPT_DIR reports]
set OUT_DIR    [file join $SCRIPT_DIR out]

file mkdir $REPORT_DIR
file mkdir $OUT_DIR

# Start from a clean generated project directory.
if {[file exists $PROJ_DIR]} {
    file delete -force $PROJ_DIR
}

puts "ROOT_DIR   = $ROOT_DIR"
puts "PROJ_DIR   = $PROJ_DIR"
puts "REPORT_DIR = $REPORT_DIR"

# ------------------------------------------------------------------------------
# Project and sources
# ------------------------------------------------------------------------------
create_project uart_register_bridge $PROJ_DIR -part xc7a200tfbg676-2 -force

set ip_xci [file join $SCRIPT_DIR ip clk_wiz_0 clk_wiz_0.xci]
if {![file exists $ip_xci]} {
    error "Missing IP file: $ip_xci"
}

set rtl_files [list \
    [file join $ROOT_DIR UART_tx uart_tx.sv] \
    [file join $ROOT_DIR UART_tx tx_fsm.sv] \
    [file join $ROOT_DIR UART_tx serializer.sv] \
    [file join $ROOT_DIR UART_tx parity_calc.sv] \
    [file join $ROOT_DIR UART_tx tx_mux_out.sv] \
    [file join $ROOT_DIR 2FF_sync in_sync.sv] \
    [file join $ROOT_DIR rst_sync Reset_Sync.sv] \
    [file join $ROOT_DIR UART_rx uart_rx.sv] \
    [file join $ROOT_DIR UART_rx rx_fsm.sv] \
    [file join $ROOT_DIR UART_rx counter.sv] \
    [file join $ROOT_DIR UART_rx data_sampl.sv] \
    [file join $ROOT_DIR UART_rx tick_gen.sv] \
    [file join $ROOT_DIR FIFO df_sync.sv] \
    [file join $ROOT_DIR FIFO fifo_mem.sv] \
    [file join $ROOT_DIR FIFO fifo_wr.sv] \
    [file join $ROOT_DIR FIFO fifo_rd.sv] \
    [file join $ROOT_DIR FIFO async_fifo.sv] \
    [file join $ROOT_DIR cmd_parser cmd_parser.sv] \
    [file join $ROOT_DIR REG_file reg_file.sv] \
    [file join $ROOT_DIR top lcd_hd44780.sv] \
    [file join $ROOT_DIR top uart_register_bridge.sv] \
]

foreach f $rtl_files {
    if {![file exists $f]} {
        error "Missing RTL file: $f"
    }
}

add_files -norecurse -fileset sources_1 $rtl_files
add_files -norecurse -fileset sources_1 $ip_xci
add_files -norecurse -fileset constrs_1 [file join $ROOT_DIR constraints ac701.xdc]

set_property top uart_register_bridge [current_fileset]
update_compile_order -fileset sources_1

# Generate the clk_wiz_0 output products and synthesize the IP out of context.
set ip_xci_obj [get_files -of_objects [get_filesets sources_1] clk_wiz_0.xci]
generate_target all $ip_xci_obj
export_ip_user_files -of_objects $ip_xci_obj -no_script -sync -force -quiet

if {[llength [get_runs -quiet clk_wiz_0_synth_1]] == 0} {
    # -force is needed because the pre-generated IP outputs are already up to date.
    create_ip_run -force $ip_xci_obj
}

proc check_run {run_name} {
    set status   [get_property STATUS   [get_runs $run_name]]
    set progress [get_property PROGRESS [get_runs $run_name]]
    puts "RUN $run_name : STATUS=$status PROGRESS=$progress"
    if {$progress ne "100%" || [string first "Complete" $status] < 0} {
        error "Run $run_name did not complete: $status ($progress)"
    }
}

puts "=== Launching clk_wiz_0 IP synthesis ==="
launch_runs clk_wiz_0_synth_1 -jobs 4
wait_on_run clk_wiz_0_synth_1
check_run clk_wiz_0_synth_1

puts "=== Launching top synthesis ==="
launch_runs synth_1 -jobs 4
wait_on_run synth_1
check_run synth_1

puts "=== Launching implementation and bitstream ==="
launch_runs impl_1 -to_step write_bitstream -jobs 4
wait_on_run impl_1
check_run impl_1

# ------------------------------------------------------------------------------
# Post-route reports
# ------------------------------------------------------------------------------
puts "=== Opening implemented design for reports ==="
open_run impl_1

report_timing_summary -delay_type min_max -max_paths 10 -input_pins \
    -file [file join $REPORT_DIR timing_summary.rpt]
report_timing -delay_type max -max_paths 10 -input_pins \
    -file [file join $REPORT_DIR timing_max_paths.rpt]
report_timing -delay_type min -max_paths 10 -input_pins \
    -file [file join $REPORT_DIR timing_min_paths.rpt]
check_timing -verbose -file [file join $REPORT_DIR check_timing.rpt]
report_clocks -file [file join $REPORT_DIR clocks.rpt]
report_clock_utilization -file [file join $REPORT_DIR clock_utilization.rpt]
report_clock_interaction -delay_type min_max -significant_digits 3 \
    -file [file join $REPORT_DIR clock_interaction.rpt]
# Raw CDC report before waivers (kept as evidence of every crossing found).
report_cdc -details -file [file join $REPORT_DIR cdc_raw.rpt]

# Apply the reviewed async-FIFO CDC waivers, then generate the final reports.
set cdc_waiver_file [file join $ROOT_DIR constraints cdc_waivers.xdc]
if {![file exists $cdc_waiver_file]} {
    error "Missing CDC waiver file: $cdc_waiver_file"
}
source $cdc_waiver_file
report_cdc -details -file [file join $REPORT_DIR cdc.rpt]
set remaining_cdc [get_cdc_violations]
set non_info_cdc 0
foreach v $remaining_cdc {
    if {[get_property SEVERITY $v] ne "Info"} {
        incr non_info_cdc
    }
}
puts "CDC remaining violations: [llength $remaining_cdc] (non-Info: $non_info_cdc)"
if {$non_info_cdc > 0} {
    error "Unwaived non-Info CDC violations remain: $non_info_cdc"
}
report_cdc -summary -file [file join $REPORT_DIR cdc_summary.rpt]
report_waivers -type CDC -file [file join $REPORT_DIR cdc_waivers.rpt]

report_drc -file [file join $REPORT_DIR drc.rpt]
report_utilization -hierarchical -hierarchical_depth 4 \
    -file [file join $REPORT_DIR utilization.rpt]
report_power -file [file join $REPORT_DIR power.rpt]
report_io -file [file join $REPORT_DIR io.rpt]
report_route_status -file [file join $REPORT_DIR route_status.rpt]
report_methodology -file [file join $REPORT_DIR methodology.rpt]

# ------------------------------------------------------------------------------
# Automated sign-off checks on the generated reports
# ------------------------------------------------------------------------------
proc read_text_file {path} {
    set fh [open $path r]
    set txt [read $fh]
    close $fh
    return $txt
}

set ts_txt [read_text_file [file join $REPORT_DIR timing_summary.rpt]]
if {[string first "All user specified timing constraints are met." $ts_txt] < 0} {
    error "Timing constraints are not met - see timing_summary.rpt"
}
puts "TIMING CHECK: all user specified timing constraints are met."

set drc_txt [read_text_file [file join $REPORT_DIR drc.rpt]]
if {[string first "Violations found: 0" $drc_txt] < 0} {
    error "DRC violations found - see drc.rpt"
}
puts "DRC CHECK: 0 DRC violations."

# ------------------------------------------------------------------------------
# Copy bitstream to the delivery folder
# ------------------------------------------------------------------------------
set bit_src [file join $PROJ_DIR uart_register_bridge.runs impl_1 uart_register_bridge.bit]
if {![file exists $bit_src]} {
    error "Bitstream not found: $bit_src"
}
set bit_dst [file join $OUT_DIR uart_register_bridge.bit]
file copy -force $bit_src $bit_dst
puts "BITSTREAM: $bit_dst"
puts "=== BUILD COMPLETE ==="
