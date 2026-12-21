`timescale 1ns / 1ps

module serializer #(
    parameter int DATA_WIDTH = 8
)(
    input  logic                  clk,
    input  logic                  rst_n,
    input  logic                  data_valid,
    input  logic                  busy,
    input  logic [DATA_WIDTH-1:0] p_data,
    input  logic                  ser_en,
    output logic                  ser_done,
    output logic                  ser_data
);

    localparam int COUNT_WIDTH = $clog2(DATA_WIDTH + 1);
    localparam logic [COUNT_WIDTH-1:0] DATA_BITS = DATA_WIDTH;

    logic [DATA_WIDTH-1:0]  shift_reg;
    logic [COUNT_WIDTH-1:0] bit_count;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            shift_reg <= '0;
            bit_count <= '0;
            ser_data  <= 1'b0;
        end
        else if (data_valid && !busy) begin
            ser_data  <= p_data[0];
            shift_reg <= p_data >> 1;
            bit_count <= 1;
        end
        else if (ser_en && (bit_count < DATA_BITS)) begin
            ser_data  <= shift_reg[0];
            shift_reg <= shift_reg >> 1;
            bit_count <= bit_count + 1'b1;
        end
    end

    assign ser_done = (bit_count == DATA_BITS);

endmodule
