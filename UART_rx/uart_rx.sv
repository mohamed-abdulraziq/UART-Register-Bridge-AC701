`timescale 1ns / 1ps

module uart_rx #(
    parameter int unsigned CLK_HZ     = 100_000_000,
    parameter int unsigned BAUD       = 115200,
    parameter int unsigned PRESCALE   = 16,
    parameter int unsigned DATA_WIDTH = 8
)(
    input  logic                  clk,
    input  logic                  rst_n,
    input  logic                  par_en,
    input  logic                  par_typ,
    input  logic                  rx_in,
    output logic [DATA_WIDTH-1:0] p_data,
    output logic                  data_valid,
    output logic                  parity_error,
    output logic                  stop_error,
    output logic                  start_error
);

    // ------------------------------------------------------------------
    // Reset Synchronizer
    // ------------------------------------------------------------------
    logic sync_rst_n;
    
    Reset_Sync u_rst_sync (
        .clk        (clk),
        .rst_n      (rst_n),
        .sync_rst_n (sync_rst_n)
    );

    // ------------------------------------------------------------------
    // RX input Synchronizer
    // ------------------------------------------------------------------
    logic sync_data;
    
    in_sync u_in_sync (
        .clk        (clk),
        .rst_n      (sync_rst_n),
        .raw_data   (rx_in),
        .sync_data  (sync_data)
    );

    // ------------------------------------------------------------------
    // RX tick generator
    // ------------------------------------------------------------------
    logic sample_tick;
    
    tick_gen #(
        .CLK_HZ   (CLK_HZ),
        .BAUD     (BAUD),
        .PRESCALE (PRESCALE)
    ) u_tick_gen (
        .clk           (clk),
        .rst_n         (sync_rst_n),
        .sample_tick   (sample_tick)
    );

    // ------------------------------------------------------------------
    // Oversampling counter
    // ------------------------------------------------------------------
    logic [$clog2(PRESCALE)-1:0]   edge_cnt;
    logic [$clog2(DATA_WIDTH)-1:0] bit_cnt;
    logic                          cnt_clr;
    logic                          cnt_data;

    counter #(
        .prescale   (PRESCALE),
        .DATA_WIDTH (DATA_WIDTH)
    ) u_counter (
        .clk      (clk),
        .rst_n    (sync_rst_n),
        .en       (sample_tick),
        .clr      (cnt_clr),
        .data     (cnt_data),
        .edge_cnt (edge_cnt),
        .bit_cnt  (bit_cnt)
    );

    // ------------------------------------------------------------------
    // Majority-of-three sampler
    // ------------------------------------------------------------------
    logic sampl_bit;
    logic valid_bit;

    data_sampl #(
        .prescale (PRESCALE)
    ) u_sampler (
        .clk          (clk),
        .rst_n        (sync_rst_n),
        .edge_cnt     (edge_cnt),
        .dat_sampl_en (sample_tick),
        .RX_in        (sync_data),
        .sampl_bit    (sampl_bit),
        .valid_bit    (valid_bit)
    );

    // ------------------------------------------------------------------
    // Frame receiver
    // ------------------------------------------------------------------
    rx_fsm #(
        .prescale   (PRESCALE),
        .DATA_WIDTH (DATA_WIDTH)
    ) u_rx_fsm (
        .clk            (clk),
        .rst_n          (sync_rst_n),
        .sample_tick    (sample_tick),
        .rx_sync        (sync_data),
        .par_en         (par_en),
        .par_typ        (par_typ),
        .sampl_bit      (sampl_bit),
        .valid_bit      (valid_bit),
        .edge_cnt       (edge_cnt),
        .bit_cnt        (bit_cnt),
        .clr            (cnt_clr),
        .data_st_flag   (cnt_data),
        .p_data         (p_data),
        .data_valid     (data_valid),
        .parity_error   (parity_error),
        .stop_error     (stop_error),
        .start_error    (start_error)
    );

endmodule
