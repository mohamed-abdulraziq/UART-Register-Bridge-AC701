`timescale 1ns / 1ps

// -----------------------------------------------------------------------------
// UART RX frame controller.
//
// The line is oversampled PRESCALE times per bit. Every decision is taken on a
// single-cycle event derived from sample_tick, never on a multi-cycle level:
//   mid_tick  : bit centre   -> shift the data bit / latch the parity and stop
//   last_tick : bit boundary -> advance the state machine
// -----------------------------------------------------------------------------
module rx_fsm #(
    parameter int unsigned prescale   = 16,
    parameter int unsigned DATA_WIDTH = 8
)(
    input  logic                          clk,
    input  logic                          rst_n,
    input  logic                          sample_tick,   // 1 clk pulse at BAUD*PRESCALE
    input  logic                          rx_sync,       // synchronized RX line
    input  logic                          par_en,
    input  logic                          par_typ,       // 1 = odd, 0 = even
    input  logic                          sampl_bit,     // majority-of-three result
    input  logic                          valid_bit,     // sampl_bit is valid
    input  logic [$clog2(prescale)-1:0]   edge_cnt,
    input  logic [$clog2(DATA_WIDTH)-1:0] bit_cnt,
    output logic                          clr,           // clear the oversampling counter
    output logic                          data_st_flag,  // counter advances bit_cnt in DATA
    output logic [DATA_WIDTH-1:0]         p_data,        // received byte
    output logic                          data_valid,    // 1 clk strobe
    output logic                          parity_error,  // 1 clk strobe
    output logic                          stop_error,    // 1 clk strobe
    output logic                          start_error    // 1 clk strobe
);

    typedef enum logic [2:0] {
        IDLE   = 3'b000,
        START  = 3'b001,
        DATA   = 3'b010,
        PARITY = 3'b011,
        STOP   = 3'b100
    } rx_state_t;

    rx_state_t state, next_state;

    logic                  prev_rx;
    logic [DATA_WIDTH-1:0] data;
    logic [1:0]            error_rprt;   // {stop_err, par_err}
    logic start_edge, parity;
    logic end_bit, mid_tick, last_tick, last_data;

    // Start edge is asynchronous to the tick, so it must not be gated by it.
    assign start_edge = prev_rx && ~rx_sync;
    assign end_bit    = (edge_cnt == (prescale - 1));   // level: last tick of the bit
    assign mid_tick   = sample_tick && valid_bit;       // pulse: bit centre
    assign last_tick  = sample_tick && end_bit;         // pulse: bit boundary
    assign last_data  = last_tick && (bit_cnt == (DATA_WIDTH - 1));

    assign parity = par_typ ? ~(^data) : (^data);

    assign data_st_flag = (state == DATA);
    assign p_data       = data;

    // Previous synchronized line value, used for start-edge detection.
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) prev_rx <= 1'b1;        // idle line is high
        else        prev_rx <= rx_sync;
    end

    // LSB first: the new bit enters at the MSB and shifts down.
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n)                           data <= '0;
        else if ((state == DATA) && mid_tick) data <= {sampl_bit, data[DATA_WIDTH-1:1]};
    end

    // error_rprt is cleared outside a frame and latched once per frame.
    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n)                              error_rprt <= 2'b00;
        else if (state == IDLE || state == START) error_rprt <= 2'b00;
        else if ((state == PARITY) && mid_tick)   error_rprt[0] <= (sampl_bit != parity);
        else if ((state == STOP)   && mid_tick)   error_rprt[1] <= (sampl_bit != 1'b1);
    end

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) state <= IDLE;
        else        state <= next_state;
    end

    always_comb begin
        next_state   = state;
        clr          = 1'b0;
        start_error  = 1'b0;
        data_valid   = 1'b0;
        parity_error = 1'b0;
        stop_error   = 1'b0;

        case (state)
            // Line idle: hold the counter at zero and wait for a falling edge.
            IDLE: begin
                if (start_edge) next_state = START;
                else            clr = 1'b1;
            end

            // A real start bit is low at its centre, otherwise it was a glitch.
            START: begin
                if (mid_tick && sampl_bit) begin
                    next_state  = IDLE;
                    start_error = 1'b1;
                end
                else if (last_tick) begin
                    next_state = DATA;
                end
            end

            DATA: begin
                if (last_data) next_state = par_en ? PARITY : STOP;
            end

            PARITY: begin
                if (last_tick) next_state = STOP;
            end

            // Results are reported in the same cycle at the end of the stop bit.
            STOP: begin
                if (last_tick) begin
                    data_valid   = ~(|error_rprt);
                    stop_error   = error_rprt[1];
                    parity_error = error_rprt[0];
                    if (error_rprt[1] || rx_sync) next_state = IDLE;    // bad stop / idle line
                    else                          next_state = START;   // back-to-back frame
                end
            end

            default: next_state = IDLE;
        endcase
    end

endmodule
