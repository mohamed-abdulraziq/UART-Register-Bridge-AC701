`timescale 1ns / 1ps

module parity_calc #(
    parameter int DATA_WIDTH = 8
)(
    input  logic                  clk,
    input  logic                  rst_n,
    input  logic                  data_valid,
    input  logic                  busy,
    input  logic                  par_typ,
    input  logic [DATA_WIDTH-1:0] p_data,
    output logic                  par_bit
);

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            par_bit <= 1'b0;
        end
        else if (data_valid && !busy) begin
            par_bit <= par_typ ? ~(^p_data) : (^p_data);
        end
    end

endmodule
