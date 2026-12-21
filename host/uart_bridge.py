#!/usr/bin/env python3
"""Host-side helper for the AC701 UART Register Bridge.

Type plain English (or short forms) and the script converts it into UART
register-bridge frames:

    write register : 01 ADDR DATA
    read register  : 02 ADDR  -> one response byte

Examples:
    python uart_bridge.py --port COM5 "turn on the leds"
    python uart_bridge.py --port COM5 "write Hello on the lcd"
    python uart_bridge.py --port COM5 "write World on line 2"
    python uart_bridge.py --port COM5 status
    python uart_bridge.py --port COM5              (interactive prompt)
    python uart_bridge.py --dry-run "clear screen" (print frames only)

The LCD driver ignores writes that arrive while lcd_busy = 1, so this helper
waits 4 ms after each LCD byte and 8 ms after clear/return-home (the driver's
busy time is about 0.1 ms and 2 ms respectively).
"""

from __future__ import annotations

import argparse
import os
import re
import sys
import time

# pyserial is bundled in host/_vendor so the script also runs on a machine
# where "pip install pyserial" was not run. A system pyserial is used first.
try:
    import serial
    from serial.tools import list_ports
except ImportError:  # pragma: no cover - depends on the host machine
    sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), "_vendor"))
    try:
        import serial
        from serial.tools import list_ports
    except ImportError:
        serial = None
        list_ports = None


BAUD = 115200
CMD_WRITE = 0x01
CMD_READ = 0x02

REG_LED = 0x00
REG_LCD_DATA = 0x01
REG_LCD_CMD = 0x02
REG_STATUS = 0x03

STARTUP_DELAY = 0.15      # PLL lock + HD44780 power-on init (~25 ms)
LCD_CHAR_DELAY = 0.004    # normal LCD instruction execution is ~0.1 ms
LCD_LONG_DELAY = 0.008    # clear display / return home take ~2 ms
LCD_LINE1 = 0x00
LCD_LINE2 = 0x40

INT = r"(?:0[xX][0-9a-fA-F]+|0[bB][01]+|\d+)"


class BridgeError(Exception):
    """User-facing error (serial timeout, bad port, ...)."""


def parse_int(token: str) -> int:
    t = token.strip().replace("_", "").lower()
    if t.startswith("0x"):
        return int(t, 16)
    if t.startswith("0b"):
        return int(t, 2)
    return int(t, 10)


class Bridge:
    """Sends register-bridge frames over a serial port (or prints them)."""

    def __init__(self, ser=None, dry_run: bool = False, out=print):
        self.ser = ser
        self.dry_run = dry_run
        self.out = out

    # ------------------------------------------------------------------ core
    def _send(self, payload: bytes, note: str = "", delay: float = 0.0) -> None:
        text = " ".join(f"{b:02X}" for b in payload)
        if note:
            wait = f", wait {delay * 1000:.0f} ms" if delay else ""
            self.out(f"  TX  {text:<9}  # {note}{wait}")
        else:
            self.out(f"  TX  {text}")

        if self.dry_run:
            return
        assert self.ser is not None
        self.ser.write(payload)
        self.ser.flush()
        if delay:
            time.sleep(delay)

    def write_reg(self, addr: int, data: int, note: str = "", delay: float = 0.0) -> None:
        addr &= 0xFF
        data &= 0xFF
        payload = bytes((CMD_WRITE, addr, data))
        self._send(payload, note or f"write reg 0x{addr:02X} = 0x{data:02X}", delay)

    def read_reg(self, addr: int) -> int:
        addr &= 0xFF
        payload = bytes((CMD_READ, addr))
        if self.dry_run:
            self._send(payload, f"read reg 0x{addr:02X} (dry-run response 00)")
            return 0x00

        assert self.ser is not None
        self.ser.reset_input_buffer()
        self._send(payload, f"read reg 0x{addr:02X}")
        response = self.ser.read(1)
        if len(response) != 1:
            raise BridgeError(
                "no response byte from the FPGA (timeout). Check the COM port, "
                "the UART cable, and that the bitstream is programmed."
            )
        value = response[0]
        self.out(f"  RX  {value:02X}")
        return value

    # ------------------------------------------------------------------- LED
    def set_leds(self, value: int) -> None:
        value &= 0x0F
        self.write_reg(REG_LED, value, f"LEDs = {value:04b}")

    # ------------------------------------------------------------------- LCD
    def lcd_cmd(self, byte: int) -> None:
        byte &= 0xFF
        delay = LCD_LONG_DELAY if byte in (0x01, 0x02) else LCD_CHAR_DELAY
        self.write_reg(REG_LCD_CMD, byte, f"LCD command 0x{byte:02X}", delay)

    def lcd_data(self, byte: int) -> None:
        byte &= 0xFF
        self.write_reg(REG_LCD_DATA, byte, f"LCD data 0x{byte:02X}", LCD_CHAR_DELAY)

    def lcd_clear(self) -> None:
        self.lcd_cmd(0x01)

    def lcd_home(self) -> None:
        self.lcd_cmd(0x02)

    def lcd_goto(self, ddram_addr: int) -> None:
        self.lcd_cmd(0x80 | (ddram_addr & 0x7F))

    def lcd_show(self, text: str, line: int = 1) -> None:
        """Write text from the start of a line, wrapping at 16 columns."""
        text = text.replace("\\n", "\n")
        if not text:
            return

        line_no = 2 if line == 2 else 1
        self.lcd_goto(LCD_LINE2 if line_no == 2 else LCD_LINE1)
        col = 0
        total = 0

        for part_index, part in enumerate(text.split("\n")):
            if part_index > 0:
                line_no = 3 - line_no
                col = 0
                self.lcd_goto(LCD_LINE2 if line_no == 2 else LCD_LINE1)
            for char in part:
                if char == "\t":
                    char = " "
                code = ord(char)
                if code > 0x7F:
                    self.out(f"  (skipping non-ASCII character {char!r})")
                    continue
                if code < 0x20:
                    self.out(f"  (skipping control character 0x{code:02X})")
                    continue
                if col >= 16:
                    line_no = 3 - line_no
                    col = 0
                    self.lcd_goto(LCD_LINE2 if line_no == 2 else LCD_LINE1)
                self.lcd_data(code)
                col += 1
                total += 1
                if total >= 32:
                    self.out("  (text truncated to the 16x2 LCD size)")
                    return


def clean_text(text: str) -> str:
    text = text.strip()
    if len(text) >= 2 and text[0] == text[-1] and text[0] in "\"'":
        text = text[1:-1]
    return text


# ---------------------------------------------------------------------------
# English command parsing
# ---------------------------------------------------------------------------

HELP = """\
English commands (case-insensitive):
  LEDs
    turn on the leds          turn off the leds
    turn on led 2             turn off led 2
    set leds to 0x5           leds 0x0F

  LCD text (line 1 unless stated)
    write Hello on the lcd
    write World on line 2
    say "Hello\\nWorld"         lcd write Hello
    clear the screen          cursor home
    go to line 2              cursor 5
    lcd cmd 0x80              lcd data 0x41

  Registers
    status                    is the lcd busy
    read 0x04                 read register 5
    write 0x04 0xAB           write register 5 to 171

  Other
    help                      quit
Numbers may be decimal (15), hex (0x0F) or binary (0b1111).
"""

LCD_WRITE_PATTERNS = [
    # write ... on the second line / bottom line / line 2
    (
        re.compile(
            r"^(?:please\s+)?(?:write|print|display|show|put|say)\s+(?P<text>.+?)\s+"
            r"(?:on|to|onto)\s+(?:the\s+)?(?:(?:second|2nd|bottom)\s+line|line\s*2|row\s*2)"
            r"(?:\s+(?:of\s+)?(?:the\s+)?(?:lcd|screen))?$",
            re.IGNORECASE,
        ),
        2,
    ),
    # write ... on the first line / top line / line 1
    (
        re.compile(
            r"^(?:please\s+)?(?:write|print|display|show|put|say)\s+(?P<text>.+?)\s+"
            r"(?:on|to|onto)\s+(?:the\s+)?(?:(?:first|1st|top)\s+line|line\s*1|row\s*1)"
            r"(?:\s+(?:of\s+)?(?:the\s+)?(?:lcd|screen))?$",
            re.IGNORECASE,
        ),
        1,
    ),
    # write ... on the lcd [line 2]
    (
        re.compile(
            r"^(?:please\s+)?(?:write|print|display|show|put|say)\s+(?P<text>.+?)\s+"
            r"(?:on|to|onto)\s+(?:the\s+)?(?:lcd|screen|display)"
            r"(?:\s+(?:line|row)\s*(?P<line>[12]))?$",
            re.IGNORECASE,
        ),
        None,
    ),
    # "line 2: Hello" / "second line Hello"
    (
        re.compile(
            r"^(?:lcd\s+)?(?:(?:second|2nd)\s+line|line\s*2|row\s*2)\s*[:=\-]?\s*(?P<text>.+)$",
            re.IGNORECASE,
        ),
        2,
    ),
    # "line 1: Hello" / "first line Hello"
    (
        re.compile(
            r"^(?:lcd\s+)?(?:(?:first|1st)\s+line|line\s*1|row\s*1)\s*[:=\-]?\s*(?P<text>.+)$",
            re.IGNORECASE,
        ),
        1,
    ),
    # write Hello  (defaults to line 1)
    (
        re.compile(
            r"^(?:please\s+)?(?:write|print|display|show|put|say)\s+(?P<text>.+)$",
            re.IGNORECASE,
        ),
        1,
    ),
]


def _word_to_line(word: str) -> int:
    return 2 if word.lower() in ("2", "second", "2nd", "bottom") else 1


def _handle_lcd_prefix(rest: str, bridge: Bridge) -> bool:
    """Handle sub-commands after a leading 'lcd' or 'screen'."""
    low = " ".join(rest.split()).lower()
    raw = rest.strip()

    if low in ("clear", "cls", "clear screen", "clear display"):
        bridge.lcd_clear()
        return True
    if low in ("home", "cursor home", "return home", "go home", "reset cursor"):
        bridge.lcd_home()
        return True
    if low in ("status", "busy", "ready"):
        report_lcd_status(bridge)
        return True

    m = re.fullmatch(rf"(?:cmd|command|raw|send)\s+(?P<value>{INT})", low)
    if m:
        bridge.lcd_cmd(parse_int(m.group("value")))
        return True

    m = re.fullmatch(rf"(?:data|char|byte)\s+(?P<value>{INT})", low)
    if m:
        bridge.lcd_data(parse_int(m.group("value")))
        return True

    m = re.fullmatch(
        r"(?:go\s+to\s+|move\s+to\s+|goto\s+)?(?:line\s*([12])|(first|second|top|bottom)\s+line)",
        low,
    )
    if m:
        line = int(m.group(1)) if m.group(1) else _word_to_line(m.group(2))
        bridge.lcd_goto(LCD_LINE2 if line == 2 else LCD_LINE1)
        return True

    m = re.fullmatch(
        rf"(?:cursor|move|goto|go\s+to|position|pos)\s+(?:to\s+)?(?:position\s+|pos\s+)?(?P<value>{INT})",
        low,
    )
    if m:
        pos = parse_int(m.group("value"))
        bridge.lcd_goto(pos if pos <= 0x7F else pos & 0x7F)
        return True

    # lcd line 2 Hello / lcd line 2: Hello
    m = re.fullmatch(
        r"(?:(?:second|2nd)\s+line|line\s*2|row\s*2)\s*[:=\-]?\s*(?P<text>.*)",
        raw,
        re.IGNORECASE,
    )
    if m:
        text = clean_text(m.group("text"))
        if text:
            bridge.lcd_show(text, line=2)
        else:
            bridge.lcd_goto(LCD_LINE2)
        return True

    m = re.fullmatch(
        r"(?:(?:first|1st)\s+line|line\s*1|row\s*1)\s*[:=\-]?\s*(?P<text>.*)",
        raw,
        re.IGNORECASE,
    )
    if m:
        text = clean_text(m.group("text"))
        if text:
            bridge.lcd_show(text, line=1)
        else:
            bridge.lcd_goto(LCD_LINE1)
        return True

    m = re.fullmatch(
        r"(?:write|print|display|show|put|say|text)\s+(?P<text>.+)", raw, re.IGNORECASE
    )
    if m:
        text = clean_text(m.group("text"))
        # "write Hello on line 2" also accepted after the lcd prefix.
        m2 = re.fullmatch(
            r"(?P<text>.+?)\s+(?:on|to|onto)\s+(?:the\s+)?"
            r"(?:(?:second|2nd|bottom)\s+line|line\s*2|row\s*2)",
            text,
            re.IGNORECASE,
        )
        if m2:
            bridge.lcd_show(clean_text(m2.group("text")), line=2)
        else:
            bridge.lcd_show(text, line=1)
        return True

    # Anything else after "lcd" is treated as text: "lcd Hello".
    bridge.lcd_show(clean_text(raw), line=1)
    return True


def report_lcd_status(bridge: Bridge) -> None:
    value = bridge.read_reg(REG_STATUS)
    if value & 0x01:
        bridge.out("  -> LCD is busy")
    else:
        bridge.out("  -> LCD is ready")


def _led_all_on(low: str) -> bool:
    pattern = (
        r"^(?:please\s+)?(?:"
        r"(?:turn|switch|power)\s+on\s+(?:(?:the|all)\s+)*(?:leds?|lights?)"
        r"|(?:turn|switch|power)\s+(?:(?:the|all)\s+)*(?:leds?|lights?)\s+on"
        r"|(?:enable|activate|light\s+up)\s+(?:(?:the|all)\s+)*(?:leds?|lights?)"
        r"|(?:(?:all|the)\s+)*(?:leds?|lights?)\s+(?:on|up)"
        r")(?:\s+please)?$"
    )
    return re.fullmatch(pattern, low) is not None


def _led_all_off(low: str) -> bool:
    pattern = (
        r"^(?:please\s+)?(?:"
        r"(?:turn|switch|power)\s+off\s+(?:(?:the|all)\s+)*(?:leds?|lights?)"
        r"|(?:turn|switch|power)\s+(?:(?:the|all)\s+)*(?:leds?|lights?)\s+off"
        r"|(?:disable|deactivate)\s+(?:(?:the|all)\s+)*(?:leds?|lights?)"
        r"|(?:(?:all|the)\s+)*(?:leds?|lights?)\s+(?:off|down)"
        r")(?:\s+please)?$"
    )
    return re.fullmatch(pattern, low) is not None


def handle_command(line: str, bridge: Bridge) -> bool:
    """Process one English command. Returns False when the user wants to quit."""
    raw = line.strip()
    if not raw:
        return True
    low = " ".join(raw.split()).lower()

    # ------------------------------------------------------------ meta
    if low in ("quit", "exit", "q"):
        return False
    if low in ("help", "?", "commands"):
        bridge.out(HELP)
        return True

    # ------------------------------------------------------- lcd prefix
    m = re.match(r"^(?:lcd|screen)\s+(.+)$", raw, re.IGNORECASE)
    if m:
        return _handle_lcd_prefix(m.group(1), bridge)

    # ------------------------------------------------- clear / home
    if re.fullmatch(
        r"(?:please\s+)?(?:clear|cls)(?:\s+(?:the\s+)?(?:lcd|screen|display))?(?:\s+please)?",
        low,
    ) or re.search(r"\bclear\s+(?:the\s+)?(?:lcd|screen|display)\b", low):
        bridge.lcd_clear()
        return True

    if (
        re.fullmatch(
            r"(?:please\s+)?(?:go\s+)?home(?:\s+(?:the\s+)?(?:lcd|screen|cursor|display))?(?:\s+please)?",
            low,
        )
        or re.search(r"\b(?:return|go|cursor)\s+home\b", low)
        or re.search(r"\bhome\s+(?:the\s+)?(?:lcd|screen|cursor)\b", low)
    ):
        bridge.lcd_home()
        return True

    # ---------------------------------------------------------- status
    if (
        low in ("status", "lcd status", "screen status", "display status", "read status")
        or re.search(r"\bis\s+(?:the\s+)?(?:lcd|screen|display)\s+busy\b", low)
        or re.search(r"\bread\s+(?:the\s+)?(?:lcd\s+|screen\s+)?status\b", low)
    ):
        report_lcd_status(bridge)
        return True

    # --------------------------------------------- go to a line / cursor
    m = re.fullmatch(
        r"(?:go\s+to\s+|move\s+to\s+|switch\s+to\s+|select\s+|on\s+)?(?:the\s+)?"
        r"(?:(first|second|top|bottom|1st|2nd)\s+line|line\s*(1|2))"
        r"(?:\s+(?:of\s+)?(?:the\s+)?(?:lcd|screen))?",
        low,
    )
    if m:
        word = m.group(1) or m.group(2)
        line = _word_to_line({"1st": "1", "2nd": "2"}.get(word, word))
        bridge.lcd_goto(LCD_LINE2 if line == 2 else LCD_LINE1)
        return True

    m = re.fullmatch(
        rf"(?:set\s+|move\s+)?(?:the\s+)?cursor\s+(?:to\s+)?(?:position\s+|pos\s+)?(?P<value>{INT})",
        low,
    )
    if m:
        bridge.lcd_goto(parse_int(m.group("value")))
        return True

    # -------------------------------------------------- raw register I/O
    m = re.fullmatch(
        rf"(?:read|peek)\s+(?:from\s+)?(?:reg(?:ister)?\s*|addr(?:ess)?\s*)?(?P<addr>{INT})",
        low,
    )
    if m:
        addr = parse_int(m.group("addr"))
        value = bridge.read_reg(addr)
        extra = ""
        if addr == REG_STATUS:
            extra = "  (LCD busy)" if value & 1 else "  (LCD ready)"
        elif addr == REG_LED:
            extra = f"  (LEDs = {value & 0x0F:04b})"
        bridge.out(f"  -> reg 0x{addr:02X} = 0x{value:02X}{extra}")
        return True

    m = re.fullmatch(
        rf"(?:write|poke|set)\s+(?:reg(?:ister)?\s*|addr(?:ess)?\s*)?(?P<addr>{INT})"
        rf"\s*(?:=|to|,)?\s*(?P<data>{INT})",
        low,
    )
    if m:
        addr = parse_int(m.group("addr"))
        data = parse_int(m.group("data"))
        bridge.write_reg(addr, data)
        return True

    # ------------------------------------------------------------- LEDs
    m = re.fullmatch(
        r"(?:please\s+)?(?:turn\s+on|switch\s+on|enable|activate)\s+(?:the\s+)?led\s*([1-4])(?:\s+please)?",
        low,
    )
    if not m:
        m = re.fullmatch(
            r"(?:please\s+)?(?:(?:the\s+)?led\s*([1-4])\s+(?:on|up))(?:\s+please)?",
            low,
        )
    if m:
        bit = int(m.group(1)) - 1
        if bridge.dry_run:
            bridge.out("  (LED readback skipped in dry-run; assuming current LEDs = 0)")
            current = 0
        else:
            current = bridge.read_reg(REG_LED) & 0x0F
        bridge.set_leds(current | (1 << bit))
        return True

    m = re.fullmatch(
        r"(?:please\s+)?(?:turn\s+off|switch\s+off|disable|deactivate)\s+(?:the\s+)?led\s*([1-4])(?:\s+please)?",
        low,
    )
    if not m:
        m = re.fullmatch(
            r"(?:please\s+)?(?:(?:the\s+)?led\s*([1-4])\s+(?:off|down))(?:\s+please)?",
            low,
        )
    if m:
        bit = int(m.group(1)) - 1
        if bridge.dry_run:
            bridge.out("  (LED readback skipped in dry-run; assuming current LEDs = 0xF)")
            current = 0x0F
        else:
            current = bridge.read_reg(REG_LED) & 0x0F
        bridge.set_leds(current & ~(1 << bit))
        return True

    if _led_all_on(low):
        bridge.set_leds(0x0F)
        return True

    if _led_all_off(low):
        bridge.set_leds(0x00)
        return True

    m = re.fullmatch(
        rf"(?:set\s+)?(?:(?:the|all)\s+)?(?:leds|lights)(?:\s+(?:to|pattern|value|=|to\s+pattern))?\s+(?P<value>{INT})(?:\s+please)?",
        low,
    )
    if m:
        bridge.set_leds(parse_int(m.group("value")))
        return True

    # --------------------------------------------------------- LCD text
    for pattern, default_line in LCD_WRITE_PATTERNS:
        match = pattern.fullmatch(raw)
        if not match:
            continue
        groups = match.groupdict()
        line = int(groups["line"]) if groups.get("line") else default_line
        text = clean_text(groups["text"])
        if text:
            bridge.lcd_show(text, line=2 if line == 2 else 1)
            return True

    bridge.out(f"I didn't understand: {raw!r}")
    bridge.out("Type 'help' to see the supported English commands.")
    return True


# ---------------------------------------------------------------------------
# Serial port handling / CLI
# ---------------------------------------------------------------------------

def _port_sort_key(device: str):
    digits = re.sub(r"\D", "", device)
    return (int(digits) if digits else 0, device)


def choose_port(port: str | None, prompt: bool) -> str:
    if port:
        return port
    ports = sorted(list_ports.comports(), key=lambda p: _port_sort_key(p.device))
    if not ports:
        raise BridgeError(
            "No serial ports found. Connect the AC701 USB-UART cable and check "
            "Device Manager (Ports -> Silicon Labs CP210x ... COMx)."
        )
    if len(ports) == 1:
        chosen = ports[0]
        print(f"Using {chosen.device} ({chosen.description})")
        return chosen.device

    print("Available serial ports:")
    for index, item in enumerate(ports, 1):
        print(f"  [{index}] {item.device} - {item.description}")
    if not prompt:
        raise BridgeError("Several serial ports found; pass --port COMx.")
    answer = input(f"Select port [1-{len(ports)}] or type a port name: ").strip()
    if answer.isdigit() and 1 <= int(answer) <= len(ports):
        return ports[int(answer) - 1].device
    if answer:
        return answer
    raise BridgeError("No port selected.")


def open_bridge(args) -> Bridge:
    if args.dry_run:
        print("Dry run: no serial port is opened; UART frames are printed only.")
        return Bridge(dry_run=True)

    if serial is None:
        raise BridgeError(
            "pyserial is not available. Either run with --dry-run or install it:\n"
            "  python -m pip install pyserial"
        )
    port = choose_port(args.port, prompt=True)
    try:
        ser = serial.Serial(
            port=port,
            baudrate=args.baud,
            bytesize=serial.EIGHTBITS,
            parity=serial.PARITY_NONE,
            stopbits=serial.STOPBITS_ONE,
            timeout=1.0,
            write_timeout=1.0,
        )
    except serial.SerialException as exc:
        raise BridgeError(f"Could not open {port}: {exc}") from exc

    print(
        f"Opened {port} at {args.baud} 8N1; waiting {STARTUP_DELAY * 1000:.0f} ms "
        "for PLL lock and LCD initialisation..."
    )
    time.sleep(STARTUP_DELAY)
    ser.reset_input_buffer()
    return Bridge(ser=ser)


def interactive(bridge: Bridge) -> int:
    print("UART Register Bridge - English command prompt.")
    print("Examples: 'turn on the leds', 'write Hello on the lcd', 'clear screen', 'status'.")
    print("Type 'help' for all commands, 'quit' to exit.")
    while True:
        try:
            line = input("bridge> ")
        except (EOFError, KeyboardInterrupt):
            print()
            return 0
        if not line.strip():
            continue
        try:
            if handle_command(line, bridge) is False:
                return 0
        except BridgeError as exc:
            print(f"Error: {exc}")
        except KeyboardInterrupt:
            print("\n(interrupted)")


def main(argv=None) -> int:
    parser = argparse.ArgumentParser(
        description="Send English commands to the AC701 UART Register Bridge over UART.",
        formatter_class=argparse.RawDescriptionHelpFormatter,
        epilog=(
            "Examples:\n"
            "  python uart_bridge.py --port COM5 \"turn on the leds\"\n"
            "  python uart_bridge.py --port COM5 \"write Hello on the lcd\"\n"
            "  python uart_bridge.py --port COM5 \"write World on line 2\"\n"
            "  python uart_bridge.py --port COM5 status\n"
            "  python uart_bridge.py --port COM5\n"
            "  python uart_bridge.py --dry-run \"clear screen\"\n"
        ),
    )
    parser.add_argument("--port", "-p", help="serial port (for example COM5); auto-detected if omitted")
    parser.add_argument("--baud", type=int, default=BAUD, help=f"baud rate (default {BAUD})")
    parser.add_argument(
        "--dry-run",
        "-n",
        action="store_true",
        help="convert commands and print the UART hex frames without opening a port",
    )
    parser.add_argument(
        "command",
        nargs="*",
        help="English command to send (omit for interactive mode)",
    )
    args = parser.parse_args(argv)

    command_text = " ".join(args.command).strip()
    if command_text.lower() in ("help", "?", "commands"):
        print(HELP)
        return 0
    if command_text.lower() in ("quit", "exit", "q"):
        return 0

    try:
        bridge = open_bridge(args)
        if command_text:
            handle_command(command_text, bridge)
            return 0
        return interactive(bridge)
    except BridgeError as exc:
        print(f"Error: {exc}", file=sys.stderr)
        return 1
    except KeyboardInterrupt:
        print("\nInterrupted.", file=sys.stderr)
        return 130
    finally:
        if "bridge" in locals() and getattr(bridge, "ser", None) is not None:
            try:
                bridge.ser.close()
            except Exception:
                pass


if __name__ == "__main__":
    raise SystemExit(main())
