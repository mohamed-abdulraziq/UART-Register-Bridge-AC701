# run_rx.do - compile and run the UART RX testbench with waveforms (simulator GUI).
# Usage (from the simulator transcript):
#     cd <repo-root>/sim
#     do run_rx.do       ;# runs PRESCALE = 8, 16 and 32
#     do run_rx.do 16    ;# runs only PRESCALE = 16

if {![file exists "compile.do"] || ![file exists "wave_rx.do"]} {
    error "Run from the project sim/ folder first (cd sim)"
}

set prescale_list {8 16 32}
if {[info exists 1]} {
    set prescale_list [list $1]
}

catch {quit -sim}
do compile.do

set first_run 1
foreach prescale $prescale_list {
    if {!$first_run} {
        catch {quit -sim}
    }
    set first_run 0

    echo ""
    echo "===== UART RX : PRESCALE = $prescale ====="
    vsim -voptargs=+acc work.uart_rx_tb -GPRESCALE=$prescale
    onfinish stop
    do wave_rx.do
    run -all
}
