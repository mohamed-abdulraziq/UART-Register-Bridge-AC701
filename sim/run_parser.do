# run_parser.do - compile and run the cmd_parser testbench with waveforms.
# Self contained (does not depend on compile.do).
#
# Usage (from the simulator transcript):
#     cd <repo-root>/sim
#     do run_parser.do
#
# Batch (no GUI):
#     vsim.exe -c -do "do run_parser.do; quit -f"

if {![file exists "wave_parser.do"] || ![file exists "../cmd_parser/cmd_parser.sv"]} {
    error "Run from the project sim/ folder first (cd sim)"
}

set ROOT_DIR [file normalize ".."]

if {![file isdirectory work]} {
    vlib work
}

catch {quit -sim}

vlog -sv -work work \
    "$ROOT_DIR/cmd_parser/cmd_parser.sv" \
    "$ROOT_DIR/cmd_parser/cmd_parser_tb.sv"

echo ""
echo "===== cmd_parser testbench ====="

vsim -voptargs=+acc work.cmd_parser_tb
onfinish stop
do wave_parser.do

run -all
