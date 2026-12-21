`timescale 1ns / 1ps

// -----------------------------------------------------------------------------
// Two-flop synchronizer for a multi-bit gray-coded pointer.
// Gray coding changes only one bit per increment, so the destination domain
// can never sample an inconsistent pointer value.
// -----------------------------------------------------------------------------
module df_sync #(
    parameter int unsigned ptr_WIDTH = 4
)(
    input  logic             clk,
    input  logic             rst_n,
    input  logic [ptr_WIDTH-1:0] async_in,
    output logic [ptr_WIDTH-1:0] sync_out
);

    (* ASYNC_REG = "TRUE" *) logic [ptr_WIDTH-1:0] sync_ff1;
    (* ASYNC_REG = "TRUE" *) logic [ptr_WIDTH-1:0] sync_ff2;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            sync_ff1 <= '0;
            sync_ff2 <= '0;
        end
        else begin
            sync_ff1 <= async_in;
            sync_ff2 <= sync_ff1;
        end
    end

    assign sync_out = sync_ff2;

endmodule
