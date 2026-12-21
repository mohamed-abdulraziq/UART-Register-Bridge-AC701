`timescale 1ns / 1ps

// Self-checking testbench for the UART TX.
// Covers: reset, 8N1 frames, LSB-first ordering, even/odd parity,
// data_valid ignored while busy, back-to-back frames, mid-frame reset,
// plus interface assertions and an exact busy-length check.
module uart_tx_tb;

    // ------------------------------------------------------------------
    // Parameters
    // ------------------------------------------------------------------
    localparam int unsigned CLK_HZ       = 100_000_000;
    localparam int unsigned BAUD         = 115200;
    localparam int unsigned CLKS_PER_BIT = (CLK_HZ + (BAUD / 2)) / BAUD; // 868
    localparam int unsigned HALF_BIT     = CLKS_PER_BIT / 2;            // 434
    localparam realtime     CLK_PERIOD   = 10.0;                        // ns

    // ------------------------------------------------------------------
    // DUT signals
    // ------------------------------------------------------------------
    logic       clk = 1'b0;
    logic       rst_n;
    logic       par_en;
    logic       par_typ;
    logic [7:0] p_data;
    logic       data_valid;
    logic       tx_out;
    logic       busy;

    always #(CLK_PERIOD / 2.0) clk = ~clk;

    uart_tx #(
        .CLK_HZ (CLK_HZ),
        .BAUD   (BAUD)
    ) dut (
        .clk        (clk),
        .rst_n      (rst_n),
        .par_en     (par_en),
        .par_typ    (par_typ),
        .p_data     (p_data),
        .data_valid (data_valid),
        .tx_out     (tx_out),
        .busy       (busy)
    );

    // ------------------------------------------------------------------
    // Scoreboard
    // ------------------------------------------------------------------
    typedef struct packed {
        logic [7:0] data;
        logic       par_en;
        logic       par_typ;
        logic       exp_parity;
    } frame_t;

    frame_t expected_frames[$];
    int     errors         = 0;
    int     frames_checked = 0;

    task automatic fail(input string message);
        errors++;
        $display("[%0t] ERROR: %s", $time, message);
    endtask

    task automatic check_bit(input string name, input logic got, input logic exp);
        if (got !== exp)
            fail($sformatf("%s: expected %b, got %b", name, exp, got));
    endtask

    // ------------------------------------------------------------------
    // Interface assertions (immediate assertions, checked every clock)
    // ------------------------------------------------------------------
    logic q_busy     = 1'b0;
    logic q_tx_out   = 1'b1;
    logic q_bit_tick = 1'b0;

    always @(posedge clk) begin
        if (!rst_n) begin
            assert (tx_out === 1'b1 && busy === 1'b0)
                else fail("reset state: tx_out must be 1 and busy must be 0");
        end
        else begin
            assert (!$isunknown({tx_out, busy}))
                else fail("tx_out or busy is X/Z");

            assert (busy || (tx_out === 1'b1))
                else fail("tx_out must stay high while idle");

            if (busy && !q_busy)
                assert (tx_out === 1'b0)
                    else fail("tx_out must be low when busy rises (start bit)");

            if (!busy && q_busy)
                assert (tx_out === 1'b1)
                    else fail("tx_out must be high when busy falls (end of stop bit)");

            if (tx_out !== q_tx_out)
                assert (!q_busy || q_bit_tick)
                    else fail("tx_out changed outside an accept edge or a bit boundary");
        end
        q_busy     <= busy;
        q_tx_out   <= tx_out;
        q_bit_tick <= dut.u_fsm.bit_tick;
    end

    // ------------------------------------------------------------------
    // Helpers
    // ------------------------------------------------------------------
    task automatic wait_clks(input int unsigned n);
        repeat (n) begin
            @(posedge clk or negedge rst_n);
            if (!rst_n) return;
        end
    endtask

    task automatic wait_tx_idle();
        while (expected_frames.size() > 0 || busy) @(posedge clk);
        repeat (2) @(posedge clk);
    endtask

    // ------------------------------------------------------------------
    // Frame decoder / checker
    // ------------------------------------------------------------------
    task automatic decode_and_check_frame(input frame_t exp);
        logic [7:0] rx_data;

        // Move to the middle of the start bit.
        wait_clks(HALF_BIT);
        if (!rst_n) return;
        if (tx_out !== 1'b0) fail("start bit is not 0");
        if (busy   !== 1'b1) fail("busy is not high during the start bit");

        // 8 data bits, LSB first.
        for (int i = 0; i < 8; i++) begin
            wait_clks(CLKS_PER_BIT);
            if (!rst_n) return;
            rx_data[i] = tx_out;
            if (busy !== 1'b1) fail("busy dropped during the data bits");
        end

        // Optional parity bit.
        if (exp.par_en) begin
            wait_clks(CLKS_PER_BIT);
            if (!rst_n) return;
            check_bit("parity bit", tx_out, exp.exp_parity);
            if (busy !== 1'b1) fail("busy dropped during the parity bit");
        end

        // Stop bit.
        wait_clks(CLKS_PER_BIT);
        if (!rst_n) return;
        check_bit("stop bit", tx_out, 1'b1);
        if (busy !== 1'b1) fail("busy dropped during the stop bit");

        if (rx_data !== exp.data)
            fail($sformatf("data mismatch: expected 0x%02h, got 0x%02h", exp.data, rx_data));

        frames_checked++;
        $display("[%0t] frame OK: data=0x%02h par_en=%0b par_typ=%0b",
                 $time, exp.data, exp.par_en, exp.par_typ);
    endtask

    initial begin : frame_monitor
        frame_t exp;
        forever begin
            @(posedge busy);
            if (expected_frames.size() == 0) begin
                fail("unexpected frame started");
            end
            else begin
                exp = expected_frames.pop_front();
                decode_and_check_frame(exp);
            end
        end
    end

    // ------------------------------------------------------------------
    // Exact busy-length check (10 bit times, or 11 with parity)
    // ------------------------------------------------------------------
    int unsigned busy_cycles  = 0;
    logic        prev_busy    = 1'b0;
    logic        frame_par_en = 1'b0;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            busy_cycles  <= 0;
            prev_busy    <= 1'b0;
            frame_par_en <= 1'b0;
        end
        else begin
            prev_busy <= busy;

            if (busy && !prev_busy)
                frame_par_en <= par_en;

            if (busy)
                busy_cycles <= busy_cycles + 1;

            if (!busy && prev_busy) begin
                if (busy_cycles != ((frame_par_en ? 11 : 10) * CLKS_PER_BIT))
                    fail($sformatf("busy length: expected %0d cycles, got %0d",
                                   (frame_par_en ? 11 : 10) * CLKS_PER_BIT, busy_cycles));
                busy_cycles <= 0;
            end
        end
    end

    // ------------------------------------------------------------------
    // Stimulus helpers
    // ------------------------------------------------------------------
    task automatic send_frame(input logic [7:0] data,
                              input logic       pe,
                              input logic       pt,
                              input logic       exp_parity);
        @(negedge clk);
        while (busy) @(negedge clk);

        par_en     = pe;
        par_typ    = pt;
        p_data     = data;
        data_valid = 1'b1;

        expected_frames.push_back('{data: data, par_en: pe, par_typ: pt,
                                    exp_parity: exp_parity});

        @(negedge clk);
        data_valid = 1'b0;
    endtask

    task automatic send_8n1(input logic [7:0] data);
        send_frame(data, 1'b0, 1'b0, 1'b0);
    endtask

    // ------------------------------------------------------------------
    // Main test sequence
    // ------------------------------------------------------------------
    initial begin : main
        rst_n      = 1'b0;
        par_en     = 1'b0;
        par_typ    = 1'b0;
        p_data     = 8'h00;
        data_valid = 1'b0;

        // 1) Reset state (asynchronous assertion before any clock edge).
        #1;
        if (tx_out !== 1'b1) fail("tx_out must be 1 during reset");
        if (busy   !== 1'b0) fail("busy must be 0 during reset");
        repeat (5) @(posedge clk);
        @(negedge clk);
        rst_n = 1'b1;
        repeat (2) @(posedge clk);

        // 2) Basic 8N1 frames, including values that expose LSB/MSB errors.
        $display("--- Test: 8N1 basic frames ---");
        send_8n1(8'hA5);
        send_8n1(8'h00);
        send_8n1(8'hFF);
        send_8n1(8'h01);
        send_8n1(8'h80);
        send_8n1(8'h55);
        send_8n1(8'hAA);
        wait_tx_idle();

        // 3) Parity even/odd. Expected parity bits are written explicitly:
        //    data 0x0F -> 4 ones, 0x07 -> 3 ones, 0x55 -> 4 ones,
        //    0xFF -> 8 ones, 0x00 -> 0 ones.
        $display("--- Test: parity even/odd ---");
        send_frame(8'h0F, 1'b1, 1'b0, 1'b0); // even, parity bit = 0
        send_frame(8'h07, 1'b1, 1'b0, 1'b1); // even, parity bit = 1
        send_frame(8'h0F, 1'b1, 1'b1, 1'b1); // odd,  parity bit = 1
        send_frame(8'h07, 1'b1, 1'b1, 1'b0); // odd,  parity bit = 0
        send_frame(8'h55, 1'b1, 1'b1, 1'b1); // odd,  parity bit = 1
        send_frame(8'hFF, 1'b1, 1'b0, 1'b0); // even, parity bit = 0
        send_frame(8'h00, 1'b1, 1'b1, 1'b1); // odd,  parity bit = 1
        wait_tx_idle();

        // 4) data_valid while busy must be ignored.
        $display("--- Test: data_valid while busy is ignored ---");
        send_8n1(8'h3C);
        wait_clks(2 * CLKS_PER_BIT);         // somewhere inside the data bits
        @(negedge clk);
        p_data     = 8'h99;
        data_valid = 1'b1;                   // should be ignored
        @(negedge clk);
        data_valid = 1'b0;
        while (busy) @(negedge clk);
        repeat (2 * CLKS_PER_BIT) @(posedge clk);
        if (busy !== 1'b0) fail("busy went high for data_valid asserted while busy");
        if (expected_frames.size() != 0) fail("expected frame queue should be empty");
        send_8n1(8'hC3);                     // transmitter still works afterwards
        wait_tx_idle();

        // 5) Back-to-back frames (one clock of idle between frames).
        $display("--- Test: back-to-back frames ---");
        send_8n1(8'h12);
        send_8n1(8'h34);
        send_8n1(8'h56);
        send_8n1(8'h78);
        wait_tx_idle();

        // 6) Asynchronous reset in the middle of a frame.
        $display("--- Test: reset in the middle of a frame ---");
        send_8n1(8'hA5);
        wait_clks(3 * CLKS_PER_BIT + 100);   // inside the data bits
        #3;                                  // assert between clock edges
        rst_n = 1'b0;
        #1;
        if (tx_out !== 1'b1) fail("tx_out must return to 1 immediately on reset");
        if (busy   !== 1'b0) fail("busy must go low immediately on reset");
        repeat (5) @(posedge clk);
        @(negedge clk);
        rst_n = 1'b1;
        repeat (2 * CLKS_PER_BIT) @(posedge clk);
        if (tx_out !== 1'b1 || busy !== 1'b0) fail("TX must be idle after reset");
        send_8n1(8'h5E);                     // must recover cleanly
        wait_tx_idle();

        // 7) A few random 8N1 bytes.
        $display("--- Test: random 8N1 bytes ---");
        for (int i = 0; i < 8; i++)
            send_8n1($urandom_range(0, 255));
        wait_tx_idle();

        // Summary
        $display("--------------------------------------------------");
        $display("Frames checked: %0d", frames_checked);
        if (errors == 0) begin
            $display("RESULT: ALL TESTS PASSED");
            $finish;
        end
        else begin
            $display("RESULT: FAILED with %0d error(s)", errors);
            $fatal(1, "UART TX test failed");
        end
    end

    // Safety watchdog
    initial begin : watchdog
        #10ms;
        $fatal(1, "Simulation timeout");
    end

endmodule
