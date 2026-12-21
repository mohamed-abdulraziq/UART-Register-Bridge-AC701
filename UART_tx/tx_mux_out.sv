`timescale 1ns / 1ps

module tx_mux_out (
    input  logic       ser_data,
    input  logic       par_bit,
    input  logic [1:0] mux_sel,
    output logic       tx_out
);

    always_comb begin
        case (mux_sel)
            2'b00: tx_out = 1'b1;
            2'b01: tx_out = 1'b0;
            2'b10: tx_out = ser_data;
            2'b11: tx_out = par_bit;
            default: tx_out = 1'b1;
        endcase
    end

endmodule
