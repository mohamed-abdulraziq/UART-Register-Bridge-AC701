`timescale 1ns / 1ps                                                            

// -----------------------------------------------------------------------------
// Read pointer (gray coded) and the empty flag.                                
// Empty when the next read pointer equals the synchronized write pointer.      
// The synchronized write pointer is already registered, so the
// combinational comparison is glitch free and conservative. it can only de-assert     
// late, never early, so the FIFO can never underflow.                          
// -----------------------------------------------------------------------------
module fifo_rd #(                                                               
    parameter int unsigned ADDR_WIDTH = 3                                       
)(                                                                              
    input  logic                  r_clk,                                        
    input  logic                  r_rst_n,                                      
    input  logic                  r_inc,                                        
    input  logic [ADDR_WIDTH:0]   w_ptr_gray_sync,                              
    output logic [ADDR_WIDTH-1:0] r_addr,                                       
    output logic                  r_empty,                                      
    output logic [ADDR_WIDTH:0]   r_ptr_gray                                    
);                                                                              

logic [ADDR_WIDTH:0] r_bin, r_bin_next;
logic [ADDR_WIDTH:0] r_gray, r_gray_next;

assign r_bin_next  = r_bin + (r_inc & ~r_empty);
assign r_gray_next = (r_bin_next >> 1) ^ r_bin_next;

always_ff @(posedge r_clk or negedge r_rst_n) begin
    if (!r_rst_n) begin
        r_bin  <= '0;
        r_gray <= '0;
    end
    else begin
        r_bin  <= r_bin_next;
        r_gray <= r_gray_next;
    end
end

assign r_addr     = r_bin[ADDR_WIDTH-1:0];
assign r_ptr_gray = r_gray;
assign r_empty    = (r_gray == w_ptr_gray_sync);

endmodule