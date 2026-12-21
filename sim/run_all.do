# run_all.do - full batch regression for every block in the project.
# Run from the project sim/ folder:
#     vsim.exe -c -do run_all.do
#
#   1. UART TX
#   2. UART RX   (PRESCALE 8, 16, 32)
#   3. async FIFO (DATA_WIDTH 9/ADDR_WIDTH 3 = project config, plus 8/3, 16/3, 16/4)
#   4. cmd_parser
#   5. reg_file
#   6. full system (uart_register_bridge top + clk_wiz_0 behavioral model)

if {![file exists "compile.do"]} {
    echo "*** Error: run from the project sim/ folder first (cd sim)"
    quit -f -code 1
}

onerror {echo "*** run_all.do: aborted due to an error"; quit -f -code 1}
catch {quit -sim}
do compile.do

echo ""
echo "=================================================="
echo " UART TX"
echo "=================================================="
vsim -voptargs=+acc work.uart_tx_tb
onfinish stop
run -all
quit -sim

foreach prescale {8 16 32} {
    echo ""
    echo "=================================================="
    echo " UART RX : PRESCALE = $prescale"
    echo "=================================================="
    vsim -voptargs=+acc work.uart_rx_tb -GPRESCALE=$prescale
    onfinish stop
    run -all
    quit -sim
}

foreach cfg {{9 3} {8 3} {16 3} {16 4}} {
    set dw [lindex $cfg 0]
    set aw [lindex $cfg 1]
    echo ""
    echo "=================================================="
    echo " async FIFO : DATA_WIDTH = $dw , ADDR_WIDTH = $aw"
    echo "=================================================="
    vsim -voptargs=+acc work.async_fifo_tb -GDATA_WIDTH=$dw -GADDR_WIDTH=$aw
    onfinish stop
    run -all
    quit -sim
}

echo ""
echo "=================================================="
echo " cmd_parser"
echo "=================================================="
vsim -voptargs=+acc work.cmd_parser_tb
onfinish stop
run -all
quit -sim

echo ""
echo "=================================================="
echo " reg_file"
echo "=================================================="
vsim -voptargs=+acc work.reg_file_tb
onfinish stop
run -all
quit -sim

echo ""
echo "=================================================="
echo " uart_register_bridge (full system)"
echo "=================================================="
vsim -voptargs=+acc work.uart_register_bridge_tb
onfinish stop
run -all
quit -sim
