# run_fifo.do - compile and run the async FIFO testbench with waveforms (simulator GUI).
# Self contained: it does not depend on compile.do, so it also works while the
# UART file list in compile.do is still being updated.
#
# Usage (from the simulator transcript):
#     cd <repo-root>/sim
#     do run_fifo.do          ;# DATA_WIDTH = 16, ADDR_WIDTH = 3  (DEPTH 8)
#     do run_fifo.do 8        ;# DATA_WIDTH = 8
#     do run_fifo.do 8 4      ;# DATA_WIDTH = 8, ADDR_WIDTH = 4   (DEPTH 16)
#
# Batch (no GUI):
#     vsim.exe -c -do "do run_fifo.do; quit -f"

if {![file exists "wave_fifo.do"] || ![file exists "../FIFO/async_fifo_tb.sv"]} {
    error "Run from the project sim/ folder first (cd sim)"
}

set ROOT_DIR [file normalize ".."]

set data_width 16
set addr_width 3
if {[info exists 1]} { set data_width $1 }
if {[info exists 2]} { set addr_width $2 }

if {![file isdirectory work]} {
    vlib work
}

catch {quit -sim}

vlog -sv -work work \
    "$ROOT_DIR/FIFO/df_sync.sv" \
    "$ROOT_DIR/FIFO/fifo_mem.sv" \
    "$ROOT_DIR/FIFO/fifo_wr.sv" \
    "$ROOT_DIR/FIFO/fifo_rd.sv" \
    "$ROOT_DIR/FIFO/async_fifo.sv" \
    "$ROOT_DIR/FIFO/async_fifo_tb.sv"

echo ""
echo "===== async FIFO : DATA_WIDTH = $data_width , DEPTH = [expr {1 << $addr_width}] ====="

vsim -voptargs=+acc work.async_fifo_tb -GDATA_WIDTH=$data_width -GADDR_WIDTH=$addr_width
onfinish stop
do wave_fifo.do

run -all
