module in_sync(
    input  logic clk,
    input  logic rst_n,
    input  logic raw_data,
    output logic sync_data
);
    

(* ASYNC_REG = "TRUE" *) logic [1:0] stages;

assign sync_data = stages[1];

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            stages <= 2'b11; // for IDLE state in UART
        end
        else begin
            stages <= {stages[0],raw_data};
        end
    end


endmodule