# Simulation files

All simulation scripts for the UART bridge blocks and the AC701 top level live in
this folder. Generated files (`work/`, `transcript`, `vsim.wlf`, `*.log`) also
stay here.

## Scripts

| File | Purpose |
|---|---|
| `compile.do` | Creates `work/` and compiles all RTL + block testbenches + top testbench and the simulation PLL model |
| `run_all.do` | Batch regression for every block and the full system (no waves, quits at the end) |
| `run_tx.do` | Compile, load `uart_tx_tb`, add TX waves, run all |
| `run_rx.do` | Compile, run `uart_rx_tb` for PRESCALE 8/16/32 (or one value) with RX waves |
| `run_fifo.do` | Compile, run `async_fifo_tb` with optional DATA_WIDTH / ADDR_WIDTH args |
| `run_parser.do` | Compile, run `cmd_parser_tb` with parser waves |
| `run_regfile.do` | Compile, run `reg_file_tb` with register-file waves |
| `run_top.do` | Self-contained compile + run of `uart_register_bridge_tb` with full-system waves |
| `wave_tx.do`, `wave_rx.do`, `wave_fifo.do`, `wave_parser.do`, `wave_regfile.do`, `wave_top.do` | Waveform groups/radix for the corresponding testbench |
| `clk_wiz_0_model.sv` | Simulation-only behavioral model of `clk_wiz_0` (100 MHz `clk_out1`, 70 MHz `clk_out2`, `locked`); the real Xilinx IP is used for synthesis/implementation |

Always run the scripts with the simulator's working directory set to this
`sim/` folder.

Canonical synchronizers: `2FF_sync/in_sync.sv` (input 2FF synchronizer) and
`rst_sync/Reset_Sync.sv` (reset synchronizer).

## System testbench (`uart_register_bridge_tb`)

The top-level testbench drives the real board pins (`sys_clk_p/n`, `cpu_reset`,
`uart_rx`) and monitors `uart_tx`, `led[3:0]` and the 16x2 HD44780 LCD bus
(`lcd_data[3:0]` = `{DB7..DB4}`, `lcd_rs`, `lcd_rw`, `lcd_en`). It checks:

* Power-on reset state, PLL lock, LCD power-on busy drop, and HD44780 4-bit
  initialization sequence (nibbles `3,3,3,2`, then bytes `28`, `0C`, `06`, `01`).
* LED register (`0x00`) and general-purpose registers (`0x04..0x0F`), read-only
  busy status (`0x03`), LCD data (`0x01`, RS=1) and command (`0x02`, RS=0),
  including writes dropped while the LCD is busy (still stored in `reg_file`).
* UART protocol `0x01 ADDR DATA` (write, no response) and `0x02 ADDR` (read,
  response byte), out-of-range addresses (upper nibble != 0), unknown commands,
  RX stop errors, and start-bit glitch rejection.
* Back-to-back UART bursts, full-duplex RX/TX, reset during operation and in
  the middle of a UART frame, and randomized stress.
* LCD bus timing: E pulse width/cycle, nibble order, RS stable with data while
  E is high, and `lcd_rw` always low.
* SVA invariants on outputs, FIFO empty/full guards, TX idle level, reset
  state, and parser/FIFO conservation counters. Ends with
  `RESULT: ALL TESTS PASSED` (`checks=188 errors=0` on the reference run).

## Register map / UART commands

| Addr | Access | Function |
|---|---|---|
| `0x00` | R/W | LED register: `led[3:0]` driven by bits [3:0] |
| `0x01` | W | LCD data byte (sent with RS=1, 4-bit high nibble first) |
| `0x02` | W | LCD command byte (sent with RS=0, 4-bit high nibble first) |
| `0x03` | R | Status: bit 0 = `lcd_busy`, bits [7:1] = 0 (writes ignored) |
| `0x04`..`0x0F` | R/W | General-purpose registers |

UART frames are 115200 8N1. Command `0x01` followed by address and data writes
the register (out-of-range address returns `0xEE` and does not write). Command
`0x02` followed by an address reads the register and returns one byte.

## Run from the simulator GUI

Open your simulator and set its working directory to this repository's
`sim/` folder (for example with **File > Change Directory**). Then, in the
Transcript window:

```tcl
# working directory: <repo-root>/sim
do run_top.do
```

For individual blocks use `do run_tx.do`, `do run_rx.do`, `do run_fifo.do`,
`do run_parser.do` or `do run_regfile.do`. Each script leaves its testbench in
the Wave window with organized groups and radixes, and prints
`RESULT: ALL TESTS PASSED` at the end of the Transcript.

## Batch regression

From the repository root, with `vsim` on `PATH` (add your simulator's `win64`
folder to `PATH` if needed):

```bat
cd sim
vsim -c -do "do run_all.do; quit -f"
```

To run only the full-system testbench in batch, stay in `sim/` and run:

```bat
vsim -c -do "do run_top.do; quit -f"
```

`compile.do` is sourced by `run_all.do`, so the source list only needs to be
updated in one place when new files are added. `run_top.do` is self-contained
and uses `sim/clk_wiz_0_model.sv` in place of the Xilinx MMCM primitive.
