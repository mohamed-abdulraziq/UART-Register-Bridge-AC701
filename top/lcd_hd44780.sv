`timescale 1ns / 1ps

// -----------------------------------------------------------------------------
// HD44780 / ST7066 compatible character LCD driver, 4-bit interface (clk_b).
//
// AC701 wiring: lcd_data[3:0] = {DB7, DB6, DB5, DB4}, lcd_rs, lcd_en.
// lcd_rw is tied low in the top level (write only).
//
// Power-on initialisation (RS = 0) runs automatically after reset release:
//   0x3, wait 4.1 ms ; 0x3, wait 100 us ; 0x3, wait 100 us ; 0x2, wait 100 us
//   0x28 (4-bit, 2 lines, 5x8) ; 0x0C (display on) ; 0x06 (entry mode)
//   0x01 (clear display, wait 2 ms)
// busy is high during the whole initialisation.
//
// After init, a one-cycle start pulse while busy = 0 sends one byte:
//   rs_in = 1 -> data (DDRAM), rs_in = 0 -> command (IR)
// The byte is sent as two nibbles (high then low). busy stays high during the
// transfer and until the instruction execution time has elapsed. A start pulse
// while busy = 1 is ignored.
// -----------------------------------------------------------------------------
module lcd_hd44780 #(
    parameter int unsigned CLK_HZ = 70_000_000
)(
    input  logic       clk,
    input  logic       rst_n,
    input  logic       start,
    input  logic       rs_in,
    input  logic [7:0] data_in,
    output logic       busy,
    output logic       lcd_rs,
    output logic [3:0] lcd_data,
    output logic       lcd_en
);

    // ------------------------------------------------------------------
    // Timing (in clk cycles)
    // ------------------------------------------------------------------
    localparam int unsigned CYC_PER_US  = CLK_HZ / 1_000_000;   // 70
    localparam int unsigned T_SETUP     = 20;                   // 286 ns: RS/data setup
    localparam int unsigned T_E_HIGH    = CYC_PER_US;           // 1 us  (min 450 ns)
    localparam int unsigned T_E_LOW     = CYC_PER_US;           // 1 us  (E cycle >= 1 us)
    localparam int unsigned T_EXEC      = 100 * CYC_PER_US;     // 100 us (min 37 us)
    localparam int unsigned T_EXEC_LONG = 2000 * CYC_PER_US;    // 2 ms  (clear/home)
    localparam int unsigned T_POWERON   = 15000 * CYC_PER_US;   // 15 ms after power-on
    localparam int unsigned T_INIT_41MS = 4100 * CYC_PER_US;    // 4.1 ms after first 0x3

    // ------------------------------------------------------------------
    // Init sequence: idx 0..3 are single nibbles 3,3,3,2;
    //                idx 4..7 are bytes 0x28, 0x0C, 0x06, 0x01.
    // ------------------------------------------------------------------
    function automatic logic [3:0] init_hi(input logic [2:0] idx);
        case (idx)
            3'd0, 3'd1, 3'd2: init_hi = 4'h3;
            3'd3:             init_hi = 4'h2;
            3'd4:             init_hi = 4'h2;   // 0x28
            3'd5:             init_hi = 4'h0;   // 0x0C
            3'd6:             init_hi = 4'h0;   // 0x06
            default:          init_hi = 4'h0;   // 0x01
        endcase
    endfunction

    function automatic logic [3:0] init_lo(input logic [2:0] idx);
        case (idx)
            3'd4:    init_lo = 4'h8;
            3'd5:    init_lo = 4'hC;
            3'd6:    init_lo = 4'h6;
            default: init_lo = 4'h1;
        endcase
    endfunction

    function automatic logic init_is_byte(input logic [2:0] idx);
        init_is_byte = (idx >= 3'd4);
    endfunction

    function automatic logic [31:0] init_wait(input logic [2:0] idx);
        case (idx)
            3'd0:    init_wait = T_INIT_41MS;
            3'd7:    init_wait = T_EXEC_LONG;
            default: init_wait = T_EXEC;
        endcase
    endfunction

    // ------------------------------------------------------------------
    // FSM
    // ------------------------------------------------------------------
    typedef enum logic [3:0] {
        S_POWERON = 4'd0,
        S_SETUP   = 4'd1,
        S_EN_HIGH = 4'd2,
        S_EN_LOW  = 4'd3,
        S_WAIT    = 4'd4,
        S_READY   = 4'd5
    } state_t;

    state_t      state;
    logic [31:0] cnt;
    logic        nib_second;    // 1 = a low nibble follows the current nibble
    logic        init_active;
    logic [2:0]  init_idx;
    logic        rs_lat;
    logic [7:0]  byte_lat;

    // Wait time after a user byte: 2 ms for clear display / return home.
    logic [31:0] user_wait;
    assign user_wait = (!rs_lat && (byte_lat == 8'h01 || byte_lat == 8'h02))
                       ? T_EXEC_LONG : T_EXEC;

    assign busy = (state != S_READY);

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state       <= S_POWERON;
            cnt         <= T_POWERON - 1;
            lcd_en      <= 1'b0;
            lcd_rs      <= 1'b0;
            lcd_data    <= 4'h0;
            nib_second  <= 1'b0;
            init_active <= 1'b0;
            init_idx    <= 3'd0;
            rs_lat      <= 1'b0;
            byte_lat    <= 8'h00;
        end
        else begin
            case (state)
                S_POWERON: begin
                    lcd_en <= 1'b0;
                    if (cnt == 0) begin
                        init_active <= 1'b1;
                        init_idx    <= 3'd0;
                        lcd_rs      <= 1'b0;
                        lcd_data    <= init_hi(3'd0);
                        nib_second  <= 1'b0;            // 0x3: single nibble
                        cnt         <= T_SETUP - 1;
                        state       <= S_SETUP;
                    end
                    else cnt <= cnt - 1'b1;
                end

                // RS and data are stable for T_SETUP before E rises.
                S_SETUP: begin
                    if (cnt == 0) begin
                        lcd_en <= 1'b1;
                        cnt    <= T_E_HIGH - 1;
                        state  <= S_EN_HIGH;
                    end
                    else cnt <= cnt - 1'b1;
                end

                S_EN_HIGH: begin
                    if (cnt == 0) begin
                        lcd_en <= 1'b0;
                        cnt    <= T_E_LOW - 1;
                        state  <= S_EN_LOW;
                    end
                    else cnt <= cnt - 1'b1;
                end

                // E stayed low for T_E_LOW: either send the low nibble or wait.
                S_EN_LOW: begin
                    if (cnt == 0) begin
                        if (nib_second) begin
                            nib_second <= 1'b0;
                            lcd_data   <= init_active ? init_lo(init_idx)
                                                      : byte_lat[3:0];
                            cnt        <= T_SETUP - 1;
                            state      <= S_SETUP;
                        end
                        else begin
                            cnt   <= (init_active ? init_wait(init_idx) : user_wait) - 1;
                            state <= S_WAIT;
                        end
                    end
                    else cnt <= cnt - 1'b1;
                end

                S_WAIT: begin
                    if (cnt == 0) begin
                        if (init_active) begin
                            if (init_idx == 3'd7) begin
                                init_active <= 1'b0;
                                state       <= S_READY;
                            end
                            else begin
                                init_idx   <= init_idx + 3'd1;
                                lcd_rs     <= 1'b0;
                                lcd_data   <= init_hi(init_idx + 3'd1);
                                nib_second <= init_is_byte(init_idx + 3'd1);
                                cnt        <= T_SETUP - 1;
                                state      <= S_SETUP;
                            end
                        end
                        else begin
                            state <= S_READY;
                        end
                    end
                    else cnt <= cnt - 1'b1;
                end

                S_READY: begin
                    lcd_en <= 1'b0;
                    if (start) begin
                        rs_lat     <= rs_in;
                        byte_lat   <= data_in;
                        lcd_rs     <= rs_in;
                        lcd_data   <= data_in[7:4];
                        nib_second <= 1'b1;
                        cnt        <= T_SETUP - 1;
                        state      <= S_SETUP;
                    end
                end

                default: begin
                    state       <= S_POWERON;
                    cnt         <= T_POWERON - 1;
                    lcd_en      <= 1'b0;
                    lcd_rs      <= 1'b0;
                    lcd_data    <= 4'h0;
                    nib_second  <= 1'b0;
                    init_active <= 1'b0;
                end
            endcase
        end
    end

endmodule
