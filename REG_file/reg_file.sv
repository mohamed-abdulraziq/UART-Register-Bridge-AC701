module reg_file #(parameter DATA_WIDTH = 8, DEPTH = 16) 
(
    input   logic                     clk,
    input   logic                     rst_n,
    input   logic                     w_en,
    input   logic [$clog2(DEPTH)-1:0] w_addr, 
    input   logic [$clog2(DEPTH)-1:0] r_addr, 
    input   logic [DATA_WIDTH-1:0]    w_data,
    output  logic [DATA_WIDTH-1:0]    r_data
);

logic [DATA_WIDTH-1:0] reg_file [DEPTH-1:0];

assign r_data = reg_file[r_addr];

always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        for(int i = 0; i < DEPTH; i = i + 1) 
            reg_file[i] <= {DATA_WIDTH{1'b0}};
    end
    else if (w_en) begin
        reg_file[w_addr] <= w_data;
    end
end
    
endmodule