`timescale 1ns / 1ps

module data_sampl #(parameter prescale = 16)(
    input  logic                        clk,
    input  logic                        rst_n,
    input  logic [$clog2(prescale)-1:0] edge_cnt,
    input  logic                        dat_sampl_en,
    input  logic                        RX_in,
    output logic                        sampl_bit,
    output logic                        valid_bit
);

logic [2:0] samp;
localparam HALF_scal = prescale/2;

assign valid_bit = (edge_cnt == (HALF_scal+2));

assign sampl_bit = (samp[0] & samp[1]) | (samp[0] & samp[2]) | (samp[1] & samp[2]);

always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        samp <= 3'b0;
    end
    else begin
        if (dat_sampl_en) begin
            if (edge_cnt == (HALF_scal-1) || edge_cnt == (HALF_scal) || edge_cnt == (HALF_scal+1)) begin
                samp <= {RX_in,samp[2:1]};
            end
            else if (edge_cnt == 0) begin
                samp <= 3'b0;
            end
        end
    end
end

endmodule