`timescale 1ns / 1ps

// Self-checking testbench for the UART RX.
// Run with PRESCALE = 8, 16 and 32 (see run_rx_sim.bat).
// Covers: reset, 8N1, even/odd parity, parity error, stop error,
// both parity and stop error, start glitch rejection, back-to-back frames,
// +/-2% baud mismatch, mid-frame async reset, random frames, plus
// interface assertions and a frame scoreboard.
module uart_rx_tb #(
    parameter int unsigned PRESCALE = 16
);

    // ------------------------------------------------------------------
    // Parameters
    // ------------------------------------------------------------------
    localparam int unsigned CLK_HZ        = 100_000_000;
    localparam int unsigned BAUD          = 115200;
    localparam int unsigned CLKS_PER_BIT  = (CLK_HZ + (BAUD / 2)) / BAUD; // 868
    localparam int unsigned GLITCH_CLOCKS = CLKS_PER_BIT / 6;             // short low pulse
    localparam int unsigned FAST_BIT_CLKS = (CLKS_PER_BIT * 98) / 100;
    localparam int unsigned SLOW_BIT_CLKS = (CLKS_PER_BIT * 102) / 100;
    localparam realtime     CLK_PERIOD    = 10.0;                         // ns

    // ------------------------------------------------------------------
    // DUT signals
    // ------------------------------------------------------------------
    logic       clk = 1'b0;
    logic       rst_n;
    logic       par_en;
    logic       par_typ;
    logic       rx_in;
    logic [7:0] p_data;
    logic       data_valid;
    logic       parity_error;
    logic       stop_error;
    logic       start_error;

    always #(CLK_PERIOD / 2.0) clk = ~clk;

    uart_rx #(
        .CLK_HZ   (CLK_HZ),
        .BAUD     (BAUD),
        .PRESCALE (PRESCALE)
    ) dut (
        .clk          (clk),
        .rst_n        (rst_n),
        .par_en       (par_en),
        .par_typ      (par_typ),
        .rx_in        (rx_in),
        .p_data       (p_data),
        .data_valid   (data_valid),
        .parity_error (parity_error),
        .stop_error   (stop_error),
        .start_error  (start_error)
    );

    // ------------------------------------------------------------------
    // Scoreboard
    // ------------------------------------------------------------------
    typedef struct {
        logic [7:0] data;
        logic       data_valid;
        logic       parity_err;
        logic       stop_err;
        logic       start_err;
    } rx_expect_t;

    rx_expect_t expected_frames[$];
    int         errors         = 0;
    int         frames_checked = 0;

    task automatic fail(input string message);
        errors++;
        $display("[%0t] ERROR: %s", $time, message);
    endtask

    // ------------------------------------------------------------------
    // Interface assertions (immediate, checked every clock)
    // ------------------------------------------------------------------
    logic q_data_valid;
    logic q_parity_error;
    logic q_stop_error;
    logic q_start_error;

    always @(posedge clk) begin
        if (rst_n === 1'b0) begin
            assert (data_valid === 1'b0 && parity_error === 1'b0 &&
                    stop_error === 1'b0 && start_error === 1'b0 &&
                    p_data === 8'h00)
                else fail("reset state: outputs must be cleared");
        end
    end

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            q_data_valid   <= 1'b0;
            q_parity_error <= 1'b0;
            q_stop_error   <= 1'b0;
            q_start_error  <= 1'b0;
        end
        else begin
            assert (!$isunknown({p_data, data_valid, parity_error, stop_error, start_error}))
                else fail("an output is X/Z");

            assert (!(data_valid && (parity_error || stop_error || start_error)))
                else fail("data_valid must not be asserted together with an error flag");

            assert (!(start_error && (data_valid || parity_error || stop_error)))
                else fail("start_error must be asserted alone");

            assert (!(data_valid && q_data_valid))
                else fail("data_valid pulse is wider than one clock");
            assert (!(parity_error && q_parity_error))
                else fail("parity_error pulse is wider than one clock");
            assert (!(stop_error && q_stop_error))
                else fail("stop_error pulse is wider than one clock");
            assert (!(start_error && q_start_error))
                else fail("start_error pulse is wider than one clock");

            q_data_valid   <= data_valid;
            q_parity_error <= parity_error;
            q_stop_error   <= stop_error;
            q_start_error  <= start_error;
        end
    end

    // ------------------------------------------------------------------
    // Frame monitor: every output pulse must match the next expected frame
    // ------------------------------------------------------------------
    initial begin : monitor
        rx_expect_t exp;
        forever begin
            @(posedge clk);
            if (rst_n === 1'b1 &&
                (data_valid === 1'b1 || parity_error === 1'b1 ||
                 stop_error === 1'b1 || start_error === 1'b1)) begin

                if (expected_frames.size() == 0) begin
                    fail($sformatf("unexpected output pulse: valid=%b par_err=%b stop_err=%b start_err=%b",
                                   data_valid, parity_error, stop_error, start_error));
                end
                else begin
                    exp = expected_frames.pop_front();

                    if (data_valid !== exp.data_valid ||
                        parity_error !== exp.parity_err ||
                        stop_error !== exp.stop_err ||
                        start_error !== exp.start_err) begin
                        fail($sformatf("frame flags mismatch: expected valid=%b par=%b stop=%b start=%b, got valid=%b par=%b stop=%b start=%b",
                                       exp.data_valid, exp.parity_err, exp.stop_err, exp.start_err,
                                       data_valid, parity_error, stop_error, start_error));
                    end

                    if (exp.data_valid && (p_data !== exp.data)) begin
                        fail($sformatf("data mismatch: expected 0x%02h, got 0x%02h",
                                       exp.data, p_data));
                    end

                    frames_checked++;
                    if (exp.data_valid)
                        $display("[%0t] frame OK : data=0x%02h par_en=%0b par_typ=%0b",
                                 $time, p_data, par_en, par_typ);
                    else
                        $display("[%0t] frame rejected as expected: valid=%b par_err=%b stop_err=%b start_err=%b",
                                 $time, data_valid, parity_error, stop_error, start_error);
                end
            end
        end
    end

    // ------------------------------------------------------------------
    // Stimulus helpers (rx_in and rx_in changes are aligned to negedge clk)
    // ------------------------------------------------------------------
    task automatic drive_bit(input logic value,
                             input int unsigned clocks = CLKS_PER_BIT);
        rx_in = value;
        repeat (clocks) @(negedge clk);
    endtask

    task automatic idle(input int unsigned clocks);
        rx_in = 1'b1;
        repeat (clocks) @(negedge clk);
    endtask

    task automatic set_config(input logic pe, input logic pt);
        @(negedge clk);
        par_en  = pe;
        par_typ = pt;
        repeat (4) @(negedge clk);
    endtask

    // Drive one UART frame using the current par_en / par_typ settings.
    task automatic send_frame(
        input logic [7:0]  data,
        input int unsigned bit_clks   = CLKS_PER_BIT,
        input logic        bad_parity = 1'b0,
        input logic        bad_stop   = 1'b0
    );
        logic parity_bit;
        parity_bit = par_typ ? ~(^data) : (^data);
        if (bad_parity) parity_bit = ~parity_bit;

        drive_bit(1'b0, bit_clks);                    // start bit
        for (int i = 0; i < 8; i++)
            drive_bit(data[i], bit_clks);             // data bits, LSB first
        if (par_en)
            drive_bit(parity_bit, bit_clks);          // optional parity bit
        drive_bit(bad_stop ? 1'b0 : 1'b1, bit_clks);  // stop bit
    endtask

    task automatic expect_rx(input logic [7:0] data,
                             input logic       valid,
                             input logic       par_err,
                             input logic       stop_err,
                             input logic       start_err);
        rx_expect_t item;
        item.data       = data;
        item.data_valid = valid;
        item.parity_err = par_err;
        item.stop_err   = stop_err;
        item.start_err  = start_err;
        expected_frames.push_back(item);
    endtask

    task automatic send_good(input logic [7:0]  data,
                             input int unsigned bit_clks = CLKS_PER_BIT);
        expect_rx(data, 1'b1, 1'b0, 1'b0, 1'b0);
        send_frame(.data(data), .bit_clks(bit_clks));
    endtask

    task automatic wait_all_expected();
        int unsigned timeout = 0;
        while (expected_frames.size() > 0 && timeout < (100 * CLKS_PER_BIT)) begin
            @(posedge clk);
            timeout++;
        end
        if (expected_frames.size() != 0)
            fail($sformatf("timeout waiting for %0d expected frame(s)",
                           expected_frames.size()));
        repeat (8) @(posedge clk);
    endtask

    // ------------------------------------------------------------------
    // Main test sequence
    // ------------------------------------------------------------------
    initial begin : main
        rst_n      = 1'b0;
        par_en     = 1'b0;
        par_typ    = 1'b0;
        rx_in      = 1'b1;

        $display("==================================================");
        $display("UART RX testbench: PRESCALE = %0d", PRESCALE);
        $display("==================================================");

        // 1) Reset state.
        #1;
        if (data_valid !== 1'b0 || parity_error !== 1'b0 ||
            stop_error !== 1'b0 || start_error !== 1'b0)
            fail("outputs must be cleared during reset");
        repeat (5) @(posedge clk);
        @(negedge clk);
        rst_n = 1'b1;
        idle(4 * CLKS_PER_BIT);
        if (data_valid !== 1'b0 || parity_error !== 1'b0 ||
            stop_error !== 1'b0 || start_error !== 1'b0)
            fail("spurious pulse while idle after reset");

        // 2) Basic 8N1 frames.
        $display("--- Test: 8N1 basic frames ---");
        set_config(1'b0, 1'b0);
        send_good(8'hA5); idle(CLKS_PER_BIT);
        send_good(8'h00); idle(CLKS_PER_BIT);
        send_good(8'hFF); idle(CLKS_PER_BIT);
        send_good(8'h01); idle(CLKS_PER_BIT);
        send_good(8'h80); idle(CLKS_PER_BIT);
        send_good(8'h55); idle(CLKS_PER_BIT);
        send_good(8'hAA); idle(CLKS_PER_BIT);
        wait_all_expected();

        // 3) Even and odd parity.
        $display("--- Test: parity even/odd ---");
        set_config(1'b1, 1'b0); // even
        send_good(8'h0F); idle(CLKS_PER_BIT);
        send_good(8'h07); idle(CLKS_PER_BIT);
        send_good(8'h00); idle(CLKS_PER_BIT);
        send_good(8'hFF); idle(CLKS_PER_BIT);
        set_config(1'b1, 1'b1); // odd
        send_good(8'h0F); idle(CLKS_PER_BIT);
        send_good(8'h07); idle(CLKS_PER_BIT);
        send_good(8'h55); idle(CLKS_PER_BIT);
        send_good(8'hFF); idle(CLKS_PER_BIT);
        send_good(8'h00); idle(CLKS_PER_BIT);
        wait_all_expected();

        // 4) Parity errors: frame must be rejected, then RX recovers.
        $display("--- Test: parity error ---");
        set_config(1'b1, 1'b0); // even
        expect_rx(8'h3C, 1'b0, 1'b1, 1'b0, 1'b0);
        send_frame(.data(8'h3C), .bad_parity(1'b1));
        idle(CLKS_PER_BIT);

        set_config(1'b1, 1'b1); // odd
        expect_rx(8'h81, 1'b0, 1'b1, 1'b0, 1'b0);
        send_frame(.data(8'h81), .bad_parity(1'b1));
        idle(CLKS_PER_BIT);

        send_good(8'h81); idle(CLKS_PER_BIT); // recovery frame
        wait_all_expected();

        // 5) Stop errors (8N1 and with parity error together).
        $display("--- Test: stop error ---");
        set_config(1'b0, 1'b0);
        expect_rx(8'h5A, 1'b0, 1'b0, 1'b1, 1'b0);
        send_frame(.data(8'h5A), .bad_stop(1'b1));
        idle(2 * CLKS_PER_BIT);
        wait_all_expected();

        $display("--- Test: parity error and stop error together ---");
        set_config(1'b1, 1'b0); // even
        expect_rx(8'h66, 1'b0, 1'b1, 1'b1, 1'b0);
        send_frame(.data(8'h66), .bad_parity(1'b1), .bad_stop(1'b1));
        idle(2 * CLKS_PER_BIT);
        wait_all_expected();

        send_good(8'h66); idle(CLKS_PER_BIT); // recovery frame
        wait_all_expected();

        // 6) Short low pulse on RX_IN must be rejected as a glitch.
        $display("--- Test: start glitch rejected ---");
        set_config(1'b0, 1'b0);
        @(negedge clk);
        expect_rx(8'h00, 1'b0, 1'b0, 1'b0, 1'b1);
        rx_in = 1'b0;
        repeat (GLITCH_CLOCKS) @(negedge clk);
        rx_in = 1'b1;
        idle(2 * CLKS_PER_BIT);
        wait_all_expected();

        send_good(8'hA5); idle(CLKS_PER_BIT);
        wait_all_expected();

        // 7) Back-to-back frames with no idle gap.
        $display("--- Test: back-to-back 8N1 frames ---");
        set_config(1'b0, 1'b0);
        send_good(8'h12);
        send_good(8'h34);
        send_good(8'h56);
        send_good(8'h78);
        idle(CLKS_PER_BIT);
        wait_all_expected();

        $display("--- Test: back-to-back with a parity error frame in between ---");
        set_config(1'b1, 1'b0); // even
        send_good(8'h3C);
        expect_rx(8'h3C, 1'b0, 1'b1, 1'b0, 1'b0);
        send_frame(.data(8'h3C), .bad_parity(1'b1));
        send_good(8'hC3);
        idle(CLKS_PER_BIT);
        wait_all_expected();

        // 8) +/-2% baud mismatch between sender and receiver.
        $display("--- Test: +/-2%% baud mismatch ---");
        set_config(1'b0, 1'b0);
        send_good(8'hA5, FAST_BIT_CLKS); idle(CLKS_PER_BIT);
        send_good(8'h5A, SLOW_BIT_CLKS); idle(CLKS_PER_BIT);
        wait_all_expected();

        // 9) Asynchronous reset in the middle of a frame.
        $display("--- Test: reset in the middle of a frame ---");
        set_config(1'b0, 1'b0);
        @(negedge clk);
        drive_bit(1'b0); // start bit
        drive_bit(1'b1); // data bit 0
        drive_bit(1'b0); // data bit 1
        drive_bit(1'b1); // data bit 2
        drive_bit(1'b0); // data bit 3
        #3;
        rst_n = 1'b0;
        rx_in = 1'b1;
        #1;
        if (data_valid !== 1'b0 || parity_error !== 1'b0 ||
            stop_error !== 1'b0 || start_error !== 1'b0)
            fail("outputs must clear immediately on mid-frame reset");
        if (p_data !== 8'h00)
            fail("p_data must reset to 0");
        repeat (5) @(posedge clk);
        @(negedge clk);
        rst_n = 1'b1;
        idle(2 * CLKS_PER_BIT);
        wait_all_expected();

        send_good(8'h5E); idle(CLKS_PER_BIT); // must recover cleanly
        wait_all_expected();

        // 10) A few random frames.
        $display("--- Test: random frames ---");
        for (int i = 0; i < 6; i++) begin
            set_config($urandom_range(0, 1), $urandom_range(0, 1));
            send_good($urandom_range(0, 255));
            idle(CLKS_PER_BIT);
        end
        wait_all_expected();

        // Summary
        $display("--------------------------------------------------");
        $display("PRESCALE = %0d | frames checked: %0d | errors: %0d",
                 PRESCALE, frames_checked, errors);
        if (errors == 0) begin
            $display("RESULT: ALL TESTS PASSED (PRESCALE=%0d)", PRESCALE);
            $finish;
        end
        else begin
            $display("RESULT: FAILED with %0d error(s)", errors);
            $fatal(1, "UART RX test failed");
        end
    end

    // Safety watchdog
    initial begin : watchdog
        #50ms;
        $fatal(1, "Simulation timeout");
    end

endmodule
