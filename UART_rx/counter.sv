`timescale 1ns / 1ps

module counter #(parameter prescale = 16, DATA_WIDTH = 8)(
    input  logic                          clk,
    input  logic                          rst_n,
    input  logic                          en,
    input  logic                          clr,
    input  logic                          data,
    output logic [$clog2(prescale)-1:0]   edge_cnt,
    output logic [$clog2(DATA_WIDTH)-1:0] bit_cnt
);
    
always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        edge_cnt <= 'b0;
        bit_cnt <= 'b0;
    end
    else begin
        if (clr) begin
            edge_cnt <= 'b0;
            bit_cnt <= 'b0;
        end
        else if (en) begin
            if (edge_cnt == (prescale-1)) begin
                edge_cnt <= 'b0;
                if (bit_cnt != (DATA_WIDTH-1) && data) begin
                    bit_cnt <= bit_cnt + 'b1;
                end
                else begin
                    bit_cnt <= 'b0;
                end
            end
            else begin
                edge_cnt <= edge_cnt + 'b1;
            end
        end
    end
end

endmodule