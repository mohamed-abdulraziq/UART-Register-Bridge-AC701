# run_top.do - compile and run the full-system testbench with waveforms.
# Self contained (does not depend on compile.do).
#
# Uses sim/clk_wiz_0_model.sv as a behavioral stand-in for the clk_wiz_0 IP
# (the Xilinx MMCM primitive is not simulated here; synthesis uses the real IP).
#
# Usage (from the simulator transcript):
#     cd <repo-root>/sim
#     do run_top.do
#
# Batch (no GUI):
#     vsim.exe -c -do "do run_top.do; quit -f"

if {![file exists "wave_top.do"] || ![file exists "../top/uart_register_bridge.sv"]} {
    error "Run from the project sim/ folder first (cd sim)"
}

set ROOT_DIR [file normalize ".."]

if {![file isdirectory work]} {
    vlib work
}

catch {quit -sim}

vlog -sv -work work \
    "$ROOT_DIR/UART_tx/uart_tx.sv" \
    "$ROOT_DIR/UART_tx/tx_fsm.sv" \
    "$ROOT_DIR/UART_tx/serializer.sv" \
    "$ROOT_DIR/UART_tx/parity_calc.sv" \
    "$ROOT_DIR/UART_tx/tx_mux_out.sv" \
    "$ROOT_DIR/2FF_sync/in_sync.sv" \
    "$ROOT_DIR/rst_sync/Reset_Sync.sv" \
    "$ROOT_DIR/UART_rx/uart_rx.sv" \
    "$ROOT_DIR/UART_rx/rx_fsm.sv" \
    "$ROOT_DIR/UART_rx/counter.sv" \
    "$ROOT_DIR/UART_rx/data_sampl.sv" \
    "$ROOT_DIR/UART_rx/tick_gen.sv" \
    "$ROOT_DIR/FIFO/df_sync.sv" \
    "$ROOT_DIR/FIFO/fifo_mem.sv" \
    "$ROOT_DIR/FIFO/fifo_wr.sv" \
    "$ROOT_DIR/FIFO/fifo_rd.sv" \
    "$ROOT_DIR/FIFO/async_fifo.sv" \
    "$ROOT_DIR/cmd_parser/cmd_parser.sv" \
    "$ROOT_DIR/REG_file/reg_file.sv" \
    "$ROOT_DIR/top/lcd_hd44780.sv" \
    "$ROOT_DIR/top/uart_register_bridge.sv" \
    "$ROOT_DIR/sim/clk_wiz_0_model.sv" \
    "$ROOT_DIR/sim/uart_register_bridge_tb.sv"

echo ""
echo "===== uart_register_bridge system testbench ====="

vsim -voptargs=+acc work.uart_register_bridge_tb
onfinish stop
do wave_top.do

run -all
