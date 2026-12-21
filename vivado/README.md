# Vivado 2018.2 build - AC701 UART register bridge

Target part: `xc7a200tfbg676-2` (Artix-7 AC701).

## Rebuild

From this `vivado/` folder:

```bat
run_build.bat
```

`run_build.bat` locates Vivado from the `VIVADO` environment variable (full
path to `vivado.bat`), then `XILINX_VIVADO`, then `PATH`. It calls Vivado in
batch mode with `build_bitstream.tcl`. The script starts from a clean
`project/` folder and runs:

1. `create_project uart_register_bridge` for `xc7a200tfbg676-2`.
2. Adds the canonical RTL (TX, RX, synchronizers, FIFOs, parser, register file,
   LCD driver, top) and the pre-generated `ip/clk_wiz_0/clk_wiz_0.xci`.
3. Generates the IP output products, synthesizes `clk_wiz_0` out of context,
   then synthesizes the top level.
4. Runs implementation through `write_bitstream`.
5. Opens `impl_1`, applies reviewed CDC waivers and writes all reports.
6. Checks timing, DRC and remaining CDC violations, then copies the bitstream to
   `out/uart_register_bridge.bit`.

The simulation-only `sim/clk_wiz_0_model.sv` is not part of the Vivado project;
synthesis and implementation use the real Xilinx IP `clk_wiz_0.xci`.

## Outputs

| Path | Contents |
|---|---|
| `project/` | Generated Vivado project and run directories (recreated on each build) |
| `out/uart_register_bridge.bit` | AC701 bitstream |
| `reports/timing_summary.rpt`, `timing_max_paths.rpt`, `timing_min_paths.rpt` | Setup/hold/pulse-width timing results |
| `reports/clocks.rpt`, `clock_interaction.rpt`, `clock_utilization.rpt` | Clock tree and domain interaction |
| `reports/check_timing.rpt` | Unconstrained paths / missing I/O constraints |
| `reports/cdc_raw.rpt` | Raw unwaived CDC report |
| `reports/cdc.rpt`, `cdc_summary.rpt`, `cdc_waivers.rpt` | CDC after reviewed waivers + waiver list |
| `reports/drc.rpt`, `methodology.rpt`, `route_status.rpt` | DRC / methodology / routing status |
| `reports/utilization.rpt`, `power.rpt`, `io.rpt` | Resource, power and pin reports |
| `../constraints/cdc_waivers.xdc` (`constraints/` at project root) | Reviewed waivers for the asynchronous FIFO crossings |

Committed reports are the original post-route results with the workstation
hostname and absolute build paths replaced by generic values; timing, CDC,
DRC, and utilization data are unchanged.

## Reference build results

| Check | Result |
|---|---|
| Timing (min/max) | WNS = +0.693 ns, TNS = 0.000 ns, WHS = +0.120 ns, THS = 0.000 ns, WPWS = +1.100 ns; all user constraints met |
| Clocks | 200 MHz `sys_clk` -> MMCM 100 MHz (`clk_out1`, 10.000 ns) and 70 MHz (`clk_out2`, 14.286 ns); CLKOUT0/CLKOUT1 asynchronous groups applied |
| CDC | Raw report: 8 `CDC-1` Critical endpoints, 4 `CDC-6` Warning rows (16 endpoints), 21 `CDC-15` Warning endpoints, 3 Info; after waiving the reviewed async-FIFO crossings: 0 Critical/Warning, 3 Info (reset / `uart_rx` synchronizers) |
| DRC | 0 violations |
| Routing | 760/760 routable nets fully routed, 0 routing errors |
| Utilization | 376 LUTs, 461 FFs, 0 BRAM, 0 DSP |
| Power (vectorless estimate) | 0.284 W total (0.136 W dynamic, 0.148 W static), junction 25.5 C |
| Bitstream | `out/uart_register_bridge.bit` generated successfully |

### CDC waivers

The async FIFOs cross clock domains using Gray-coded pointers synchronized by
2FF `ASYNC_REG` chains. Vivado reports the FIFO RAM data/pointer crossings as
generic CDC structures (`CDC-1`, `CDC-6`, `CDC-15`); these 33 endpoints are
waived in `constraints/cdc_waivers.xdc`. The raw report is kept separately as
`reports/cdc_raw.rpt`. The remaining 3 Info items are the reset synchronizers
(`CDC-9`) and the `uart_rx` input 2FF synchronizer (`CDC-3`).

### Known Vivado notes

* `create_clock` in `constraints/ac701.xdc` names the 200 MHz input clock
  `sys_clk` and overrides the equivalent auto-generated clock from the
  `clk_wiz_0` IP XDC. Vivado emits Critical Warning `Constraints 18-1056/18-1055`
  and methodology `XDCC-7` for this intentional override; the resulting clock is
  200 MHz with 0.050 ns input jitter.
* During top-level synthesis the out-of-context IP does not yet expose
  `u_clk_wiz/inst/mmcm_adv_inst/CLKOUT0/1`, so `Vivado 12-508` is emitted for the
  pin-based clock/output-delay constraints in that pass. In implementation the
  hierarchy exists and the constraints apply: `report_clock_interaction` shows
  `Asynchronous Groups` for the two clocks and `check_timing` reports 0 missing
  output delays.
* Methodology reports 3 warnings: `LUTAR-1` (combined reset LUT
  `~cpu_reset & pll_locked` driving the reset synchronizer clear pins),
  `TIMING-9` (async FIFO memory crossing covered by the clock groups/CDC
  waivers), and `XDCC-7` (the intentional clock override above). No Critical
  methodology or DRC issues are reported.
