`timescale 1ns / 1ps

// -----------------------------------------------------------------------------
// Simulation-only behavioral model of the clk_wiz_0 IP (used by the top-level
// testbench instead of the Xilinx MMCME2_ADV primitive).
//
// Port list matches the generated clk_wiz_0 wrapper:
//   clk_in1_p/n : 200 MHz LVDS board clock (not needed to generate clocks here)
//   reset       : active high, holds locked low
//   clk_out1    : 100 MHz -> clk_a
//   clk_out2    : 70 MHz  -> clk_b
//   locked      : goes high 32 clk_out1 cycles after reset release
//
// Not synthesizable; never add this file to the Vivado project.
// -----------------------------------------------------------------------------
module clk_wiz_0 (
    output logic clk_out1,
    output logic clk_out2,
    input  logic reset,
    output logic locked,
    input  logic clk_in1_p,
    input  logic clk_in1_n
);

    localparam real HALF_A_NS = 5.0;             // 100 MHz
    localparam real HALF_B_NS = 500.0 / 70.0;    // 70 MHz -> 7.142857 ns

    initial begin
        clk_out1 = 1'b0;
        forever #(HALF_A_NS) clk_out1 = ~clk_out1;
    end

    initial begin
        clk_out2 = 1'b0;
        forever #(HALF_B_NS) clk_out2 = ~clk_out2;
    end

    logic [4:0] lock_cnt;

    always_ff @(posedge clk_out1 or posedge reset) begin
        if (reset) begin
            lock_cnt <= '0;
            locked   <= 1'b0;
        end
        else if (!locked) begin
            lock_cnt <= lock_cnt + 1'b1;
            if (lock_cnt == 5'd31) locked <= 1'b1;
        end
    end

    // Input clock pins are intentionally unused by this behavioral model.
    logic unused_inputs;
    assign unused_inputs = clk_in1_p ^ clk_in1_n;

endmodule
