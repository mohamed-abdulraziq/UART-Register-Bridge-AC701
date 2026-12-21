# UART Register Bridge - Xilinx AC701 (Artix-7)

A complete RTL-to-bitstream FPGA system that exposes LEDs, an HD44780 16x2 LCD,
and a small register file over a 115200 8N1 UART link. The design bridges two
asynchronous clock domains using Gray-coded asynchronous FIFOs, has been
verified with self-checking SystemVerilog testbenches/SVA, and is validated on
real AC701 hardware (UART, LEDs, and LCD).

Target board: **Xilinx AC701** (`xc7a200tfbg676-2`).
Tools: **Vivado 2018.2** for synthesis/implementation/bitstream; RTL simulation
uses the self-checking SystemVerilog testbenches and `sim/` scripts.

![Xilinx AC701 board running the UART Register Bridge bitstream with "i'm mohamed / abdulraziq" on the HD44780 LCD](docs/media/ac701_board_lcd.jpg)

_AC701 hardware validation: the HD44780 LCD shows `i'm mohamed` / `abdulraziq`
after UART writes; see [Hardware validation](#hardware-validation-ac701) for the
demo video, transcript, and screenshots._

## Architecture

![UART Register Bridge system block diagram: two clock domains linked by Gray-coded asynchronous FIFOs, command parser and register file in clk_b, UART RX/TX in clk_a, and LED/LCD output paths](docs/media/uart_register_bridge_block_diagram.png)

_System block diagram: `uart_rx` / `uart_tx` and both FIFO crossings live in the `clk_a` (100 MHz) domain; the parser, register file, LED path, and HD44780 LCD driver live in the `clk_b` (70 MHz) domain._

```text
                         +------------------------------------------+
  sys_clk_p/n (200MHz) ->| clk_wiz_0 (u_clk_wiz)                    |
  LVDS, pins R3/P3       |   MMCM: 1050 MHz VCO                     |
                         |   clk_out1 = 100 MHz (clk_a)             |
                         |   clk_out2 =  70 MHz (clk_b)             |
                         |   locked = pll_locked                    |
                         +---------------------+--------------------+
                                               |
  cpu_reset (U4) --> arst_n = ~cpu_reset & pll_locked
                     +--> Reset_Sync (clk_a) --> rst_a_n
                     +--> Reset_Sync (clk_b) --> rst_b_n
                                               |
  uart_rx (T19) -> uart_rx -> [async FIFO a2b, 9-bit] -> cmd_parser -> reg_file
     clk_a domain                     |                    clk_b domain   |
                                      |                                   +--> led_reg -> led[3:0]
                                      |                                   +--> lcd_hd44780 -> lcd_data/rs/en
                                      |                                   +--> status 0x03 {7'b0,lcd_busy}
                                      |                                   |
  uart_tx (U19) <- uart_tx <- [async FIFO b2a, 8-bit] <-------------- response bytes
     clk_a domain                                         clk_b domain
```

- `FIFO a2b`: 8 entries x 9 bits (`{frame_error, data}`) from UART RX to parser.
- `FIFO b2a`: 8 entries x 8 bits for parser read responses to UART TX.
- `clk_a = 100 MHz`: UART RX, FIFO a2b write side, FIFO b2a read side, UART TX.
- `clk_b = 70 MHz`: FIFO a2b read side, parser, register file, LEDs, LCD, FIFO b2a write side.
- Resets: asynchronous assertion (`arst_n`), synchronous release per domain via `Reset_Sync`.
- CDC: 2FF `ASYNC_REG` synchronizers and Gray-coded FIFO pointers; reports in `vivado/reports/`.

## UART protocol

UART format: **115200 baud, 8N1, no parity**.

| Frame | Bytes | Description |
|---|---|---|
| Write | `0x01 ADDR DATA` | Write DATA to register ADDR (no response on success); an out-of-range address returns `0xEE` and does not write. |
| Read | `0x02 ADDR` | Read register ADDR; one response byte is sent on UART TX. Out-of-range address returns `0xEE`. |

### Register map

| Addr | Access | Register | Notes |
|---|---|---|---|
| `0x00` | R/W | LED | Bits `[3:0]` drive `led[3:0]` (active high); full byte readable. |
| `0x01` | W | LCD data | Sends byte to HD44780 with RS=1 (DDRAM data). |
| `0x02` | W | LCD command | Sends byte to HD44780 with RS=0 (instruction). |
| `0x03` | R | Status | `{7'b0, lcd_busy}`; writes ignored. |
| `0x04`..`0x0F` | R/W | General purpose | 8-bit read/write registers. |

LCD writes issued while `lcd_busy = 1` are ignored by the LCD driver but are
still stored in the register file. A write to `0x03` is masked from the register file.

## LCD driver (HD44780, 4-bit mode)

- `lcd_data[3:0]` carries `{DB7, DB6, DB5, DB4}`; each byte is sent high nibble
  first, then low nibble, with a 1 us E high pulse and 1 us E low time.
- `lcd_rs = 1` for `0x01` (data), `lcd_rs = 0` for `0x02` (command); `lcd_rw = 0`.
- Automatic power-on init after reset: 15 ms wait, nibbles `3,3,3,2`, then
  `0x28` (4-bit, 2-line), `0x0C` (display on), `0x06` (entry mode), `0x01` (clear).
- Execution wait: 100 us typical, 2 ms for clear/return-home; `lcd_busy = 1`
  throughout init and transfers.

## Verification (RTL simulation)

- Block-level self-checking testbenches for UART TX, UART RX, async FIFO,
  `cmd_parser`, and `reg_file`.
- Full-system testbench `sim/uart_register_bridge_tb.sv` with SVA and protocol
  monitors covering reset/PLL lock, LCD init, LED and LCD registers, busy write
  dropping, error injection, start-bit glitches, back-to-back bursts,
  full-duplex operation, reset mid-frame, and randomized stress.
- Full regression result: **11 testbench runs, all `RESULT: ALL TESTS PASSED`,
  0 errors / 0 warnings**.
- Top-level simulation: `checks=188 errors=0`; RX good=258, stop_err=5,
  start_err=1; FIFO a2b 263/263, FIFO b2a 70/70, TX frames=70; LCD writes
  accepted=6, dropped=3.

Run the full regression from the repository root (`vsim` must be on `PATH`; add
your simulator's `win64` folder to `PATH`, or call its `vsim` executable directly):

```bat
cd sim
vsim -c -do "do run_all.do; quit -f"
```

The top-level simulation uses `sim/clk_wiz_0_model.sv` (behavioral 100/70 MHz
model with `locked`); synthesis/implementation use the real Xilinx IP in
`vivado/ip/clk_wiz_0/clk_wiz_0.xci`.
See `sim/README.md` for all simulation scripts and waveform configuration.

![RTL simulation waveform at an LCD data write: parser decodes GET_DATA, reg_wr_en/lcd_start pulse, HD44780 FSM enters S_WAIT](docs/media/sim_waveform.png)

_RTL simulation waveform around 26.1 ms: the parser decodes `GET_DATA` (address `0x01`,
data `0x42`), `reg_wr_en` and `lcd_start` pulse, and the HD44780 driver moves
`S_READY -> S_WAIT`._

<img src="docs/media/sim_regression_summary.png" width="820" alt="RTL simulation regression summary: 11 testbench runs passed, 188 top-level checks, 0 errors and 0 warnings">

_RTL simulation regression summary (generated from the `run_all.do`
transcript): 11 testbench runs, 188 top-level checks, 0 errors / 0 warnings._

## Implementation (Vivado 2018.2)

Rebuild the complete project, implementation, bitstream, and reports:

```bat
cd vivado
run_build.bat
```

_`run_build.bat` locates Vivado from the `VIVADO` environment variable,
`XILINX_VIVADO`, or `PATH`; see `vivado/README.md`._

Results from the reference build (part `xc7a200tfbg676-2`):

| Metric | Result |
|---|---|
| Clocking | 200 MHz input -> 100 MHz `clk_a` (10.000 ns), 70 MHz `clk_b` (14.286 ns); asynchronous clock groups applied |
| Setup timing | WNS = +0.693 ns, TNS = 0.000 ns |
| Hold timing | WHS = +0.120 ns, THS = 0.000 ns |
| Pulse width | WPWS = +1.100 ns |
| DRC | 0 violations |
| Routing | 760/760 routable nets fully routed, 0 errors |
| Utilization | 376 LUTs, 461 FFs, 0 BRAM, 0 DSP |
| Power (vectorless) | 0.284 W total (0.136 W dynamic, 0.148 W static) |
| CDC | Raw report: 8 Critical (`CDC-1`), 4 Warning rows (`CDC-6`, 16 endpoints), 21 Warning endpoints (`CDC-15`), 3 Info; after reviewed async-FIFO waivers: 0 Critical/Warning, 3 Info |
| Bitstream | `vivado/out/uart_register_bridge.bit` (9,730,769 bytes) |

![Vivado 2018.2 timing summary: WNS +0.693 ns, WHS +0.120 ns, WPWS +1.100 ns, 0 failing endpoints](docs/media/vivado_timing_summary.jpg)

_Vivado 2018.2 timing summary: WNS `+0.693 ns`, WHS `+0.120 ns`, WPWS `+1.100 ns`,
0 failing endpoints._

The raw CDC findings are all on the asynchronous FIFO data/pointer crossings and
are reviewed in `constraints/cdc_waivers.xdc`; the unwaived report is kept as
`vivado/reports/cdc_raw.rpt`. See `vivado/README.md` for report locations and
known Vivado methodology warnings (3 warnings: `LUTAR-1`, `TIMING-9`, `XDCC-7`).
Committed reports are sanitized: the workstation hostname and absolute build
paths are replaced with generic values, with timing, CDC, DRC, and utilization
data unchanged.

## AC701 pinout summary

| Port | Pin | IOSTANDARD | Notes |
|---|---|---|---|
| `sys_clk_p` / `sys_clk_n` | R3 / P3 | LVDS_25 | 200 MHz differential system clock |
| `cpu_reset` | U4 | LVCMOS15 | Active-high reset pushbutton |
| `uart_rx` / `uart_tx` | T19 / U19 | LVCMOS18 | CP2103 USB-UART bridge |
| `led[0..3]` | M26, T24, T25, R26 | LVCMOS33 | Active high |
| `lcd_data[0..3]` | L25, M24, M25, L22 | LVCMOS33 | `{DB4,DB5,DB6,DB7}` |
| `lcd_rs` / `lcd_rw` / `lcd_en` | L23 / L24 / L20 | LVCMOS33 | `lcd_rw` tied low |

Full constraints: `constraints/ac701.xdc`.

## Quick hardware bring-up

After programming `vivado/out/uart_register_bridge.bit` over JTAG and waiting
for PLL lock + LCD init (about 25 ms; allow ~150 ms to be safe), open the CP2103
serial port at 115200 8N1 and send bytes in **hex mode**. In Device Manager the
port is named `Silicon Labs CP210x USB to UART Bridge (COMx)`; the
`USB Serial Port (COMx)` entries belong to the Digilent JTAG module.

For an easier bring-up, use the host helper in `host/` (plain English commands
converted to UART frames, with a bundled copy of pyserial). Replace `COMx` with
the port assigned to the CP2103 bridge (for example, `COM5`):

```bat
cd host
python uart_bridge.py --port COMx
bridge> turn on the leds
bridge> write Hello on the lcd
bridge> write World on line 2
bridge> status
```

See `host/README.md` for the full command list, dry-run mode and a manual
terminal fallback. Raw hex frames:

| Action | Hex bytes |
|---|---|
| Turn all LEDs on | `01 00 0F` |
| Clear LCD | `01 02 01` (wait several ms) |
| Set cursor to start | `01 02 80` |
| Write `H` to LCD | `01 01 48` |
| Read LCD busy status | `02 03` (response `01` busy / `00` ready) |

If the UART port does not appear, repair the Silicon Labs CP210x VCP driver and
check which COM port belongs to the CP2103 bridge (the Digilent FTDI port is for
JTAG only). On boards where `PROG_B` reloads from QSPI, make sure the QSPI image
does not override the JTAG bitstream.

## Hardware validation (AC701)

The design was programmed on a real AC701 board (`xc7a200tfbg676-2`) over JTAG
and exercised through the on-board CP2103 USB-UART bridge at 115200 8N1.

| Hardware check | Result |
|---|---|
| LED patterns (`01 00 0F`, `01 00 00`, `01 00 05`, `01 00 0A`) | PASS |
| HD44780 initialisation and text on line 1 and line 2 | PASS |
| GP register write/read-back (`01 04 AB`, then `02 04` -> `AB`) | PASS |
| Status register (`02 03` -> `00` when the LCD is ready) | PASS |

### Demo media

[![AC701 hardware demo: terminal command sequence followed by the board and LCD](docs/media/board_lcd_demo.gif)](docs/media/ac701_demo.mp4)

_Click the preview to watch the [8-second MP4 demo](docs/media/ac701_demo.mp4):
the host sends `status`, `write i'm mohamed on the lcd`, LED patterns, and a
GP-register write/read-back; the board then shows the LCD result. The GIF above
is the live board clip._

<img src="docs/media/uart_transcript.jpg" width="520" alt="Host terminal transcript showing LCD text commands, a register read, and an LED write">

_Host terminal transcript: writing `i'm mohamed\nabdulraziq` to the LCD expands
to HD44780 command/data frames, followed by register accesses such as
`read 0x01` and `write 0x00 0x08`._

<img src="docs/media/ac701_lcd_closeup.jpg" width="620" alt="Close-up of the AC701 HD44780 LCD showing i'm mohamed on line 1 and abdulraziq on line 2">

_Close-up of the LCD after the UART write sequence: line 1 `i'm mohamed`, line 2
`abdulraziq`._

Protocol error cases (out-of-range addresses, frame errors, busy-write
dropping) are covered by the self-checking testbenches listed above.

JTAG configuration is volatile: reprogram
`vivado/out/uart_register_bridge.bit` after every power cycle, or write the
image to the on-board QSPI flash for a persistent design.

## Repository layout

```text
top/             uart_register_bridge.sv (top), lcd_hd44780.sv
UART_tx/         UART transmitter RTL + testbench
UART_rx/         UART receiver RTL + testbench
FIFO/            async FIFO, Gray pointer synchronizers, dual-port memory + TB
cmd_parser/      UART command parser + TB
REG_file/        16x8 register file + TB
2FF_sync/        input 2FF synchronizer
rst_sync/        reset synchronizer
constraints/     ac701.xdc and reviewed cdc_waivers.xdc
sim/             simulation scripts, clk_wiz_0 model, full-system TB
vivado/          build script, run_build.bat, IP, reports, output bitstream
host/            English-command UART helper (uart_bridge.py, README, bundled pyserial)
docs/            media (block diagram, photos, terminal transcript, simulation/Vivado captures, video)
```

## Known limitations / notes

- `clk_wiz_0` is configured as an MMCM (not the PLL primitive) to generate
  100 MHz and 70 MHz from the 200 MHz differential board clock.
- The `create_clock` constraint on `sys_clk_p` intentionally names and
  overrides the IP's auto-generated input clock, producing Vivado Critical
  Warning `Constraints 18-1056/18-1055` and methodology `XDCC-7`; the resulting
  `sys_clk` is 200 MHz with 0.050 ns input jitter.
- `uart_rx` is asynchronous; it enters through the 2FF `in_sync` synchronizer
  before the RX FSM and tick generator.
