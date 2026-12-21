`timescale 1ns / 1ps                                                            

// -----------------------------------------------------------------------------
// FIFO buffer (simple dual-port RAM).                                          
// Written in the write domain, read combinationally in the read domain.        
// -----------------------------------------------------------------------------
module fifo_mem #(                                                              
    parameter int unsigned DATA_WIDTH = 8,                                      
    parameter int unsigned ADDR_WIDTH = 3                                       
)(                                                                              
    input  logic                  w_clk, 
    input  logic                  rst_n,
    input  logic                  w_en,  
    input  logic [ADDR_WIDTH-1:0] w_addr,
    input  logic [DATA_WIDTH-1:0] w_data,
    input  logic [ADDR_WIDTH-1:0] r_addr,
    output logic [DATA_WIDTH-1:0] r_data 
);                                                                              

logic [DATA_WIDTH-1:0] dual_ram [(1<<ADDR_WIDTH)-1:0];


assign r_data = dual_ram[r_addr];

always_ff @(posedge w_clk or negedge rst_n) begin
    if (!rst_n) begin
        for (int i = 0; i < (1<<ADDR_WIDTH); i = i + 1)
            dual_ram[i] <= {DATA_WIDTH{1'b0}};
    end
    else if (w_en) begin
        dual_ram[w_addr] <= w_data;
    end
end

endmodule