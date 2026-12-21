`timescale 1ns / 1ps

module tx_fsm #(
    parameter int unsigned CLK_HZ     = 100_000_000,
    parameter int unsigned BAUD       = 115200
)(
    input  logic       clk,
    input  logic       rst_n,
    input  logic       data_valid,
    input  logic       par_en,
    input  logic       ser_done,
    output logic       ser_en,
    output logic       busy,
    output logic [1:0] mux_sel
);

 // Rounded number of clock cycles in one bit time (868 at 100 MHz).
    localparam int unsigned CLKS_PER_BIT = (CLK_HZ + (BAUD / 2)) / BAUD;
    localparam int unsigned CNT_WIDTH    = $clog2(CLKS_PER_BIT + 1);
    localparam logic [CNT_WIDTH-1:0] LAST_COUNT = CLKS_PER_BIT - 1;

    logic [CNT_WIDTH-1:0] baud_cnt;
    logic                 bit_tick;

    assign bit_tick = busy && (baud_cnt == LAST_COUNT);

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            baud_cnt <= '0;
        end
        else if (!busy) begin
            baud_cnt <= '0;
        end
        else if (baud_cnt == LAST_COUNT) begin
            baud_cnt <= '0;
        end
        else begin
            baud_cnt <= baud_cnt + 1'b1;
        end
    end

    typedef enum logic [2:0] {
        IDLE   = 3'b000,
        START  = 3'b001,
        DATA   = 3'b011,
        PARITY = 3'b010,
        STOP   = 3'b110
    } tx_state_t;

    tx_state_t state, next_state;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) state <= IDLE;
        else        state <= next_state;
    end

    always_comb begin
        next_state = state;
        case (state)
            IDLE:   if (data_valid)               next_state = START;
            START:  if (bit_tick)                 next_state = DATA;
            DATA:   if (bit_tick && ser_done)     next_state = par_en ? PARITY : STOP;
            PARITY: if (bit_tick)                 next_state = STOP;
            STOP:   if (bit_tick)                 next_state = IDLE;
            default:                              next_state = IDLE;
        endcase
    end

    
    assign ser_en = (state == DATA) && bit_tick;

    // mux_sel: 00 = high (idle/stop), 01 = start (low),
    //          10 = serial data,      11 = parity bit
    always_comb begin
        case (state)
            START: begin
                busy    = 1'b1;
                mux_sel = 2'b01;
            end
            DATA: begin
                busy    = 1'b1;
                mux_sel = 2'b10;
            end
            PARITY: begin
                busy    = 1'b1;
                mux_sel = 2'b11;
            end
            STOP: begin
                busy    = 1'b1;
                mux_sel = 2'b00;
            end
            default: begin // IDLE
                busy    = 1'b0;
                mux_sel = 2'b00;
            end
        endcase
    end

endmodule
