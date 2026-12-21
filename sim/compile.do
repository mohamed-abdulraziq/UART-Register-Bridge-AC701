# compile.do - compile all RTL and testbenches into the local work library.
# Run this script with the simulator's working directory set to this sim/ folder.
#
# Canonical synchronizers:
#   2FF_sync/in_sync.sv   and   rst_sync/Reset_Sync.sv

if {![file exists "compile.do"] || ![file isdirectory "../UART_tx"]} {
    error "Run this script from the project sim/ folder (cd sim)."
}

set ROOT_DIR [file normalize ".."]

if {![file isdirectory work]} {
    vlib work
}

vlog -sv -work work \
    "$ROOT_DIR/UART_tx/uart_tx.sv" \
    "$ROOT_DIR/UART_tx/tx_fsm.sv" \
    "$ROOT_DIR/UART_tx/serializer.sv" \
    "$ROOT_DIR/UART_tx/parity_calc.sv" \
    "$ROOT_DIR/UART_tx/tx_mux_out.sv" \
    "$ROOT_DIR/UART_tx/uart_tx_tb.sv" \
    "$ROOT_DIR/2FF_sync/in_sync.sv" \
    "$ROOT_DIR/rst_sync/Reset_Sync.sv" \
    "$ROOT_DIR/UART_rx/uart_rx.sv" \
    "$ROOT_DIR/UART_rx/rx_fsm.sv" \
    "$ROOT_DIR/UART_rx/counter.sv" \
    "$ROOT_DIR/UART_rx/data_sampl.sv" \
    "$ROOT_DIR/UART_rx/tick_gen.sv" \
    "$ROOT_DIR/UART_rx/uart_rx_tb.sv" \
    "$ROOT_DIR/FIFO/df_sync.sv" \
    "$ROOT_DIR/FIFO/fifo_mem.sv" \
    "$ROOT_DIR/FIFO/fifo_wr.sv" \
    "$ROOT_DIR/FIFO/fifo_rd.sv" \
    "$ROOT_DIR/FIFO/async_fifo.sv" \
    "$ROOT_DIR/FIFO/async_fifo_tb.sv" \
    "$ROOT_DIR/cmd_parser/cmd_parser.sv" \
    "$ROOT_DIR/cmd_parser/cmd_parser_tb.sv" \
    "$ROOT_DIR/REG_file/reg_file.sv" \
    "$ROOT_DIR/REG_file/reg_file_tb.sv" \
    "$ROOT_DIR/top/lcd_hd44780.sv" \
    "$ROOT_DIR/top/uart_register_bridge.sv" \
    "$ROOT_DIR/sim/clk_wiz_0_model.sv" \
    "$ROOT_DIR/sim/uart_register_bridge_tb.sv"
