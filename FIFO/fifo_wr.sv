`timescale 1ns / 1ps

// -----------------------------------------------------------------------------
// Write pointer (gray coded) and the full flag.
// One extra pointer bit distinguishes full from empty (a full lap apart).
// The synchronized write pointer is already registered, so the
// combinational comparison is glitch free and conservative. it can only de-assert
// late, never early, so the FIFO can never overflow.
// -----------------------------------------------------------------------------
module fifo_wr #(
    parameter int unsigned ADDR_WIDTH = 3
)(
    input  logic                  w_clk,
    input  logic                  w_rst_n,
    input  logic                  w_inc,
    input  logic [ADDR_WIDTH:0]   r_ptr_gray_sync,
    output logic [ADDR_WIDTH-1:0] w_addr,
    output logic                  w_full,
    output logic [ADDR_WIDTH:0]   w_ptr_gray
);

    logic [ADDR_WIDTH:0] w_bin, w_bin_next;
    logic [ADDR_WIDTH:0] w_gray, w_gray_next;

    assign w_bin_next  = w_bin + (w_inc & ~w_full);
    assign w_gray_next = (w_bin_next >> 1) ^ w_bin_next;

    always_ff @(posedge w_clk or negedge w_rst_n) begin
        if (!w_rst_n) begin
            w_bin  <= '0;
            w_gray <= '0;
        end
        else begin
            w_bin  <= w_bin_next;
            w_gray <= w_gray_next;
        end
    end

    assign w_addr     = w_bin[ADDR_WIDTH-1:0];
    assign w_ptr_gray = w_gray;
    assign w_full     = (w_gray == {~r_ptr_gray_sync[ADDR_WIDTH:ADDR_WIDTH-1],
                                    r_ptr_gray_sync[ADDR_WIDTH-2:0]});

endmodule
