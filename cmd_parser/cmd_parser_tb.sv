`timescale 1ns / 1ps

// -----------------------------------------------------------------------------
// cmd_parser testbench (clk_b = 70 MHz).
//
// The FIFOs and the register file are behavioral models inside the testbench,
// so only the parser is under test:
//   fifo_a2b : rx_q   (9-bit {err, data})
//   fifo_b2a : resp_q (8-bit response bytes)
//   reg file : regs[REG_DEPTH] (write on posedge, combinational read)
//
// Tests
//   1. reset state
//   2. single WRITE   01 03 5A  -> reg[3] = 5A, no response
//   3. single READ    02 03     -> response 5A
//   4. write + read back every register
//   5. unknown command is ignored
//   6. error token in the middle of a write frame
//   7. response FIFO full -> response is held, not lost
//   8. gapless burst (10 bytes available at once)
//   9. WRITE with an out-of-range address -> no write, response ERR_BYTE
//  10. READ  with an out-of-range address -> response ERR_BYTE
// -----------------------------------------------------------------------------
module cmd_parser_tb #(
    parameter int unsigned REG_DEPTH = 16,
    parameter int unsigned CLK_HZ    = 70_000_000,
    parameter logic [7:0]  ERR_BYTE  = 8'hEE
);

    localparam real HALF = 1.0e9 / (2.0 * CLK_HZ);
    localparam int unsigned AW = $clog2(REG_DEPTH);

    logic clk   = 1'b1;
    logic rst_n = 1'b0;

    // ---- fifo_a2b model ----
    logic [8:0] rx_data  = 9'h000;
    logic       rx_empty = 1'b1;
    logic       rx_rd_en;
    logic [8:0] rx_q[$];

    // ---- reg file model ----
    logic          reg_wr_en;
    logic [AW-1:0] reg_addr;
    logic [7:0]    reg_wdata;
    logic [AW-1:0] reg_raddr;
    logic [7:0]    reg_rdata;
    logic [7:0]    regs [REG_DEPTH];

    // ---- fifo_b2a model ----
    logic       resp_full = 1'b0;
    logic       resp_wr_en;
    logic [7:0] resp_data;
    logic [7:0] resp_q[$];

    int errors    = 0;
    int wr_pulses = 0;
    int wr_expect = 0;

    cmd_parser dut (
        .clk        (clk),
        .rst_n      (rst_n),
        .rx_data    (rx_data),
        .rx_empty   (rx_empty),
        .rx_rd_en   (rx_rd_en),
        .reg_rdata  (reg_rdata),
        .reg_wr_en  (reg_wr_en),
        .reg_addr   (reg_addr),
        .reg_wdata  (reg_wdata),
        .reg_raddr  (reg_raddr),
        .resp_full  (resp_full),
        .resp_wr_en (resp_wr_en),
        .resp_data  (resp_data)
    );

    always #(HALF) clk = ~clk;

    // ---- reg file model ----
    always @(posedge clk) begin
        if (!rst_n) begin
            for (int i = 0; i < REG_DEPTH; i++) regs[i] <= '0;
        end
        else if (reg_wr_en) begin
            regs[reg_addr] <= reg_wdata;
            wr_pulses++;
        end
    end

    assign reg_rdata = regs[reg_raddr];

    // ---- response capture ----
    always @(posedge clk) begin
        if (resp_wr_en && !resp_full) resp_q.push_back(resp_data);
    end

    // ---- rx pop: NBA so the parser samples the old rx_data this cycle ----
    always @(posedge clk) begin
        if (rx_rd_en && rx_empty) begin
            errors++;
            $display("[%0t] ERROR: rx_rd_en asserted while the FIFO is empty", $realtime);
        end
        if (rx_rd_en && !rx_empty) begin
            void'(rx_q.pop_front());
            if (rx_q.size() == 0) begin
                rx_empty <= 1'b1;
                rx_data  <= 9'h000;
            end
            else begin
                rx_data <= rx_q[0];
            end
        end
    end

    // ---- helpers ----
    task automatic push_byte(input logic [8:0] b);
        rx_q.push_back(b);
        rx_empty = 1'b0;
        rx_data  = rx_q[0];
    endtask

    task automatic send_paced(input logic [8:0] b);
        @(negedge clk);
        push_byte(b);
    endtask

    task automatic wait_rx_drained();
        int guard = 0;
        while (rx_q.size() != 0 && guard < 2000) begin
            @(negedge clk);
            guard++;
        end
        repeat (6) @(negedge clk);
    endtask

    task automatic expect_resp(input logic [7:0] exp, input string name);
        int guard = 0;
        while (resp_q.size() == 0 && guard < 500) begin
            @(negedge clk);
            guard++;
        end
        if (resp_q.size() == 0) begin
            errors++;
            $display("[%0t] ERROR %s: no response (expected %02h)", $realtime, name, exp);
        end
        else begin
            if (resp_q[0] !== exp) begin
                errors++;
                $display("[%0t] ERROR %s: response %02h, expected %02h",
                         $realtime, name, resp_q[0], exp);
            end
            void'(resp_q.pop_front());
        end
    endtask

    task automatic expect_no_resp(input string name);
        repeat (10) @(negedge clk);
        if (resp_q.size() != 0) begin
            errors++;
            $display("[%0t] ERROR %s: unexpected response %02h", $realtime, name, resp_q[0]);
            while (resp_q.size() != 0) void'(resp_q.pop_front());
        end
    endtask

    task automatic check(input bit ok, input string msg);
        if (!ok) begin
            errors++;
            $display("[%0t] ERROR: %s", $realtime, msg);
        end
    endtask

    // ---- main sequence ----
    initial begin
        rst_n = 1'b0;
        repeat (5) @(negedge clk);
        rst_n = 1'b1;
        repeat (2) @(negedge clk);

        $display("=== cmd_parser : REG_DEPTH=%0d  CLK=%0d MHz  ERR_BYTE=%02h ===",
                 REG_DEPTH, CLK_HZ / 1_000_000, ERR_BYTE);

        // ---- 1. reset state ----
        $display("--- Test 1: reset state ---");
        check(rx_rd_en   === 1'b0, "T1 rx_rd_en != 0");
        check(reg_wr_en  === 1'b0, "T1 reg_wr_en != 0");
        check(resp_wr_en === 1'b0, "T1 resp_wr_en != 0");
        check(resp_q.size() == 0,  "T1 response queue not empty");

        // ---- 2. single WRITE ----
        $display("--- Test 2: WRITE 01 03 5A ---");
        send_paced(9'h001);
        send_paced(9'h003);
        send_paced(9'h05A);
        wr_expect++;
        expect_no_resp("T2");
        check(regs[3] === 8'h5A,      "T2 reg[3] != 5A");
        check(rx_q.size() == 0,       "T2 rx bytes left in the FIFO");
        check(wr_pulses == wr_expect, "T2 reg_wr_en pulse count");

        // ---- 3. single READ ----
        $display("--- Test 3: READ 02 03 ---");
        send_paced(9'h002);
        send_paced(9'h003);
        expect_resp(8'h5A, "T3 read reg 3");
        check(rx_q.size() == 0, "T3 rx bytes left in the FIFO");

        // ---- 4. write + read back every register ----
        $display("--- Test 4: write + read back all %0d registers ---", REG_DEPTH);
        for (int i = 0; i < REG_DEPTH; i++) begin
            send_paced(9'h001);
            send_paced({5'h00, i[3:0]});
            send_paced({1'b0, i[7:0]} + 9'd1);
            wr_expect++;
        end
        wait_rx_drained();
        check(wr_pulses == wr_expect, "T4 reg_wr_en pulse count");

        for (int i = 0; i < REG_DEPTH; i++) begin
            send_paced(9'h002);
            send_paced({5'h00, i[3:0]});
        end
        for (int i = 0; i < REG_DEPTH; i++) begin
            expect_resp(8'(i + 1), "T4 readback");
        end
        check(rx_q.size() == 0, "T4 rx bytes left in the FIFO");

        // ---- 5. unknown command ----
        $display("--- Test 5: unknown command ignored ---");
        send_paced(9'h003);
        send_paced(9'h002);
        send_paced(9'h000);
        expect_resp(8'h01, "T5 read reg 0 after an unknown command");
        wait_rx_drained();

        // ---- 6. error token in the middle of a write ----
        $display("--- Test 6: error token in the middle of a write frame ---");
        send_paced(9'h001);
        send_paced(9'h003);
        send_paced({1'b1, 8'h77});          // corrupted data byte
        send_paced(9'h002);
        send_paced(9'h003);
        expect_resp(8'h04, "T6 read reg 3 after the aborted write");
        check(regs[3] === 8'h04,      "T6 reg[3] modified by the aborted write");
        check(wr_pulses == wr_expect, "T6 reg_wr_en pulsed for the aborted write");
        wait_rx_drained();

        // ---- 7. response FIFO full ----
        $display("--- Test 7: response FIFO full -> response held ---");
        @(negedge clk);
        resp_full = 1'b1;
        send_paced(9'h002);
        send_paced(9'h003);
        repeat (20) @(negedge clk);
        check(resp_q.size() == 0, "T7 response pushed while resp_full = 1");
        resp_full = 1'b0;
        expect_resp(8'h04, "T7 stalled response");
        check(rx_q.size() == 0, "T7 rx FIFO not drained");

        // ---- 8. gapless burst ----
        $display("--- Test 8: gapless burst (10 bytes at once) ---");
        @(negedge clk);
        push_byte(9'h001); push_byte(9'h000); push_byte(9'h0AA);
        push_byte(9'h001); push_byte(9'h001); push_byte(9'h0BB);
        push_byte(9'h002); push_byte(9'h000);
        push_byte(9'h002); push_byte(9'h001);
        wr_expect += 2;
        expect_resp(8'hAA, "T8 read reg 0");
        expect_resp(8'hBB, "T8 read reg 1");
        wait_rx_drained();
        check(regs[0] === 8'hAA, "T8 reg[0] != AA");
        check(regs[1] === 8'hBB, "T8 reg[1] != BB");

        // ---- 9. WRITE with an out-of-range address ----
        $display("--- Test 9: WRITE with an out-of-range address -> %02h ---", ERR_BYTE);
        send_paced(9'h001);
        send_paced(9'h013);                 // 0x13 is not a valid address
        send_paced(9'h099);
        expect_resp(ERR_BYTE, "T9 bad-address write reply");
        check(wr_pulses == wr_expect, "T9 reg_wr_en pulsed for a bad address");
        check(regs[3] === 8'h04,      "T9 reg[3] overwritten by the truncated address");
        check(rx_q.size() == 0,       "T9 rx FIFO not drained (data byte left?)");

        // ---- 10. READ with an out-of-range address ----
        $display("--- Test 10: READ with an out-of-range address -> %02h ---", ERR_BYTE);
        send_paced(9'h002);
        send_paced(9'h014);
        expect_resp(ERR_BYTE, "T10 bad-address read reply");
        check(rx_q.size() == 0, "T10 rx FIFO not drained");

        send_paced(9'h002);
        send_paced(9'h000);
        expect_resp(8'hAA, "T10 read reg 0 after the error frames");

        // ---- summary ----
        check(wr_pulses == wr_expect, "final reg_wr_en pulse count");
        check(rx_q.size() == 0,       "final rx FIFO not empty");
        check(resp_q.size() == 0,     "final response queue not empty");

        $display("");
        $display("writes=%0d  errors=%0d", wr_pulses, errors);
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
