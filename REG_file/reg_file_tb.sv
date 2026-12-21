`timescale 1ns / 1ps

// -----------------------------------------------------------------------------
// reg_file testbench (clk_b = 70 MHz).
//
// Self-checking against a reference memory updated on the same clock edge.
//
// Tests
//   1. reset clears every location
//   2. single write / readback, all other locations untouched
//   3. w_en = 0 holds the old data (no write)
//   4. read is purely combinational (r_data follows r_addr without a clock edge)
//   5. write every address with a unique pattern, read back all
//   6. back-to-back writes on consecutive clock edges
//   7. write and read of the same address in the same cycle (new data appears)
//   8. asynchronous reset clears everything, also while w_en is held high
//   9. boundary addresses 0 and DEPTH-1
//  10. 500 random cycles checked every cycle against the model
// -----------------------------------------------------------------------------
module reg_file_tb #(
    parameter int unsigned DATA_WIDTH = 8,
    parameter int unsigned DEPTH      = 16,
    parameter int unsigned CLK_HZ     = 70_000_000
);

    localparam int unsigned AW   = $clog2(DEPTH);
    localparam real         HALF = 1.0e9 / (2.0 * CLK_HZ);

    logic                  clk    = 1'b1;
    logic                  rst_n  = 1'b0;
    logic                  w_en   = 1'b0;
    logic [AW-1:0]         w_addr = '0;
    logic [AW-1:0]         r_addr = '0;
    logic [DATA_WIDTH-1:0] w_data = '0;
    logic [DATA_WIDTH-1:0] r_data;

    logic [DATA_WIDTH-1:0] model [DEPTH];

    int errors = 0;
    int checks = 0;
    int writes = 0;
    int unsigned seed = 32'hC0FFEE11;

    reg_file #(
        .DATA_WIDTH (DATA_WIDTH),
        .DEPTH      (DEPTH)
    ) dut (
        .clk    (clk),
        .rst_n  (rst_n),
        .w_en   (w_en),
        .w_addr (w_addr),
        .r_addr (r_addr),
        .w_data (w_data),
        .r_data (r_data)
    );

    always #(HALF) clk = ~clk;

    // Reference memory: same reset / write semantics as the DUT.
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            for (int i = 0; i < DEPTH; i++) model[i] <= '0;
        end
        else if (w_en) begin
            model[w_addr] <= w_data;
            writes++;
        end
    end

    task automatic fail(input string message);
        errors++;
        $display("[%0t] ERROR: %s", $time, message);
    endtask

    // Sweep the read port through every address and compare with the model.
    // r_addr changes between clock edges, so the check also proves that the
    // read path is combinational.
    task automatic check_all(input string tag);
        for (int i = 0; i < DEPTH; i++) begin
            r_addr = AW'(i);
            #1;
            checks++;
            if (r_data !== model[i]) begin
                errors++;
                $display("[%0t] ERROR %s: addr %0d r_data=%02h expected %02h",
                         $time, tag, i, r_data, model[i]);
            end
        end
    endtask

    task automatic check_addr(input int a, input string tag);
        logic [DATA_WIDTH-1:0] exp;
        r_addr = AW'(a);
        #1;
        exp = model[a];
        checks++;
        if (r_data !== exp) begin
            errors++;
            $display("[%0t] ERROR %s: addr %0d r_data=%02h expected %02h",
                     $time, tag, a, r_data, exp);
        end
    endtask

    // One write: w_en is high for exactly one rising clock edge.
    task automatic wr(input int a, input logic [DATA_WIDTH-1:0] d);
        @(negedge clk);
        w_en   = 1'b1;
        w_addr = AW'(a);
        w_data = d;
        @(negedge clk);
        w_en   = 1'b0;
    endtask

    task automatic do_reset();
        @(negedge clk);
        rst_n = 1'b0;
        w_en  = 1'b0;
        repeat (3) @(negedge clk);
        rst_n = 1'b1;
        @(negedge clk);
    endtask

    // ---- main sequence ----
    initial begin
        logic [DATA_WIDTH-1:0] pat;

        rst_n = 1'b0;
        repeat (4) @(negedge clk);
        rst_n = 1'b1;
        repeat (2) @(negedge clk);

        $display("=== reg_file : DATA_WIDTH=%0d  DEPTH=%0d  CLK=%0d MHz ===",
                 DATA_WIDTH, DEPTH, CLK_HZ / 1_000_000);

        // ---- 1. reset state ----
        $display("--- Test 1: reset state ---");
        check_all("T1 reset");
        for (int i = 0; i < DEPTH; i++) begin
            if (r_data !== '0) fail("T1 non-zero after reset");
        end

        // ---- 2. single write / readback ----
        $display("--- Test 2: single write / readback ---");
        wr(5, 8'hA5);
        check_all("T2 after write addr 5");
        check_addr(5, "T2 read addr 5");

        // ---- 3. w_en = 0 does not write ----
        $display("--- Test 3: w_en = 0 holds the old data ---");
        @(negedge clk);
        w_en = 1'b0; w_addr = AW'(5); w_data = 8'h55;
        repeat (3) @(negedge clk);
        check_addr(5, "T3 addr 5 must still be A5");

        // ---- 4. combinational read ----
        $display("--- Test 4: read is combinational ---");
        @(negedge clk);
        r_addr = AW'(5);
        #1;
        checks++;
        if (r_data !== 8'hA5) fail("T4 addr 5 not visible combinationally");
        r_addr = AW'(0);
        #1;
        checks++;
        if (r_data !== 8'h00) fail("T4 addr 0 not visible combinationally");
        // Change r_addr twice without any clock edge in between.
        r_addr = AW'(5);
        #0.5;
        checks++;
        if (r_data !== 8'hA5) fail("T4 addr 5 wrong before any clock edge");
        r_addr = AW'(0);
        #0.5;
        checks++;
        if (r_data !== 8'h00) fail("T4 addr 0 wrong before any clock edge");

        // ---- 5. write every address, read back all ----
        $display("--- Test 5: write every address, read back all ---");
        for (int i = 0; i < DEPTH; i++) begin
            pat = DATA_WIDTH'((i * 37 + 8'h5A) ^ 8'hC3);
            wr(i, pat);
        end
        check_all("T5 all addresses");

        // ---- 6. back-to-back writes on consecutive clocks ----
        $display("--- Test 6: back-to-back writes ---");
        @(negedge clk);
        w_en = 1'b1;
        for (int i = 0; i < 2 * DEPTH; i++) begin
            w_addr = AW'(i % DEPTH);
            w_data = DATA_WIDTH'((i * 11 + 8'h21) & {DATA_WIDTH{1'b1}});
            @(negedge clk);
        end
        w_en = 1'b0;
        check_all("T6 after back-to-back writes");

        // ---- 7. write and read the same address in one cycle ----
        $display("--- Test 7: same-cycle write and read of one address ---");
        @(negedge clk);
        r_addr = AW'(7);
        #1;
        if (r_data !== model[7]) fail("T7 pre-write value wrong");
        w_en   = 1'b1;
        w_addr = AW'(7);
        w_data = 8'h5A;
        @(negedge clk);                 // rising edge happened in between
        w_en   = 1'b0;
        #1;
        checks++;
        if (r_data !== 8'h5A) fail("T7 new data not visible after the write edge");
        check_all("T7 all addresses after same-cycle write");

        // ---- 8. asynchronous reset ----
        $display("--- Test 8: asynchronous reset ---");
        @(negedge clk);
        rst_n  = 1'b0;
        w_en   = 1'b1;                  // held high across reset on purpose
        w_addr = AW'(3);
        w_data = 8'hFF;
        #1;
        check_all("T8 during reset, w_en high");
        repeat (2) begin
            @(posedge clk);
            #1;
        end
        check_all("T8 reset must dominate w_en");
        @(negedge clk);
        rst_n = 1'b1;
        w_en  = 1'b0;
        @(negedge clk);
        check_all("T8 after reset release");
        wr(3, 8'h77);
        check_all("T8 write works after reset");

        // ---- 9. boundary addresses ----
        $display("--- Test 9: boundary addresses ---");
        wr(0, 8'h11);
        wr(DEPTH - 1, 8'hE1);
        check_all("T9 boundaries");

        // ---- 10. random stress ----
        $display("--- Test 10: random stress (500 cycles) ---");
        for (int n = 0; n < 500; n++) begin
            @(negedge clk);
            w_en   = ($urandom(seed) % 10) < 7;       // ~70 % writes
            w_addr = AW'($urandom(seed) % DEPTH);
            w_data = DATA_WIDTH'($urandom(seed));
            r_addr = AW'($urandom(seed) % DEPTH);
            #1;
            checks++;
            if (r_data !== model[r_addr]) begin
                errors++;
                $display("[%0t] ERROR T10 cycle %0d: r_addr=%0d r_data=%02h expected %02h",
                         $time, n, r_addr, r_data, model[r_addr]);
            end
        end
        @(negedge clk);
        w_en = 1'b0;
        check_all("T10 after random stress");

        $display("");
        $display("checks=%0d  writes=%0d  errors=%0d", checks, writes, errors);
        if (errors == 0) $display("RESULT: ALL TESTS PASSED");
        else             $display("RESULT: FAILED with %0d error(s)", errors);
        $finish;
    end

    // watchdog
    initial begin
        #2_000_000;
        $display("ERROR: testbench timeout");
        $finish;
    end

endmodule
