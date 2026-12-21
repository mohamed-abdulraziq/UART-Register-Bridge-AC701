module Reset_Sync(
    input  logic clk,
    input  logic rst_n,
    output logic sync_rst_n
);

(* ASYNC_REG = "TRUE" *) logic [1:0] stages;
    
assign sync_rst_n = stages[1];

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            stages <= 2'b00;
        end
        else begin
            stages <= {stages[0],1'b1};
        end
    end
endmodule