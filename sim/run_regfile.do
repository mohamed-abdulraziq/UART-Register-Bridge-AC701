# run_regfile.do - compile and run the register file testbench with waveforms.
# Self contained (does not depend on compile.do).
#
# Usage (from the simulator transcript):
#     cd <repo-root>/sim
#     do run_regfile.do
#
# Batch (no GUI):
#     vsim.exe -c -do "do run_regfile.do; quit -f"

if {![file exists "wave_regfile.do"] || ![file exists "../REG_file/reg_file.sv"]} {
    error "Run from the project sim/ folder first (cd sim)"
}

set ROOT_DIR [file normalize ".."]

if {![file isdirectory work]} {
    vlib work
}

catch {quit -sim}

vlog -sv -work work \
    "$ROOT_DIR/REG_file/reg_file.sv" \
    "$ROOT_DIR/REG_file/reg_file_tb.sv"

echo ""
echo "===== reg_file testbench ====="

vsim -voptargs=+acc work.reg_file_tb
onfinish stop
do wave_regfile.do

run -all
