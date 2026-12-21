`timescale 1ns / 1ps

// -----------------------------------------------------------------------------
// Async FIFO testbench - project configuration (not the assignment one).
//
//   write side : 100 MHz (clk_a), one 1-cycle w_inc every 86.8 us
//                (= 115200 baud, 8N1 = 10 bit times per byte)
//   read  side :  70 MHz (clk_b), command parser drains the FIFO
//
// Tests
//   1. reset state
//   2. CDC latency of a single byte
//   3. 32-byte stream at the real baud rate, reader free running
//   4. reader stalled: FIFO fills to DEPTH, the next write is rejected
//   5. back-to-back writes at 100 MHz from empty (overflow guard)
//   6. 200-item random stress, random gaps on the write side
// -----------------------------------------------------------------------------
module async_fifo_tb #(
    parameter int unsigned DATA_WIDTH = 16,
    parameter int unsigned ADDR_WIDTH = 3,
    parameter int unsigned BAUD       = 115200,
    parameter int unsigned W_CLK_HZ   = 100_000_000,
    parameter int unsigned R_CLK_HZ   = 70_000_000
);

    localparam int unsigned DEPTH     = 1 << ADDR_WIDTH;
    localparam int unsigned BYTE_CLKS = (W_CLK_HZ * 10) / BAUD;   // 8N1 frame
    localparam real W_HALF = 1.0e9 / (2.0 * W_CLK_HZ);
    localparam real R_HALF = 1.0e9 / (2.0 * R_CLK_HZ);

    logic w_clk = 1'b1;
    logic r_clk = 1'b1;
    logic w_rst_n = 1'b0;
    logic r_rst_n = 1'b0;
    logic w_inc = 1'b0;
    logic r_inc = 1'b0;
    logic rd_enable = 1'b0;
    logic [DATA_WIDTH-1:0] w_data = '0;
    logic [DATA_WIDTH-1:0] r_data;
    logic w_full;
    logic r_empty;

    int  errors    = 0;
    int  w_count   = 0;
    int  r_count   = 0;
    int  max_occ   = 0;
    int  wr_idx    = 0;
    int  rd_idx    = 0;
    bit  chk_no_full = 1'b0;

    realtime t_wr = 0;
    realtime t_rd = 0;

    // Expected data model: written by the write monitor, checked by the read
    // monitor. Separate indices keep the two clock domains race free.
    logic [DATA_WIDTH-1:0] model [0:1023];

    async_fifo #(
        .DATA_WIDTH (DATA_WIDTH),
        .ADDR_WIDTH (ADDR_WIDTH)
    ) dut (
        .w_clk   (w_clk),
        .w_rst_n (w_rst_n),
        .w_inc   (w_inc),
        .w_data  (w_data),
        .w_full  (w_full),
        .r_clk   (r_clk),
        .r_rst_n (r_rst_n),
        .r_inc   (r_inc),
        .r_data  (r_data),
        .r_empty (r_empty)
    );

    always #(W_HALF) w_clk = ~w_clk;   // 100 MHz
    always #(R_HALF) r_clk = ~r_clk;   //  70 MHz

    // Reader request: one cycle after the FIFO reports data available.
    always @(negedge r_clk) begin
        if (!r_rst_n) r_inc <= 1'b0;
        else          r_inc <= rd_enable & ~r_empty;
    end

    // ---- write monitor: accepted writes ----
    always @(posedge w_clk) begin
        if (w_rst_n && w_inc && !w_full) begin
            if (wr_idx < 1024) model[wr_idx] = w_data;
            wr_idx++;
            w_count++;
            if ((w_count - r_count) > max_occ) max_occ = w_count - r_count;
            if (t_wr == 0) t_wr = $realtime;
        end
        if (w_rst_n && chk_no_full && w_full) begin
            errors++;
            $display("[%0t] ERROR: w_full asserted during a baud-paced stream", $realtime);
        end
    end

    // ---- read monitor: every accepted read must match the model ----
    // Sampled at the posedge, before the read pointer moves, so r_data still
    // belongs to the entry being consumed.
    always @(posedge r_clk) begin
        if (r_rst_n && r_inc && !r_empty) begin
            if (rd_idx >= wr_idx) begin
                errors++;
                $display("[%0t] ERROR: read while the model is empty", $realtime);
            end
            else begin
                if (r_data !== model[rd_idx]) begin
                    errors++;
                    $display("[%0t] ERROR: read %0h, expected %0h",
                             $realtime, r_data, model[rd_idx]);
                end
                rd_idx++;
            end
            if (r_count == 0) t_rd = $realtime;
            r_count++;
        end
    end

    // ---- stimulus helpers ----
    task automatic write_pulse(input logic [DATA_WIDTH-1:0] d);
        @(negedge w_clk);
        w_inc  = 1'b1;
        w_data = d;
        @(negedge w_clk);
        w_inc  = 1'b0;
    endtask

    // One byte per 8N1 frame at BAUD, like the UART RX data_valid strobe.
    task automatic write_baud(input logic [DATA_WIDTH-1:0] d);
        @(negedge w_clk);
        w_inc  = 1'b1;
        w_data = d;
        @(negedge w_clk);
        w_inc  = 1'b0;
        repeat (BYTE_CLKS - 2) @(negedge w_clk);
    endtask

    task automatic drain_and_check();
        rd_enable = 1'b1;
        wait (r_count == w_count);
        repeat (8) @(negedge r_clk);
        if (r_empty !== 1'b1) begin
            errors++;
            $display("[%0t] ERROR: FIFO not empty after drain", $realtime);
        end
    endtask

    // ---- main sequence ----
    initial begin
        w_rst_n = 1'b0;
        r_rst_n = 1'b0;
        repeat (10) @(negedge w_clk);
        w_rst_n = 1'b1;
        r_rst_n = 1'b1;
        repeat (10) @(negedge w_clk);

        $display("=== async_fifo : DATA_WIDTH=%0d  DEPTH=%0d  BYTE_CLKS=%0d ===",
                 DATA_WIDTH, DEPTH, BYTE_CLKS);
        $display("    w_clk=%0d MHz  r_clk=%0d MHz  baud=%0d",
                 W_CLK_HZ / 1_000_000, R_CLK_HZ / 1_000_000, BAUD);

        // ---- 1. reset state ----
        $display("--- Test 1: reset state ---");
        if (r_empty !== 1'b1) begin
            errors++;
            $display("[%0t] ERROR: r_empty != 1 after reset", $realtime);
        end
        if (w_full !== 1'b0) begin
            errors++;
            $display("[%0t] ERROR: w_full != 0 after reset", $realtime);
        end
        if (r_data !== {DATA_WIDTH{1'b0}}) begin
            errors++;
            $display("[%0t] ERROR: memory not cleared by reset (%0h)", $realtime, r_data);
        end

        // ---- 2. single byte, CDC latency ----
        $display("--- Test 2: single byte latency ---");
        rd_enable = 1'b1;
        write_pulse(8'hA5);
        wait (r_count == 1);
        $display("    write -> read latency = %0.1f ns (%0.1f w_clk cycles)",
                 (t_rd - t_wr), (t_rd - t_wr) * W_CLK_HZ / 1.0e9);

        // ---- 3. baud-paced stream, reader free running ----
        $display("--- Test 3: 32 bytes at %0d baud, reader free running ---", BAUD);
        max_occ      = 0;
        chk_no_full  = 1'b1;
        for (int i = 0; i < 32; i++) write_baud(8'h10 + i[DATA_WIDTH-1:0]);
        chk_no_full = 1'b0;
        wait (r_count == 33);
        repeat (4) @(negedge r_clk);
        if (r_count != 33) begin
            errors++;
            $display("[%0t] ERROR: %0d bytes read, expected 33", $realtime, r_count);
        end
        $display("    peak occupancy = %0d / %0d", max_occ, DEPTH);

        // ---- 4. reader stalled, baud-paced fill ----
        $display("--- Test 4: reader stalled, fill to DEPTH ---");
        rd_enable = 1'b0;
        wait (r_empty);
        repeat (4) @(negedge w_clk);
        for (int i = 0; i < DEPTH; i++) write_baud(8'h80 + i[DATA_WIDTH-1:0]);
        repeat (4) @(negedge w_clk);
        if (w_count != (33 + DEPTH)) begin
            errors++;
            $display("[%0t] ERROR: %0d writes accepted, expected %0d",
                     $realtime, w_count, 33 + DEPTH);
        end
        if (w_full !== 1'b1) begin
            errors++;
            $display("[%0t] ERROR: w_full not asserted with DEPTH entries", $realtime);
        end
        write_baud(8'hEE);                       // must be rejected
        repeat (4) @(negedge w_clk);
        if (w_count != (33 + DEPTH)) begin
            errors++;
            $display("[%0t] ERROR: write accepted while full", $realtime);
        end
        drain_and_check();
        if (w_full !== 1'b0) begin
            errors++;
            $display("[%0t] ERROR: w_full not released after drain", $realtime);
        end

        // ---- 5. back-to-back writes from empty, reader stalled ----
        $display("--- Test 5: 20 back-to-back writes at 100 MHz ---");
        rd_enable = 1'b0;
        @(negedge w_clk);
        w_inc = 1'b1;
        for (int i = 0; i < 20; i++) begin
            w_data = 8'hC0 + i[DATA_WIDTH-1:0];
            @(negedge w_clk);
        end
        w_inc = 1'b0;
        repeat (4) @(negedge w_clk);
        if (w_count != (33 + DEPTH + DEPTH)) begin
            errors++;
            $display("[%0t] ERROR: %0d writes accepted, expected %0d",
                     $realtime, w_count, 33 + 2 * DEPTH);
        end
        if (w_full !== 1'b1) begin
            errors++;
            $display("[%0t] ERROR: w_full not asserted after the burst", $realtime);
        end
        drain_and_check();

        // ---- 6. random stress ----
        $display("--- Test 6: 200-item random stress ---");
        max_occ   = 0;
        rd_enable = 1'b1;
        for (int i = 0; i < 200; i++) begin
            write_pulse($urandom);
            repeat ($urandom_range(0, 3)) @(negedge w_clk);
        end
        drain_and_check();
        if (rd_idx != wr_idx) begin
            errors++;
            $display("[%0t] ERROR: model mismatch, %0d written / %0d read",
                     $realtime, wr_idx, rd_idx);
        end

        $display("");
        $display("writes=%0d reads=%0d peak occupancy=%0d/%0d errors=%0d",
                 w_count, r_count, max_occ, DEPTH, errors);
        if (errors == 0) $display("RESULT: ALL TESTS PASSED");
        else             $display("RESULT: FAILED with %0d error(s)", errors);
        $finish;
    end

    // watchdog
    initial begin
        #20_000_000;
        $display("ERROR: testbench timeout");
        $finish;
    end

endmodule
