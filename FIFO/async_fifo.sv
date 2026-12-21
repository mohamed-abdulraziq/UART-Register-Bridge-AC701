`timescale 1ns / 1ps

// -----------------------------------------------------------------------------
// Asynchronous FIFO (dual clock).
//
//   write domain : w_clk  - w_inc / w_data / w_full
//   read  domain : r_clk  - r_inc / r_data / r_empty
//
// Each pointer crosses to the other domain through a 2-flop synchronizer.
// DEPTH = 2**ADDR_WIDTH, ADDR_WIDTH must be >= 2.
// -----------------------------------------------------------------------------
module async_fifo #(
    parameter int unsigned DATA_WIDTH = 8,
    parameter int unsigned ADDR_WIDTH = 3
)(
    // write domain
    input  logic                  w_clk,
    input  logic                  w_rst_n,
    input  logic                  w_inc,
    input  logic [DATA_WIDTH-1:0] w_data,
    output logic                  w_full,
    // read domain
    input  logic                  r_clk,
    input  logic                  r_rst_n,
    input  logic                  r_inc,
    output logic [DATA_WIDTH-1:0] r_data,
    output logic                  r_empty
);

    localparam int unsigned PTR_WIDTH = ADDR_WIDTH + 1;

    logic [PTR_WIDTH-1:0]   w_ptr_gray, r_ptr_gray;
    logic [PTR_WIDTH-1:0]   w_ptr_gray_sync, r_ptr_gray_sync;
    logic [ADDR_WIDTH-1:0]  w_addr, r_addr;
    logic                   w_en;

    // Pointer synchronizers (write -> read, read -> write).
    df_sync #(.ptr_WIDTH(PTR_WIDTH)) u_sync_w2r (
        .clk      (r_clk),
        .rst_n    (r_rst_n),
        .async_in (w_ptr_gray),
        .sync_out (w_ptr_gray_sync)
    );

    df_sync #(.ptr_WIDTH(PTR_WIDTH)) u_sync_r2w (
        .clk      (w_clk),
        .rst_n    (w_rst_n),
        .async_in (r_ptr_gray),
        .sync_out (r_ptr_gray_sync)
    );

    // Buffer.
    fifo_mem #(
        .DATA_WIDTH (DATA_WIDTH),
        .ADDR_WIDTH (ADDR_WIDTH)
    ) u_mem (
        .w_clk  (w_clk),
        .rst_n  (w_rst_n),
        .w_en   (w_en),
        .w_addr (w_addr),
        .w_data (w_data),
        .r_addr (r_addr),
        .r_data (r_data)
    );

    // Write side: pointer + full flag.
    fifo_wr #(
        .ADDR_WIDTH (ADDR_WIDTH)
    ) u_wr (
        .w_clk           (w_clk),
        .w_rst_n         (w_rst_n),
        .w_inc           (w_inc),
        .r_ptr_gray_sync (r_ptr_gray_sync),
        .w_addr          (w_addr),
        .w_full          (w_full),
        .w_ptr_gray      (w_ptr_gray)
    );

    // Read side: pointer + empty flag.
    fifo_rd #(
        .ADDR_WIDTH (ADDR_WIDTH)
    ) u_rd (
        .r_clk           (r_clk),
        .r_rst_n         (r_rst_n),
        .r_inc           (r_inc),
        .w_ptr_gray_sync (w_ptr_gray_sync),
        .r_addr          (r_addr),
        .r_empty         (r_empty),
        .r_ptr_gray      (r_ptr_gray)
    );

    // A write is accepted only when the FIFO is not full.
    assign w_en = w_inc & ~w_full;

endmodule
