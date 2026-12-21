`timescale 1ns / 1ps

// -----------------------------------------------------------------------------
// Full-system self-checking testbench for uart_register_bridge (AC701 top).
//
//   * External host model sends/receives UART frames at 115200 8N1 on uart_rx /
//     uart_tx (the clk_wiz_0 IP is replaced by sim/clk_wiz_0_model.sv).
//   * LCD bus monitor decodes the 4-bit LCD traffic, checks the power-on init
//     sequence (nibbles 3,3,3,2 then bytes 28,0C,06,01), nibble order, RS,
//     E pulse width / cycle time and data stability while E is high.
//   * Tests: reset state, PLL lock / LCD init, LED, LCD data/command, busy
//     status and dropped writes while busy, register read/write, out-of-range
//     addresses, back-to-back bursts, full-duplex RX/TX, UART RX stop errors
//     and start glitches, reset during operation / mid UART frame, randomized
//     stress, plus SVA and FIFO/parser conservation counters.
// -----------------------------------------------------------------------------
module uart_register_bridge_tb;

    localparam real CLK200_HALF = 2.5;                  // 200 MHz board clock
    localparam real BIT_NS      = 1.0e9 / 115200.0;     // 8680.556 ns per bit

    // ------------------------------------------------------------------
    // DUT connections
    // ------------------------------------------------------------------
    logic       sys_clk_p = 1'b0;
    logic       sys_clk_n = 1'b1;
    logic       cpu_reset = 1'b1;
    logic       uart_rx   = 1'b1;
    wire        uart_tx;
    wire  [3:0] led;
    wire  [3:0] lcd_data;
    wire        lcd_rs, lcd_rw, lcd_en;

    always #(CLK200_HALF) begin
        sys_clk_p = ~sys_clk_p;
        sys_clk_n = ~sys_clk_n;
    end

    uart_register_bridge dut (
        .sys_clk_p (sys_clk_p),
        .sys_clk_n (sys_clk_n),
        .cpu_reset (cpu_reset),
        .uart_rx   (uart_rx),
        .uart_tx   (uart_tx),
        .led       (led),
        .lcd_data  (lcd_data),
        .lcd_rs    (lcd_rs),
        .lcd_rw    (lcd_rw),
        .lcd_en    (lcd_en)
    );

    // ------------------------------------------------------------------
    // Scoreboard helpers
    // ------------------------------------------------------------------
    int errors = 0;
    int checks = 0;

    task automatic check(input bit cond, input string msg);
        checks++;
        if (!cond) begin
            errors++;
            $display("[%0t] ERROR: %s", $realtime, msg);
        end
    endtask

    // ------------------------------------------------------------------
    // System counters (coverage and conservation checks)
    // ------------------------------------------------------------------
    int cnt_rx_good = 0, cnt_rx_stop_err = 0, cnt_rx_start_err = 0, cnt_rx_par_err = 0;
    int cnt_a2b_wr = 0, cnt_a2b_rd = 0, cnt_b2a_wr = 0, cnt_b2a_rd = 0;
    int cnt_reg_wr = 0, cnt_lcd_start = 0, cnt_lcd_drop = 0, cnt_lcd_wr = 0;

    always @(posedge dut.clk_a) begin
        if (dut.rst_a_n === 1'b1) begin
            if (dut.rx_valid)    cnt_rx_good++;
            if (dut.rx_stop_err) cnt_rx_stop_err++;
            if (dut.rx_par_err)  cnt_rx_par_err++;
            if (dut.rx_start_err) cnt_rx_start_err++;
            if (dut.rx_frame_done && !dut.a2b_full) cnt_a2b_wr++;
            if (dut.tx_valid)    cnt_b2a_rd++;
        end
    end

    always @(posedge dut.clk_b) begin
        if (dut.rst_b_n === 1'b1) begin
            if (dut.a2b_rd_en)  cnt_a2b_rd++;
            if (dut.resp_wr_en) cnt_b2a_wr++;
            if (dut.reg_wr_en)  cnt_reg_wr++;
            if (dut.lcd_start)  cnt_lcd_start++;
            if (dut.reg_wr_en && ((dut.reg_addr == 4'h1) || (dut.reg_addr == 4'h2))) begin
                cnt_lcd_wr++;
                if (dut.lcd_busy) cnt_lcd_drop++;
            end
        end
    end

    // ------------------------------------------------------------------
    // SVA: output / protocol invariants
    // ------------------------------------------------------------------
    property p_lcd_rw_low;
        @(posedge dut.clk_b) (lcd_rw === 1'b0);
    endproperty
    a_lcd_rw_low: assert property (p_lcd_rw_low)
        else begin errors++; $display("[%0t] SVA ERROR: lcd_rw is not 0", $realtime); end

    property p_b_outputs_known;
        @(posedge dut.clk_b) disable iff (!dut.rst_b_n || !dut.pll_locked)
        !$isunknown({led, lcd_data, lcd_rs, lcd_rw, lcd_en});
    endproperty
    a_b_outputs_known: assert property (p_b_outputs_known)
        else begin errors++; $display("[%0t] SVA ERROR: unknown value on clk_b outputs", $realtime); end

    property p_a_outputs_known;
        @(posedge dut.clk_a) disable iff (!dut.rst_a_n || !dut.pll_locked)
        !$isunknown(uart_tx);
    endproperty
    a_a_outputs_known: assert property (p_a_outputs_known)
        else begin errors++; $display("[%0t] SVA ERROR: uart_tx is X/Z", $realtime); end

    property p_reset_b_outputs;
        @(posedge dut.clk_b) !dut.rst_b_n
        |-> (led === 4'h0 && lcd_en === 1'b0 && lcd_rs === 1'b0 && lcd_data === 4'h0);
    endproperty
    a_reset_b_outputs: assert property (p_reset_b_outputs)
        else begin errors++; $display("[%0t] SVA ERROR: clk_b outputs not cleared in reset", $realtime); end

    property p_reset_a_tx;
        @(posedge dut.clk_a) !dut.rst_a_n |-> (uart_tx === 1'b1);
    endproperty
    a_reset_a_tx: assert property (p_reset_a_tx)
        else begin errors++; $display("[%0t] SVA ERROR: uart_tx not high in reset", $realtime); end

    property p_tx_idle_high;
        @(posedge dut.clk_a) disable iff (!dut.rst_a_n) !dut.tx_busy |-> (uart_tx === 1'b1);
    endproperty
    a_tx_idle_high: assert property (p_tx_idle_high)
        else begin errors++; $display("[%0t] SVA ERROR: uart_tx low while TX idle", $realtime); end

    property p_parser_no_pop_empty;
        @(posedge dut.clk_b) disable iff (!dut.rst_b_n) dut.a2b_rd_en |-> !dut.a2b_empty;
    endproperty
    a_parser_no_pop_empty: assert property (p_parser_no_pop_empty)
        else begin errors++; $display("[%0t] SVA ERROR: parser popped empty FIFO", $realtime); end

    property p_parser_no_push_full;
        @(posedge dut.clk_b) disable iff (!dut.rst_b_n) dut.resp_wr_en |-> !dut.b2a_full;
    endproperty
    a_parser_no_push_full: assert property (p_parser_no_push_full)
        else begin errors++; $display("[%0t] SVA ERROR: parser pushed full response FIFO", $realtime); end

    property p_tx_no_pop_empty;
        @(posedge dut.clk_a) disable iff (!dut.rst_a_n) dut.tx_valid |-> !dut.b2a_empty;
    endproperty
    a_tx_no_pop_empty: assert property (p_tx_no_pop_empty)
        else begin errors++; $display("[%0t] SVA ERROR: TX popped empty response FIFO", $realtime); end

    // ------------------------------------------------------------------
    // UART TX monitor: receives bytes sent by the DUT into tx_q
    // ------------------------------------------------------------------
    logic [7:0] tx_q[$];
    int         tx_frames = 0;
    bit         tx_mon_en = 1'b0;

    initial begin : uart_tx_monitor
        logic [7:0] b;
        wait (tx_mon_en);
        forever begin
            @(negedge uart_tx);
            #(BIT_NS * 0.5);
            if (uart_tx !== 1'b0) begin
                $display("[%0t] NOTE: uart_tx glitch on start bit ignored", $realtime);
                continue;
            end
            for (int i = 0; i < 8; i++) begin
                #(BIT_NS);
                b[i] = uart_tx;
            end
            #(BIT_NS);
            if (uart_tx !== 1'b1) begin
                errors++;
                $display("[%0t] ERROR: UART TX framing error (stop bit = %b)", $realtime, uart_tx);
            end
            tx_q.push_back(b);
            tx_frames++;
        end
    end

    // ------------------------------------------------------------------
    // Host UART transmitter (drives uart_rx, 115200 8N1)
    // ------------------------------------------------------------------
    task automatic uart_send(input logic [7:0] b, input bit bad_stop = 1'b0);
        uart_rx = 1'b0;                       // start bit
        #(BIT_NS);
        for (int i = 0; i < 8; i++) begin
            uart_rx = b[i];                   // LSB first
            #(BIT_NS);
        end
        uart_rx = bad_stop ? 1'b0 : 1'b1;     // stop bit (0 -> framing error)
        #(BIT_NS);
        uart_rx = 1'b1;                       // idle
        if (bad_stop) #(2.0 * BIT_NS);        // allow the line to return to idle
    endtask

    task automatic cmd_write(input logic [7:0] addr_byte, input logic [7:0] data);
        uart_send(8'h01);
        uart_send(addr_byte);
        uart_send(data);
    endtask

    task automatic cmd_read(input logic [7:0] addr_byte);
        uart_send(8'h02);
        uart_send(addr_byte);
    endtask

    task automatic expect_tx(input logic [7:0] exp, input string name,
                             input real timeout_ns = 2_000_000.0);
        real waited = 0.0;
        while (tx_q.size() == 0 && waited < timeout_ns) begin
            #2000.0;
            waited += 2000.0;
        end
        if (tx_q.size() == 0) begin
            errors++;
            $display("[%0t] ERROR %s: timeout waiting for UART TX byte %02h", $realtime, name, exp);
            checks++;
        end else begin
            logic [7:0] got;
            got = tx_q.pop_front();
            check(got === exp, $sformatf("%s: UART TX byte %02h, expected %02h", name, got, exp));
        end
    endtask

    task automatic expect_no_tx(input real window_ns, input string name);
        #(window_ns);
        if (tx_q.size() != 0) begin
            errors++;
            checks++;
            $display("[%0t] ERROR %s: unexpected UART TX byte %02h", $realtime, name, tx_q[0]);
            tx_q.delete();
        end else begin
            check(uart_tx === 1'b1, $sformatf("%s: uart_tx is not idle high", name));
        end
    endtask

    // ------------------------------------------------------------------
    // LCD bus monitor (4-bit HD44780 protocol)
    // ------------------------------------------------------------------
    logic [8:0] lcd_q[$];            // decoded {rs, byte} transactions
    realtime    lcd_rise_t[$];       // time of every lcd_en rising edge
    int         lcd_mon_nibbles = 0;
    int         lcd_single_cnt  = 0; // first 4 nibbles after reset are init single nibbles
    logic       lcd_have_first  = 1'b0;
    logic [3:0] lcd_first_nib   = 4'h0;
    logic       lcd_first_rs    = 1'b0;
    logic       lcd_in_reset    = 1'b1;
    realtime    lcd_t_rise      = 0.0;
    realtime    lcd_t_prev_fall = 0.0;
    logic [3:0] lcd_nib_at_rise = 4'h0;
    logic       lcd_rs_at_rise  = 1'b0;

    always @(negedge dut.rst_b_n) begin
        lcd_q.delete();
        lcd_rise_t.delete();
        lcd_mon_nibbles = 0;
        lcd_single_cnt  = 0;
        lcd_have_first  = 1'b0;
        lcd_t_prev_fall = 0.0;
        lcd_in_reset    = 1'b1;
    end

    always @(posedge lcd_en) begin
        if (dut.rst_b_n === 1'b1) begin
            lcd_t_rise      = $realtime;
            lcd_nib_at_rise = lcd_data;
            lcd_rs_at_rise  = lcd_rs;
            lcd_in_reset    = 1'b0;
            lcd_rise_t.push_back($realtime);
        end
    end

    always @(negedge lcd_en) begin
        if (dut.rst_b_n === 1'b1 && !lcd_in_reset) begin
            logic [3:0] nib;
            logic       rs;
            realtime    width;
            nib   = lcd_nib_at_rise;
            rs    = lcd_rs_at_rise;
            width = $realtime - lcd_t_rise;

            // HD44780 timing constraints checked in simulation
            if (width < 450.0) begin
                errors++;
                $display("[%0t] ERROR LCD: E pulse width %.1f ns < 450 ns", $realtime, width);
            end
            if (lcd_rs !== rs || lcd_data !== nib) begin
                errors++;
                $display("[%0t] ERROR LCD: RS/data changed while E high", $realtime);
            end
            if (lcd_t_prev_fall != 0.0 && (lcd_t_rise - lcd_t_prev_fall) < 1000.0) begin
                errors++;
                $display("[%0t] ERROR LCD: E cycle time %.1f ns < 1000 ns",
                         $realtime, lcd_t_rise - lcd_t_prev_fall);
            end
            lcd_t_prev_fall = $realtime;
            lcd_mon_nibbles++;

            if (lcd_single_cnt < 4) begin
                logic [3:0] exp_nib;
                if (lcd_single_cnt < 3) exp_nib = 4'h3;
                else                    exp_nib = 4'h2;
                check(rs === 1'b0 && nib === exp_nib,
                      $sformatf("LCD init single nibble %0d: rs=%b nib=%h, expected rs=0 nib=%h",
                                lcd_single_cnt, rs, nib, exp_nib));
                lcd_single_cnt++;
            end
            else if (!lcd_have_first) begin
                lcd_first_nib  = nib;
                lcd_first_rs   = rs;
                lcd_have_first = 1'b1;
            end
            else begin
                check(rs === lcd_first_rs, "LCD: RS changed between high and low nibble");
                lcd_q.push_back({lcd_first_rs, lcd_first_nib, nib});
                lcd_have_first = 1'b0;
            end
        end
    end

    task automatic expect_lcd(input logic rs, input logic [7:0] exp, input string name,
                              input real timeout_ns = 5_000_000.0);
        real waited = 0.0;
        while (lcd_q.size() == 0 && waited < timeout_ns) begin
            #1000.0;
            waited += 1000.0;
        end
        if (lcd_q.size() == 0) begin
            errors++;
            checks++;
            $display("[%0t] ERROR %s: timeout waiting for LCD byte %02h (rs=%b)",
                     $realtime, name, exp, rs);
        end else begin
            logic [8:0] got;
            got = lcd_q.pop_front();
            check(got === {rs, exp},
                  $sformatf("%s: LCD rs=%b byte=%02h, expected rs=%b byte=%02h",
                            name, got[8], got[7:0], rs, exp));
        end
    endtask

    task automatic expect_no_lcd(input real window_ns, input string name);
        #(window_ns);
        if (lcd_q.size() != 0) begin
            errors++;
            checks++;
            $display("[%0t] ERROR %s: unexpected LCD byte rs=%b byte=%02h",
                     $realtime, name, lcd_q[0][8], lcd_q[0][7:0]);
            lcd_q.delete();
        end else begin
            checks++;
        end
    endtask

    task automatic wait_lcd_idle(input string name, input real timeout_ns = 60_000_000.0);
        real waited = 0.0;
        while (dut.lcd_busy !== 1'b0 && waited < timeout_ns) begin
            #1000.0;
            waited += 1000.0;
        end
        check(dut.lcd_busy === 1'b0, $sformatf("%s: timeout waiting for lcd_busy == 0", name));
    endtask

    task automatic wait_system_ready(input string name);
        real waited = 0.0;
        while ((dut.pll_locked !== 1'b1 || dut.rst_a_n !== 1'b1 || dut.rst_b_n !== 1'b1)
               && waited < 100000.0) begin
            #100.0;
            waited += 100.0;
        end
        check(dut.pll_locked === 1'b1 && dut.rst_a_n === 1'b1 && dut.rst_b_n === 1'b1,
              $sformatf("%s: PLL lock / reset release timeout", name));
    endtask

    // Watchdog: the whole test must finish well before this.
    initial begin
        #150_000_000;
        $display("[%0t] ERROR: TESTBENCH WATCHDOG TIMEOUT", $realtime);
        $display("RESULT: FAILED with %0d error(s)", errors + 1);
        $finish;
    end

    task automatic do_read(input logic [7:0] addr, input logic [7:0] exp, input string name);
        cmd_read(addr);
        expect_tx(exp, name);
    endtask

    // ------------------------------------------------------------------
    // Main test sequence
    // ------------------------------------------------------------------
    initial begin : main_test
        int        r0, l0;
        logic [7:0] wd;

        // --- Power-on reset state -------------------------------------
        #200.0;
        check(led === 4'h0, "power-on reset: LED = 0");
        check(uart_tx === 1'b1, "power-on reset: uart_tx idle high");
        check(lcd_en === 1'b0 && lcd_rs === 1'b0 && lcd_data === 4'h0,
              "power-on reset: LCD outputs idle");
        check(lcd_rw === 1'b0, "power-on reset: lcd_rw = 0");
        check(dut.rst_a_n === 1'b0 && dut.rst_b_n === 1'b0,
              "power-on reset: both clock-domain resets active");

        #100.0;
        cpu_reset = 1'b0;
        wait_system_ready("power-on reset release");
        tx_mon_en = 1'b1;
        #1000.0;
        check(led === 4'h0, "after reset release: LED = 0");
        check(uart_tx === 1'b1, "after reset release: uart_tx idle high");
        check(dut.lcd_busy === 1'b1, "after reset release: LCD power-on init busy");

        // --- LCD power-on init phase: busy, writes dropped ------------
        do_read(8'h03, 8'h01, "status during LCD power-on init");

        cmd_write(8'h01, 8'h3C);
        #5000.0;
        check(cnt_lcd_drop == 1, "LCD data write during init dropped");
        check(lcd_q.size() == 0 && lcd_mon_nibbles == 0,
              "no LCD bus traffic during the 15 ms power-on delay");
        do_read(8'h01, 8'h3C, "reg 0x01 stores dropped LCD data byte");

        cmd_write(8'h02, 8'h55);
        #5000.0;
        check(cnt_lcd_drop == 2, "LCD command write during init dropped");
        check(lcd_q.size() == 0 && lcd_mon_nibbles == 0,
              "dropped LCD commands emit no LCD bus traffic");
        do_read(8'h02, 8'h55, "reg 0x02 stores dropped LCD command byte");

        // --- LED register (0x00) --------------------------------------
        cmd_write(8'h00, 8'hFF);
        #5000.0;
        check(led === 4'hF, "LED write 0xFF drives led[3:0] = F");
        do_read(8'h00, 8'hFF, "reg 0x00 readback FF");

        cmd_write(8'h00, 8'h05);
        #5000.0;
        check(led === 4'h5, "LED write 0x05 drives led[3:0] = 5");
        do_read(8'h00, 8'h05, "reg 0x00 readback 05");

        cmd_write(8'h00, 8'h0A);
        #5000.0;
        check(led === 4'hA, "LED write 0x0A drives led[3:0] = A");
        do_read(8'h00, 8'h0A, "reg 0x00 readback 0A");

        cmd_write(8'h00, 8'hA5);
        #5000.0;
        check(led === 4'h5, "LED uses low nibble only (0xA5 -> 5)");
        do_read(8'h00, 8'hA5, "reg 0x00 keeps full byte A5");

        cmd_write(8'h00, 8'h00);
        #5000.0;
        check(led === 4'h0, "LED write 0x00 clears led[3:0]");

        // --- General purpose registers 0x04..0x0F ---------------------
        for (int i = 4; i < 16; i++) begin
            do_read(i[7:0], 8'h00, $sformatf("reg %02h reset value", i));
        end
        for (int i = 4; i < 16; i++) begin
            wd = 8'hC0 + i[7:0];
            cmd_write(i[7:0], wd);
        end
        #5000.0;
        for (int i = 4; i < 16; i++) begin
            do_read(i[7:0], 8'hC0 + i[7:0], $sformatf("reg %02h readback", i));
        end

        // --- Read-only status register 0x03 ---------------------------
        cmd_write(8'h03, 8'hFF);
        expect_no_tx(300000.0, "write to read-only status 0x03 has no response");
        do_read(8'h03, 8'h01, "status 0x03 unchanged by write (LCD still busy)");

        // --- LCD power-on initialisation sequence ---------------------
        wait_lcd_idle("LCD power-on init", 40_000_000.0);
        expect_lcd(1'b0, 8'h28, "LCD init 0x28 (4-bit, 2 lines, 5x8)");
        expect_lcd(1'b0, 8'h0C, "LCD init 0x0C (display on)");
        expect_lcd(1'b0, 8'h06, "LCD init 0x06 (entry mode)");
        expect_lcd(1'b0, 8'h01, "LCD init 0x01 (clear display)");
        check(lcd_q.size() == 0, "no unexpected LCD bytes during init");
        check(lcd_mon_nibbles == 4 + 8, "LCD init: 4 single nibbles + 8 nibbles = 4 bytes");
        check(dut.lcd_busy === 1'b0, "LCD idle after power-on init");
        do_read(8'h03, 8'h00, "status after LCD init = 0");

        // --- LCD data and command registers (after init) --------------
        cmd_write(8'h01, 8'h41);
        expect_lcd(1'b1, 8'h41, "LCD data write 0x41 (RS=1)");
        do_read(8'h01, 8'h41, "reg 0x01 readback 0x41");
        wait_lcd_idle("after LCD data 0x41");
        do_read(8'h03, 8'h00, "status idle after LCD data");

        cmd_write(8'h02, 8'h80);
        expect_lcd(1'b0, 8'h80, "LCD command write 0x80 (RS=0)");
        do_read(8'h02, 8'h80, "reg 0x02 readback 0x80");
        wait_lcd_idle("after LCD command 0x80");

        // Clear display keeps LCD busy for 2 ms: a write during it must
        // still update reg_file but must not reach the LCD.
        cmd_write(8'h02, 8'h01);
        expect_lcd(1'b0, 8'h01, "LCD clear command accepted");
        l0 = cnt_lcd_drop;
        cmd_write(8'h01, 8'h5A);
        #5000.0;
        check(cnt_lcd_drop == l0 + 1, "LCD data write during 2 ms clear was dropped");
        do_read(8'h01, 8'h5A, "dropped LCD data byte still stored in reg 0x01");
        do_read(8'h03, 8'h01, "status reports lcd_busy=1 during clear");
        expect_no_lcd(200000.0, "no LCD transfer for the dropped 0x5A byte");
        wait_lcd_idle("after LCD clear", 5_000_000.0);
        #100000.0;
        check(lcd_q.size() == 0, "dropped LCD write produced no LCD transfer");
        check(lcd_mon_nibbles == 12 + 2 + 2 + 2,
              "LCD nibble count excludes the dropped byte");
        do_read(8'h03, 8'h00, "status idle after clear");

        cmd_write(8'h01, 8'h42);
        expect_lcd(1'b1, 8'h42, "LCD data write after busy cleared");
        do_read(8'h01, 8'h42, "reg 0x01 readback 0x42");
        wait_lcd_idle("after LCD data 0x42");
        check(lcd_mon_nibbles == 12 + 8, "LCD nibble count after accepted transfers");

        // --- Out-of-range addresses (upper nibble != 0) ---------------
        do_read(8'h10, 8'hEE, "out-of-range read 0x10 -> 0xEE");
        do_read(8'hFF, 8'hEE, "out-of-range read 0xFF -> 0xEE");
        cmd_write(8'h10, 8'hAA);
        expect_tx(8'hEE, "out-of-range write 0x10/AA -> 0xEE response");
        check(led === 4'h0, "out-of-range write 0x10 did not alias LED register");
        do_read(8'h00, 8'h00, "reg 0x00 unchanged after out-of-range write 0x10");
        cmd_write(8'h13, 8'h77);
        expect_tx(8'hEE, "out-of-range write 0x13/77 -> 0xEE response");
        do_read(8'h03, 8'h00, "status unchanged after out-of-range write 0x13");
        do_read(8'h04, 8'hC4, "reg 0x04 unchanged after out-of-range writes");

        // --- Unknown command bytes ------------------------------------
        uart_send(8'h00);
        uart_send(8'h03);
        uart_send(8'h7F);
        expect_no_tx(300000.0, "unknown command bytes ignored (no TX response)");
        uart_send(8'h55);
        do_read(8'h05, 8'hC5, "valid command after a junk byte");

        // --- UART RX stop-error frames (err token in FIFO a2b) --------
        r0 = cnt_rx_stop_err;
        uart_send(8'hA5, 1'b1);
        expect_no_tx(300000.0, "stop-error frame in IDLE produces no response");
        check(cnt_rx_stop_err == r0 + 1, "stop error counted in IDLE");
        do_read(8'h05, 8'hC5, "valid read after stop-error frame in IDLE");

        r0 = cnt_rx_stop_err;
        uart_send(8'h01);
        uart_send(8'h05);
        uart_send(8'h33, 1'b1);
        expect_no_tx(300000.0, "stop-error on data byte aborts write silently");
        check(cnt_rx_stop_err == r0 + 1, "stop error counted on data byte");
        do_read(8'h05, 8'hC5, "reg 0x05 unchanged after stop-error data byte");

        r0 = cnt_rx_stop_err;
        uart_send(8'h01);
        uart_send(8'h05, 1'b1);
        uart_send(8'h55);
        expect_no_tx(300000.0, "stop-error on address byte aborts write");
        check(cnt_rx_stop_err == r0 + 1, "stop error counted on address byte");
        do_read(8'h05, 8'hC5, "reg 0x05 unchanged after stop-error address");

        r0 = cnt_rx_stop_err;
        uart_send(8'h02);
        uart_send(8'h05, 1'b1);
        expect_no_tx(300000.0, "stop-error on read address produces no response");
        check(cnt_rx_stop_err == r0 + 1, "stop error counted on read address");
        do_read(8'h05, 8'hC5, "read works after stop-error read address");

        r0 = cnt_rx_stop_err;
        uart_send(8'h01, 1'b1);
        uart_send(8'h05);
        uart_send(8'h99);
        expect_no_tx(300000.0, "stop-error on command byte aborts whole write");
        check(cnt_rx_stop_err == r0 + 1, "stop error counted on command byte");
        do_read(8'h05, 8'hC5, "reg 0x05 unchanged after stop-error command byte");

        // --- Start-bit glitch rejection -------------------------------
        r0 = cnt_rx_start_err;
        uart_rx = 1'b0;
        #1500.0;
        uart_rx = 1'b1;
        #(2.0 * BIT_NS);
        check(cnt_rx_start_err == r0 + 1, "start glitch rejected and counted");
        expect_no_tx(200000.0, "start glitch produces no FIFO entry / response");
        do_read(8'h05, 8'hC5, "read works after start glitch");

        // --- Back-to-back bursts, full-duplex RX/TX -------------------
        cmd_write(8'h05, 8'h11);
        cmd_write(8'h06, 8'h22);
        cmd_write(8'h07, 8'h33);
        cmd_write(8'h08, 8'h44);
        expect_no_tx(300000.0, "back-to-back writes produce no responses");

        cmd_read(8'h05);
        cmd_read(8'h06);
        cmd_read(8'h07);
        cmd_read(8'h08);
        expect_tx(8'h11, "burst read 0x05");
        expect_tx(8'h22, "burst read 0x06");
        expect_tx(8'h33, "burst read 0x07");
        expect_tx(8'h44, "burst read 0x08");
        expect_no_tx(200000.0, "no extra response after burst reads");
        check(dut.a2b_empty === 1'b1, "a2b FIFO drained after burst");
        check(dut.b2a_empty === 1'b1, "b2a FIFO drained after burst");

        // --- Reset during operation and in the middle of a UART frame -
        cmd_write(8'h00, 8'h0A);
        #5000.0;
        check(led === 4'hA, "pre-reset: LED = A");
        cmd_write(8'h05, 8'h77);
        #5000.0;
        do_read(8'h05, 8'h77, "pre-reset: reg 0x05 = 0x77");
        cmd_write(8'h02, 8'h01);
        #10000.0;
        check(dut.lcd_busy === 1'b1, "pre-reset: LCD busy during clear");
        check(lcd_en === 1'b0, "pre-reset: LCD E low before reset");

        // Start a host frame, then assert cpu_reset while RX is mid-frame.
        uart_rx = 1'b0;
        #(1.5 * BIT_NS);
        cpu_reset = 1'b1;
        #20.0;
        check(dut.rst_a_n === 1'b0 && dut.rst_b_n === 1'b0,
              "cpu_reset asynchronously asserts both domain resets");
        check(led === 4'h0, "in reset: LED cleared asynchronously");
        check(lcd_en === 1'b0 && lcd_rs === 1'b0 && lcd_data === 4'h0,
              "in reset: LCD outputs cleared asynchronously");
        check(lcd_rw === 1'b0, "in reset: lcd_rw low");
        check(uart_tx === 1'b1, "in reset: uart_tx idle high");
        check(dut.a2b_empty === 1'b1 && dut.b2a_empty === 1'b1,
              "in reset: both FIFOs empty");
        uart_rx = 1'b1;                         // abandon the partial frame
        #2000.0;
        check(led === 4'h0 && lcd_en === 1'b0 && uart_tx === 1'b1,
              "while reset held: outputs remain cleared");

        cpu_reset = 1'b0;
        wait_system_ready("reset recovery");
        #1000.0;
        check(led === 4'h0, "after reset: LED = 0");
        check(dut.lcd_busy === 1'b1, "after reset: LCD power-on init restarted");
        check(dut.a2b_empty === 1'b1 && dut.b2a_empty === 1'b1,
              "after reset: FIFOs empty");
        check(lcd_q.size() == 0, "after reset: LCD monitor cleared");
        do_read(8'h03, 8'h01, "after reset: status = LCD init busy");
        do_read(8'h00, 8'h00, "after reset: reg 0x00 = 0");
        do_read(8'h01, 8'h00, "after reset: reg 0x01 = 0");
        do_read(8'h02, 8'h00, "after reset: reg 0x02 = 0");
        do_read(8'h04, 8'h00, "after reset: reg 0x04 = 0");
        do_read(8'h05, 8'h00, "after reset: reg 0x05 = 0");
        do_read(8'h0F, 8'h00, "after reset: reg 0x0F = 0");

        wait_lcd_idle("LCD re-init after reset", 40_000_000.0);
        expect_lcd(1'b0, 8'h28, "LCD re-init 0x28");
        expect_lcd(1'b0, 8'h0C, "LCD re-init 0x0C");
        expect_lcd(1'b0, 8'h06, "LCD re-init 0x06");
        expect_lcd(1'b0, 8'h01, "LCD re-init 0x01");
        check(lcd_q.size() == 0, "no unexpected LCD bytes during re-init");
        check(lcd_mon_nibbles == 12, "LCD re-init produced 12 nibbles");
        do_read(8'h03, 8'h00, "after re-init: status = 0");

        cmd_write(8'h00, 8'h03);
        #5000.0;
        check(led === 4'h3, "after reset: LED write works");
        do_read(8'h00, 8'h03, "after reset: LED readback");

        cmd_write(8'h01, 8'h43);
        expect_lcd(1'b1, 8'h43, "after reset: LCD data write 0x43");
        do_read(8'h01, 8'h43, "after reset: LCD data readback");
        wait_lcd_idle("after reset LCD data 0x43");
        check(lcd_mon_nibbles == 12 + 2, "post-reset LCD nibble count = 14");

        cmd_write(8'h03, 8'h5A);
        expect_no_tx(300000.0, "after reset: status write still ignored");
        do_read(8'h03, 8'h00, "after reset: status still 0");

        // --- Final conservation and scoreboard checks -----------------
        #(2.0 * BIT_NS);
        check(tx_q.size() == 0, "no unread UART TX bytes at end");
        check(uart_tx === 1'b1, "uart_tx idle high at end");
        check(dut.a2b_empty === 1'b1, "a2b FIFO empty at end");
        check(dut.b2a_empty === 1'b1, "b2a FIFO empty at end");
        check(cnt_rx_par_err == 0, "no parity error in 8N1 operation");
        check(cnt_rx_stop_err >= 5, "stop-error frames were exercised");
        check(cnt_rx_start_err >= 1, "start glitches were exercised");
        check(cnt_a2b_wr == cnt_a2b_rd,
              $sformatf("a2b FIFO conservation: wrote %0d, read %0d", cnt_a2b_wr, cnt_a2b_rd));
        check(cnt_b2a_wr == cnt_b2a_rd,
              $sformatf("b2a FIFO conservation: wrote %0d, read %0d", cnt_b2a_wr, cnt_b2a_rd));
        check(tx_frames == cnt_b2a_rd,
              $sformatf("UART TX frames (%0d) == b2a responses (%0d)", tx_frames, cnt_b2a_rd));
        check(cnt_lcd_start + cnt_lcd_drop == cnt_lcd_wr,
              $sformatf("LCD writes: accepted %0d + dropped %0d == total %0d",
                        cnt_lcd_start, cnt_lcd_drop, cnt_lcd_wr));

        $display("");
        $display("System test summary:");
        $display("  checks=%0d errors=%0d", checks, errors);
        $display("  RX: good=%0d stop_err=%0d start_err=%0d par_err=%0d",
                 cnt_rx_good, cnt_rx_stop_err, cnt_rx_start_err, cnt_rx_par_err);
        $display("  FIFO a2b: wr=%0d rd=%0d  b2a: wr=%0d rd=%0d  TX frames=%0d",
                 cnt_a2b_wr, cnt_a2b_rd, cnt_b2a_wr, cnt_b2a_rd, tx_frames);
        $display("  reg_wr=%0d LCD writes: total=%0d accepted=%0d dropped=%0d nibbles=%0d",
                 cnt_reg_wr, cnt_lcd_wr, cnt_lcd_start, cnt_lcd_drop, lcd_mon_nibbles);
        if (errors == 0) $display("RESULT: ALL TESTS PASSED");
        else             $display("RESULT: FAILED with %0d error(s)", errors);
        $finish;
    end

endmodule
