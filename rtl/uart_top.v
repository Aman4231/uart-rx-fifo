// DE10-Lite UART TX/RX + FIFO Top-Level Demo (115200 baud, 8N1)
//
// Controls:
//   SW[7:0] = Byte to send (shown on HEX5..HEX4)
//   KEY[1]  = Press once to send SW[7:0] over UART TX (debounced)
//   SW[9]   = 0: internal loopback (no wires needed!)
//             1: external UART on ARDUINO_IO[1] (TX) / ARDUINO_IO[0] (RX)
//   KEY[0]  = Reset (active-LOW)
//
// Display:
//   HEX5..HEX4 = Byte to send (SW[7:0])
//   HEX3..HEX2 = Last byte received (through RX + FIFO)
//   HEX1..HEX0 = Total valid bytes received (00..FF)
//   LEDR[9]    = 1 Hz heartbeat
//   LEDR[3]    = FIFO full
//   LEDR[2]    = TX busy
//   LEDR[1]    = Framing error (sticky until reset)
//   LEDR[0]    = Match PASS (last received byte == SW[7:0])
module uart_top (
    input  wire       MAX10_CLK1_50,
    input  wire [1:0] KEY,
    input  wire [9:0] SW,
    output wire [9:0] LEDR,
    output wire [7:0] HEX0,
    output wire [7:0] HEX1,
    output wire [7:0] HEX2,
    output wire [7:0] HEX3,
    output wire [7:0] HEX4,
    output wire [7:0] HEX5,
    inout  wire [1:0] ARDUINO_IO   // [1] = TX out, [0] = RX in
);

    wire clk = MAX10_CLK1_50;

    // 2-FF reset synchronizer
    wire raw_rst = ~KEY[0];
    reg [1:0] rst_pipe = 2'b11;
    always @(posedge clk or posedge raw_rst) begin
        if (raw_rst) rst_pipe <= 2'b11;
        else         rst_pipe <= {rst_pipe[0], 1'b0};
    end
    wire reset = rst_pipe[1];

    // Debounce KEY[1] (~10 ms) and create a 1-clock send pulse
    reg [1:0]  btn_sync;
    reg [18:0] deb_cnt;
    reg        btn_clean, btn_prev;
    wire       send_pulse = btn_clean && !btn_prev;

    always @(posedge clk) begin
        if (reset) begin
            btn_sync  <= 2'b00;
            deb_cnt   <= 0;
            btn_clean <= 0;
            btn_prev  <= 0;
        end else begin
            btn_sync <= {btn_sync[0], ~KEY[1]};
            btn_prev <= btn_clean;
            if (btn_sync[1] == btn_clean) begin
                deb_cnt <= 0;
            end else if (deb_cnt == 19'd499_999) begin
                btn_clean <= btn_sync[1];
                deb_cnt   <= 0;
            end else begin
                deb_cnt <= deb_cnt + 19'd1;
            end
        end
    end

    // Sync SW[9] (loopback vs external mode)
    reg [1:0] ext_mode_sync;
    always @(posedge clk) begin
        if (reset) ext_mode_sync <= 2'b00;
        else       ext_mode_sync <= {ext_mode_sync[0], SW[9]};
    end
    wire ext_mode = ext_mode_sync[1];

    // Heartbeat LED (1 Hz)
    reg [24:0] hb_cnt = 0;
    reg        hb_led = 0;
    always @(posedge clk) begin
        if (hb_cnt == 25'd24_999_999) begin
            hb_cnt <= 0;
            hb_led <= ~hb_led;
        end else begin
            hb_cnt <= hb_cnt + 25'd1;
        end
    end

    // UART TX
    wire tx_line, tx_busy, tx_done;
    uart_tx #(
        .CLKS_PER_BIT(434)
    ) u_tx (
        .clk     (clk),
        .reset   (reset),
        .start   (send_pulse && !tx_busy),
        .data_in (SW[7:0]),
        .tx      (tx_line),
        .busy    (tx_busy),
        .done    (tx_done)
    );

    // Arduino header pin routing
    assign ARDUINO_IO[1] = tx_line;
    assign ARDUINO_IO[0] = 1'bz; // input

    // Internal loopback when SW[9]=0, external pin when SW[9]=1
    wire rx_line = ext_mode ? ARDUINO_IO[0] : tx_line;

    // UART RX
    wire [7:0] rx_byte;
    wire       rx_valid;
    wire       rx_err;

    uart_rx #(
        .CLKS_PER_BIT(434)
    ) u_rx (
        .clk       (clk),
        .reset     (reset),
        .rx_in     (rx_line),
        .data_out  (rx_byte),
        .valid     (rx_valid),
        .frame_err (rx_err)
    );

    // RX FIFO (buffers received bytes)
    wire [7:0] fifo_out;
    wire       fifo_full, fifo_empty;
    wire [4:0] fifo_count;

    sync_fifo #(
        .WIDTH(8),
        .DEPTH(16)
    ) u_rx_fifo (
        .clk     (clk),
        .reset   (reset),
        .wr_en   (rx_valid),
        .wr_data (rx_byte),
        .rd_en   (!fifo_empty),
        .rd_data (fifo_out),
        .full    (fifo_full),
        .empty   (fifo_empty),
        .count   (fifo_count)
    );

    // Latch last received byte, counter, and sticky framing error
    reg [7:0] last_rx;
    reg [7:0] rx_count;
    reg       err_sticky;
    reg       got_any;

    always @(posedge clk) begin
        if (reset) begin
            last_rx    <= 8'h00;
            rx_count   <= 8'h00;
            err_sticky <= 1'b0;
            got_any    <= 1'b0;
        end else begin
            if (!fifo_empty) begin
                last_rx  <= fifo_out;
                rx_count <= rx_count + 8'd1;
                got_any  <= 1'b1;
            end
            if (rx_err)
                err_sticky <= 1'b1;
        end
    end

    wire match_ok = got_any && (last_rx == SW[7:0]);

    assign LEDR = {hb_led, 5'd0, fifo_full, tx_busy, err_sticky, match_ok};

    function [7:0] hex_to_seg;
        input [3:0] n;
        begin
            case (n)
                4'h0: hex_to_seg = 8'b1100_0000;
                4'h1: hex_to_seg = 8'b1111_1001;
                4'h2: hex_to_seg = 8'b1010_0100;
                4'h3: hex_to_seg = 8'b1011_0000;
                4'h4: hex_to_seg = 8'b1001_1001;
                4'h5: hex_to_seg = 8'b1001_0010;
                4'h6: hex_to_seg = 8'b1000_0010;
                4'h7: hex_to_seg = 8'b1111_1000;
                4'h8: hex_to_seg = 8'b1000_0000;
                4'h9: hex_to_seg = 8'b1001_0000;
                4'hA: hex_to_seg = 8'b1000_1000;
                4'hB: hex_to_seg = 8'b1000_0011;
                4'hC: hex_to_seg = 8'b1100_0110;
                4'hD: hex_to_seg = 8'b1010_0001;
                4'hE: hex_to_seg = 8'b1000_0110;
                4'hF: hex_to_seg = 8'b1000_1110;
                default: hex_to_seg = 8'b1111_1111;
            endcase
        end
    endfunction

    assign HEX5 = hex_to_seg(SW[7:4]);
    assign HEX4 = hex_to_seg(SW[3:0]);
    assign HEX3 = hex_to_seg(last_rx[7:4]);
    assign HEX2 = hex_to_seg(last_rx[3:0]);
    assign HEX1 = hex_to_seg(rx_count[7:4]);
    assign HEX0 = hex_to_seg(rx_count[3:0]);

endmodule
