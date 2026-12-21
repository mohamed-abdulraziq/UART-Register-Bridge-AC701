# run_tx.do - compile and run the UART TX testbench with waveforms (simulator GUI).
# Usage (from the simulator transcript):
#     cd <repo-root>/sim
#     do run_tx.do

if {![file exists "compile.do"] || ![file exists "wave_tx.do"]} {
    error "Run from the project sim/ folder first (cd sim)"
}

catch {quit -sim}
do compile.do

vsim -voptargs=+acc work.uart_tx_tb
onfinish stop
do wave_tx.do

run -all
