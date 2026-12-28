// Simple 8N1 UART receiver with 2-FF input synchronizer, mid-bit sampling,
// start-bit glitch rejection, and framing error detection.
module uart_rx #(
    parameter CLKS_PER_BIT = 434   // 50 MHz / 115200 baud
) (
    input  wire       clk,
    input  wire       reset,
    input  wire       rx_in,
    output reg  [7:0] data_out,
    output reg        valid,       // pulses HIGH for 1 clk on valid byte
    output reg        frame_err    // pulses HIGH if stop bit was LOW
);

    localparam ST_IDLE  = 2'd0;
    localparam ST_START = 2'd1;
    localparam ST_DATA  = 2'd2;
    localparam ST_STOP  = 2'd3;

    // 2-FF synchronizer to safely bring async rx_in into clk domain
    reg rx_s1, rx_s2;
    always @(posedge clk) begin
        if (reset) begin
            rx_s1 <= 1'b1;
            rx_s2 <= 1'b1;
        end else begin
            rx_s1 <= rx_in;
            rx_s2 <= rx_s1;
        end
    end

    reg [1:0]  state;
    reg [15:0] clk_cnt;
    reg [2:0]  bit_idx;
    reg [7:0]  rx_byte;

    always @(posedge clk) begin
        if (reset) begin
            state     <= ST_IDLE;
            clk_cnt   <= 0;
            bit_idx   <= 0;
            rx_byte   <= 0;
            data_out  <= 0;
            valid     <= 1'b0;
            frame_err <= 1'b0;
        end else begin
            valid     <= 1'b0;
            frame_err <= 1'b0;

            case (state)
                ST_IDLE: begin
                    clk_cnt <= 0;
                    bit_idx <= 0;
                    if (rx_s2 == 1'b0) // possible start bit
                        state <= ST_START;
                end

                // Check middle of start bit to reject short noise glitches
                ST_START: begin
                    if (clk_cnt == (CLKS_PER_BIT / 2) - 1) begin
                        clk_cnt <= 0;
                        if (rx_s2 == 1'b0)
                            state <= ST_DATA;
                        else
                            state <= ST_IDLE; // false start (glitch)
                    end else begin
                        clk_cnt <= clk_cnt + 1;
                    end
                end

                // Sample each data bit at its center
                ST_DATA: begin
                    if (clk_cnt == CLKS_PER_BIT - 1) begin
                        clk_cnt          <= 0;
                        rx_byte[bit_idx] <= rx_s2;
                        if (bit_idx == 3'd7) begin
                            bit_idx <= 0;
                            state   <= ST_STOP;
                        end else begin
                            bit_idx <= bit_idx + 1;
                        end
                    end else begin
                        clk_cnt <= clk_cnt + 1;
                    end
                end

                // Verify stop bit is HIGH
                ST_STOP: begin
                    if (clk_cnt == CLKS_PER_BIT - 1) begin
                        clk_cnt <= 0;
                        if (rx_s2 == 1'b1) begin
                            data_out <= rx_byte;
                            valid    <= 1'b1;
                        end else begin
                            frame_err <= 1'b1;
                        end
                        state <= ST_IDLE;
                    end else begin
                        clk_cnt <= clk_cnt + 1;
                    end
                end

                default: state <= ST_IDLE;
            endcase
        end
    end

endmodule
