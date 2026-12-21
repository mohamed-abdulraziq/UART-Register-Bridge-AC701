`timescale 1ns / 1ps

module uart_tx #(
    parameter int unsigned CLK_HZ     = 100_000_000,
    parameter int unsigned BAUD       = 115200,
    parameter int unsigned DATA_WIDTH = 8
)(
    input  logic                  clk,
    input  logic                  rst_n,
    input  logic                  par_en,
    input  logic                  par_typ,
    input  logic [DATA_WIDTH-1:0] p_data,
    input  logic                  data_valid,
    output logic                  tx_out,
    output logic                  busy
);

    logic                 ser_en;
    logic                 ser_done;
    logic                 ser_data;
    logic                 par_bit;
    logic [1:0]           mux_sel;


    tx_fsm #(
        .CLK_HZ     (CLK_HZ),
        .BAUD       (BAUD)
    ) u_fsm (
        .clk        (clk),
        .rst_n      (rst_n),
        .data_valid (data_valid),
        .par_en     (par_en),
        .ser_done   (ser_done),
        .ser_en     (ser_en),
        .busy       (busy),
        .mux_sel    (mux_sel)
    );

    serializer #(
        .DATA_WIDTH (DATA_WIDTH)
    ) u_serializer (
        .clk        (clk),
        .rst_n      (rst_n),
        .data_valid (data_valid),
        .busy       (busy),
        .p_data     (p_data),
        .ser_en     (ser_en),
        .ser_done   (ser_done),
        .ser_data   (ser_data)
    );

    parity_calc #(
        .DATA_WIDTH (DATA_WIDTH)
    ) u_parity (
        .clk        (clk),
        .rst_n      (rst_n),
        .data_valid (data_valid),
        .busy       (busy),
        .par_typ    (par_typ),
        .p_data     (p_data),
        .par_bit    (par_bit)
    );

    tx_mux_out u_mux (
        .ser_data   (ser_data),
        .par_bit    (par_bit),
        .mux_sel    (mux_sel),
        .tx_out     (tx_out)
    );

endmodule