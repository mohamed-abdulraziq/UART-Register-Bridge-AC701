`timescale 1ns / 1ps

// -----------------------------------------------------------------------------
// UART register bridge - AC701 top level (xc7a200tfbg676-2)
//
// Clock domains (from clk_wiz_0 instance u_clk_wiz):
//   clk_a = 100 MHz : UART RX, FIFO a2b write side, UART TX, FIFO b2a read side
//   clk_b =  70 MHz : FIFO a2b read side, cmd_parser, reg_file, LEDs, LCD,
//                     FIFO b2a write side
// The two domains only exchange data through the asynchronous FIFOs.
//
// Register map (8-bit registers):
//   0x00  LED       bits [3:0] -> DS2..DS5 (active high), full byte read back
//   0x01  LCD data  write sends the byte to the LCD with RS = 1
//   0x02  LCD cmd   write sends the byte to the LCD with RS = 0
//   0x03  status    read only: {7'b0, lcd_busy}
//   0x04..0x0F      general purpose read/write registers
//
// LCD writes issued while lcd_busy = 1 (status bit 0) are ignored; the byte is
// still stored in the register file.
//
// UART protocol (115200 8N1):
//   write : 0x01, ADDR, DATA
//   read  : 0x02, ADDR   -> response byte (0xEE for an out-of-range address)
// -----------------------------------------------------------------------------
module uart_register_bridge (
    input  logic       sys_clk_p,   // R3 : 200 MHz differential system clock
    input  logic       sys_clk_n,   // P3
    input  logic       cpu_reset,   // U4 : CPU_RESET pushbutton, active high
    input  logic       uart_rx,     // T19: USB-UART RX (FPGA input)
    output logic       uart_tx,     // U19: USB-UART TX (FPGA output)
    output logic [3:0] led,         // M26, T24, T25, R26 (active high)
    output logic [3:0] lcd_data,    // L22, M25, M24, L25 = DB7..DB4
    output logic       lcd_rs,      // L23
    output logic       lcd_rw,      // L24 (tied low)
    output logic       lcd_en       // L20
);

    localparam int unsigned CLK_A_HZ    = 100_000_000;
    localparam int unsigned CLK_B_HZ    = 70_000_000;
    localparam int unsigned BAUD        = 115200;
    localparam int unsigned RX_PRESCALE = 16;
    localparam int unsigned DATA_WIDTH  = 8;
    localparam int unsigned FIFO1_WIDTH = 9;    // {err, data}  a2b
    localparam int unsigned FIFO2_WIDTH = 8;    // response     b2a
    localparam int unsigned REG_DEPTH   = 16;
    localparam int unsigned ADDR_WIDTH  = 3;    // 8-entry FIFOs
    localparam logic [7:0]  ERR_BYTE    = 8'hEE;

    // ------------------------------------------------------------------
    // Clock generation: 200 MHz differential -> clk_a 100 MHz, clk_b 70 MHz
    // ------------------------------------------------------------------
    logic clk_a, clk_b, pll_locked;

    clk_wiz_0 u_clk_wiz (
        .clk_in1_p (sys_clk_p),
        .clk_in1_n (sys_clk_n),
        .reset     (cpu_reset),
        .clk_out1  (clk_a),
        .clk_out2  (clk_b),
        .locked    (pll_locked)
    );

    // ------------------------------------------------------------------
    // Reset synchronisers (async assert, sync release per clock domain)
    // ------------------------------------------------------------------
    logic arst_n, rst_a_n, rst_b_n;
    assign arst_n = ~cpu_reset & pll_locked;

    Reset_Sync u_rst_a (
        .clk        (clk_a),
        .rst_n      (arst_n),
        .sync_rst_n (rst_a_n)
    );

    Reset_Sync u_rst_b (
        .clk        (clk_b),
        .rst_n      (arst_n),
        .sync_rst_n (rst_b_n)
    );

    // ------------------------------------------------------------------
    // clk_a domain: UART RX (115200 8N1)
    // ------------------------------------------------------------------
    logic [7:0] rx_data;
    logic       rx_valid;
    logic       rx_par_err, rx_stop_err, rx_start_err;
    logic       rx_frame_err, rx_frame_done;

    uart_rx #(
        .CLK_HZ     (CLK_A_HZ),
        .BAUD       (BAUD),
        .PRESCALE   (RX_PRESCALE),
        .DATA_WIDTH (DATA_WIDTH)
    ) u_uart_rx (
        .clk          (clk_a),
        .rst_n        (rst_a_n),
        .par_en       (1'b0),
        .par_typ      (1'b0),
        .rx_in        (uart_rx),
        .p_data       (rx_data),
        .data_valid   (rx_valid),
        .parity_error (rx_par_err),
        .stop_error   (rx_stop_err),
        .start_error  (rx_start_err)
    );

    // One FIFO entry per received frame: {frame_error, data[7:0]}.
    // rx_valid is only set for error-free frames; parity/stop errors pulse
    // separately, so both cases are combined here. A start glitch produces
    // start_error only and no FIFO entry.
    assign rx_frame_err  = rx_par_err | rx_stop_err;
    assign rx_frame_done = rx_valid | rx_frame_err;

    // ------------------------------------------------------------------
    // FIFO a2b : UART RX (clk_a) -> cmd_parser (clk_b), 9-bit
    // ------------------------------------------------------------------
    logic       a2b_full, a2b_empty, a2b_rd_en;
    logic [8:0] a2b_rdata;

    async_fifo #(
        .DATA_WIDTH (FIFO1_WIDTH),
        .ADDR_WIDTH (ADDR_WIDTH)
    ) u_fifo_a2b (
        .w_clk   (clk_a),
        .w_rst_n (rst_a_n),
        .w_inc   (rx_frame_done),
        .w_data  ({rx_frame_err, rx_data}),
        .w_full  (a2b_full),
        .r_clk   (clk_b),
        .r_rst_n (rst_b_n),
        .r_inc   (a2b_rd_en),
        .r_data  (a2b_rdata),
        .r_empty (a2b_empty)
    );

    // ------------------------------------------------------------------
    // clk_b domain: command parser + register file
    // ------------------------------------------------------------------
    logic [7:0] reg_rdata;
    logic       reg_wr_en;
    logic [3:0] reg_addr, reg_raddr;
    logic [7:0] reg_wdata;
    logic       resp_full, resp_wr_en;
    logic [7:0] resp_data;

    cmd_parser #(
        .FIFO1_WIDTH (FIFO1_WIDTH),
        .FIFO2_WIDTH (FIFO2_WIDTH),
        .REG_DEPTH   (REG_DEPTH),
        .ERR_BYTE    (ERR_BYTE)
    ) u_parser (
        .clk        (clk_b),
        .rst_n      (rst_b_n),
        .rx_data    (a2b_rdata),
        .rx_empty   (a2b_empty),
        .rx_rd_en   (a2b_rd_en),
        .reg_rdata  (reg_rdata),
        .reg_wr_en  (reg_wr_en),
        .reg_addr   (reg_addr),
        .reg_wdata  (reg_wdata),
        .reg_raddr  (reg_raddr),
        .resp_full  (resp_full),
        .resp_wr_en (resp_wr_en),
        .resp_data  (resp_data)
    );

    // 0x03 is a read-only status register: writes to it are dropped.
    logic [7:0] rf_rdata;
    logic       rf_wr_en;
    logic       lcd_busy;

    assign rf_wr_en = reg_wr_en & (reg_addr != 4'h3);

    reg_file #(
        .DATA_WIDTH (FIFO2_WIDTH),
        .DEPTH      (REG_DEPTH)
    ) u_reg_file (
        .clk    (clk_b),
        .rst_n  (rst_b_n),
        .w_en   (rf_wr_en),
        .w_addr (reg_addr),
        .r_addr (reg_raddr),
        .w_data (reg_wdata),
        .r_data (rf_rdata)
    );

    // Status read: {7'b0, lcd_busy}; all other addresses come from reg_file.
    assign reg_rdata = (reg_raddr == 4'h3) ? {7'b0, lcd_busy} : rf_rdata;

    // ------------------------------------------------------------------
    // LEDs (DS2..DS5, active high): low nibble of register 0x00
    // ------------------------------------------------------------------
    logic [7:0] led_reg;

    always_ff @(posedge clk_b or negedge rst_b_n) begin
        if (!rst_b_n)                              led_reg <= 8'h00;
        else if (reg_wr_en && (reg_addr == 4'h0))  led_reg <= reg_wdata;
    end

    assign led = led_reg[3:0];

    // ------------------------------------------------------------------
    // LCD (HD44780 4-bit): write 0x01 = data (RS=1), 0x02 = command (RS=0)
    // A write while lcd_busy = 1 is ignored.
    // ------------------------------------------------------------------
    logic       lcd_start;
    logic       lcd_rs_in;
    logic [7:0] lcd_byte;

    assign lcd_start = reg_wr_en & ((reg_addr == 4'h1) | (reg_addr == 4'h2)) & ~lcd_busy;
    assign lcd_rs_in = (reg_addr == 4'h1);
    assign lcd_byte  = reg_wdata;

    lcd_hd44780 #(
        .CLK_HZ (CLK_B_HZ)
    ) u_lcd (
        .clk      (clk_b),
        .rst_n    (rst_b_n),
        .start    (lcd_start),
        .rs_in    (lcd_rs_in),
        .data_in  (lcd_byte),
        .busy     (lcd_busy),
        .lcd_rs   (lcd_rs),
        .lcd_data (lcd_data),
        .lcd_en   (lcd_en)
    );

    assign lcd_rw = 1'b0;

    // ------------------------------------------------------------------
    // FIFO b2a : cmd_parser responses (clk_b) -> UART TX (clk_a), 8-bit
    // ------------------------------------------------------------------
    logic       b2a_full, b2a_empty;
    logic [7:0] b2a_rdata;
    logic       tx_valid, tx_busy;

    assign resp_full = b2a_full;

    async_fifo #(
        .DATA_WIDTH (FIFO2_WIDTH),
        .ADDR_WIDTH (ADDR_WIDTH)
    ) u_fifo_b2a (
        .w_clk   (clk_b),
        .w_rst_n (rst_b_n),
        .w_inc   (resp_wr_en),
        .w_data  (resp_data),
        .w_full  (b2a_full),
        .r_clk   (clk_a),
        .r_rst_n (rst_a_n),
        .r_inc   (tx_valid),
        .r_data  (b2a_rdata),
        .r_empty (b2a_empty)
    );

    // Pop one response byte per idle TX frame (tx_valid is high for one clk_a
    // cycle; tx_busy goes high on the following cycle).
    assign tx_valid = ~b2a_empty & ~tx_busy;

    uart_tx #(
        .CLK_HZ     (CLK_A_HZ),
        .BAUD       (BAUD),
        .DATA_WIDTH (DATA_WIDTH)
    ) u_uart_tx (
        .clk        (clk_a),
        .rst_n      (rst_a_n),
        .par_en     (1'b0),
        .par_typ    (1'b0),
        .p_data     (b2a_rdata),
        .data_valid (tx_valid),
        .tx_out     (uart_tx),
        .busy       (tx_busy)
    );

endmodule
