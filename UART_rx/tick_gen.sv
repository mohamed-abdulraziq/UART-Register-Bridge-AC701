`timescale 1ns / 1ps

module tick_gen #(
    parameter int unsigned CLK_HZ   = 100_000_000,
    parameter int unsigned BAUD     = 115200,
    parameter int unsigned PRESCALE = 16
)(
    input  logic clk,
    input  logic rst_n,        // rst_n_sync from Reset_Sync
    output logic sample_tick   // 1 clk pulse
);

    localparam int unsigned SAMPLE_RATE   = BAUD * PRESCALE;
    localparam int unsigned CLKS_PER_TICK = (CLK_HZ + (SAMPLE_RATE / 2)) / SAMPLE_RATE;
    localparam int unsigned CNT_WIDTH    = $clog2(CLKS_PER_TICK + 1);
    localparam logic [CNT_WIDTH-1:0] LAST_COUNT = CLKS_PER_TICK - 1;

    logic [CNT_WIDTH-1:0] baud_cnt;

    always_ff @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            baud_cnt <= '0;
            sample_tick <= 1'b0;
        end
        else if (baud_cnt == LAST_COUNT) begin
            baud_cnt <= '0;
            sample_tick <= 1'b1;
        end
        else begin
            sample_tick <= 1'b0;
            baud_cnt <= baud_cnt + 1'b1;
        end
    end    
endmodule