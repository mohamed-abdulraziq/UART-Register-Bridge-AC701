# Host helper for the AC701 UART Register Bridge

`uart_bridge.py` converts short English commands into UART frames for the
register bridge. pyserial 3.5 is bundled in `host/_vendor` (BSD-3-Clause), so
no `pip install` is needed on the lab PC; an installed system pyserial is used
first if present.

## Lab bring-up (AC701)

1. Copy `vivado/out/uart_register_bridge.bit` and this `host/` folder to the lab PC.
2. Connect the AC701 JTAG USB cable and the USB-UART cable, then power the board.
3. In Vivado 2018.2: **Hardware Manager -> Open Target -> Auto Connect ->
   Program Device** and select `uart_register_bridge.bit`.
   JTAG-loaded bitstreams are volatile: reprogram after every power cycle.
4. Check the COM port in Windows Device Manager
   (**Ports (COM & LPT) -> Silicon Labs CP210x ... (COMx)**).
5. Run the helper from a command prompt:

   ```bat
   cd host
   python uart_bridge.py --port COM5
   ```

   or use `uart_bridge.bat --port COM5`. If only one serial port exists,
   `--port` can be omitted and the script selects it.
6. The script waits 150 ms after opening the port for the PLL to lock and the
   HD44780 power-on initialisation to finish, then shows a `bridge>` prompt.

## Command examples

| English command | UART frames (hex) | Effect |
|---|---|---|
| `turn on the leds` | `01 00 0F` | LEDs DS2..DS5 on |
| `turn off the leds` | `01 00 00` | LEDs off |
| `turn on led 2` | read `00`, then `01 00 02` | Only LED 2 on (LEDs 1..4 = bits 0..3) |
| `set leds to 0x5` | `01 00 05` | LEDs pattern 0101 |
| `clear the screen` | `01 02 01` | LCD clear display (~2 ms busy) |
| `cursor home` | `01 02 02` | LCD return home |
| `write Hello on the lcd` | `01 02 80`, then `01 01 48 65 6C 6C 6F` | Print on line 1 |
| `write World on line 2` | `01 02 C0`, then data bytes | Print on line 2 |
| `say "Hello\nWorld"` | line 1 then line 2 | Two-line message |
| `status` | TX `02 03`, RX `00`/`01` | `01` = LCD busy, `00` = ready |
| `read 0x04` | TX `02 04`, RX one byte | Read a register |
| `write 0x04 0xAB` | `01 04 AB` | Write a register |
| `lcd cmd 0x28` | `01 02 28` | Raw HD44780 command |
| `lcd data 0x41` | `01 01 41` | Raw LCD data byte |

`write ... on the lcd` starts at column 0 of line 1, and `write ... on line 2`
starts at column 0 of line 2; text wraps at 16 columns and is limited to the
32 visible characters of a 16x2 LCD.

## Interactive and one-shot modes

```bat
python uart_bridge.py --port COM5                            :: interactive "bridge>" prompt
python uart_bridge.py --port COM5 "turn on the leds"         :: one command, then exit
python uart_bridge.py --port COM5 status
```

Type `help` in the prompt for the full command list and `quit` to exit.
Numbers can be decimal (`15`), hexadecimal (`0x0F`) or binary (`0b1111`).

## Dry run (no board needed)

```bat
python uart_bridge.py --dry-run "write Hello on the lcd"
python uart_bridge.py --dry-run
```

`--dry-run` only parses the command and prints the UART frames; it does not
open a serial port or wait. This is useful for checking the frame sequence on a
laptop before going to the lab.

## Timing note

The LCD driver ignores data/command writes that arrive while `lcd_busy = 1`.
The helper therefore waits 4 ms after each normal LCD byte and 8 ms after
clear/return-home; the driver's actual busy times are about 0.1 ms and 2 ms.

## Manual terminal fallback

Any serial terminal works if Python is unavailable: open the CP210x COM port at
**115200 8N1**, switch the terminal to **hex send** mode and send:

- write register: `01 ADDR DATA` (no response)
- read register: `02 ADDR` (one response byte; `EE` means out-of-range address)

Wait at least 8 ms after `01 02 01` (clear) or `01 02 02` (home), and about
4 ms after other LCD bytes. `01 00 0F`, `01 02 01`, `01 02 80`, `01 01 48`,
`02 03` are good first smoke-test frames.

## Troubleshooting

- **No serial ports found**: check the USB-UART cable and Device Manager; the
  AC701 uses a Silicon Labs CP2103 bridge.
- **Could not open COMx**: close other terminals/Vivado serial monitors using
  that port, or try another COM number.
- **No response byte from the FPGA**: confirm the bitstream is programmed
  (JTAG configuration is lost on power-off), confirm the correct COM port, and
  press `CPU_RESET` once if needed.
- **LEDs work but the LCD stays blank**: check the LCD module power, contrast
  potentiometer and wiring (`lcd_data[3:0] = DB7..DB4`, `lcd_rs`, `lcd_en`,
  `lcd_rw` tied low), then run `clear the screen` and wait a moment.
