module cmd_parser#(parameter FIFO1_WIDTH = 9, FIFO2_WIDTH = 8, REG_DEPTH = 16, parameter logic [7:0] ERR_BYTE = 8'hEE)
 (
    input  logic                          clk, 
    input  logic                          rst_n,

    // from fifo1_a2b      
    input  logic [FIFO1_WIDTH-1:0]        rx_data,     // {err, data}
    input  logic                          rx_empty,
    output logic                          rx_rd_en,    // 1-cycle pop

    // reg file
    input  logic [FIFO2_WIDTH-1:0]        reg_rdata,
    output logic                          reg_wr_en,
    output logic [$clog2(REG_DEPTH)-1:0]  reg_addr,
    output logic [FIFO2_WIDTH-1:0]        reg_wdata,
    output logic [$clog2(REG_DEPTH)-1:0]  reg_raddr,
    
    // to fifo2_b2a
    input  logic                          resp_full,
    output logic                          resp_wr_en,
    output logic [FIFO2_WIDTH-1:0]        resp_data
);


logic [$clog2(REG_DEPTH)-1:0] addr_latch;
logic [FIFO2_WIDTH-1:0]       data_latch;
logic                         bad_addr;

typedef enum logic [2:0] {
        IDLE      = 3'b000,
        GET_WADDR = 3'b001,
        GET_DATA  = 3'b011,
        EXEC_WR   = 3'b010,
        GET_RADDR = 3'b110,
        EXEC_RD   = 3'b111,
        SEND_ERR  = 3'b101
} cmd_state_t;

    cmd_state_t state, next_state;


always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin 
        addr_latch <= '0; 
        data_latch <= '0;
    end
    else if (rx_rd_en) begin
        if (state == GET_WADDR || state == GET_RADDR) addr_latch <= rx_data[$clog2(REG_DEPTH)-1:0];
        if (state == GET_DATA)                        data_latch <= rx_data[FIFO2_WIDTH-1:0];
    end
end


always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n)       bad_addr <= 1'b0;
    else if (rx_rd_en && (state == GET_WADDR || state == GET_RADDR))
                      bad_addr <= |rx_data[FIFO2_WIDTH-1:$clog2(REG_DEPTH)];
end

always_ff @(posedge clk or negedge rst_n) begin
    if (!rst_n) begin
        state <= IDLE;
    end else begin
        state <= next_state;
    end
end

always_comb begin
    next_state = state;
    rx_rd_en   = 1'b0;
    reg_wr_en  = 1'b0;
    reg_addr   =  'b0;
    reg_wdata  =  'b0;
    reg_raddr  =  'b0;
    resp_wr_en = 1'b0;
    resp_data  =  'b0;
    case (state)
        IDLE: begin
            if (!rx_empty) begin
                rx_rd_en = 1'b1;
                if (rx_data[FIFO1_WIDTH-1]) begin
                    next_state = IDLE;        
                end
                else if (rx_data[FIFO1_WIDTH-2:0] == 'd1) begin
                    next_state = GET_WADDR;
                end
                else if (rx_data[FIFO1_WIDTH-2:0] == 'd2) begin
                    next_state = GET_RADDR;
                end
                else begin
                    next_state = IDLE;        
                end
            end
            else begin
               next_state = IDLE;        
            end
        end
        GET_WADDR: begin
            if (!rx_empty) begin
                rx_rd_en = 1'b1;
                if (rx_data[FIFO1_WIDTH-1]) begin
                    next_state = IDLE;  
                end
                else begin
                    next_state = GET_DATA;
                end
            end 
            else begin
                next_state = GET_WADDR;
            end
        end
        GET_DATA: begin
            if (!rx_empty) begin
                rx_rd_en = 1'b1;
                if (rx_data[FIFO1_WIDTH-1]) begin
                    next_state = IDLE;    
                end
                else if (bad_addr) begin               
                    next_state = SEND_ERR;
                end 
                else begin
                    next_state = EXEC_WR;
                end
            end 
            else begin
                next_state = GET_DATA;
            end            
        end
        EXEC_WR: begin
            reg_wr_en  = 1;
            reg_addr   = addr_latch;
            reg_wdata  = data_latch;
            next_state = IDLE;
        end
        GET_RADDR: begin
            if (!rx_empty) begin
                rx_rd_en = 1'b1;
                if (rx_data[FIFO1_WIDTH-1]) begin
                    next_state = IDLE;  
                end
                else if (|rx_data[FIFO1_WIDTH-2:$clog2(REG_DEPTH)]) begin               
                    next_state = SEND_ERR;
                end 
                else begin
                    next_state = EXEC_RD;
                end
            end 
            else begin
                next_state = GET_RADDR;
            end
        end
        EXEC_RD:  begin
            reg_raddr  = addr_latch;
            if (!resp_full) begin
                resp_wr_en = 1'b1;
                resp_data  = reg_rdata;
                next_state = IDLE;
            end
            else begin
                next_state = EXEC_RD;
            end
        end
        SEND_ERR:begin
            if (!resp_full) begin
                resp_wr_en = 1'b1;
                resp_data  = ERR_BYTE;
                next_state = IDLE;
            end
            else begin
                next_state = SEND_ERR;
            end
        end
        default: begin
            next_state = IDLE;
        end
    endcase
end

endmodule