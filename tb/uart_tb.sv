`timescale 1ns/1ps

// Self-checking testbench for UART TX + RX + Sync FIFO.
// Covers:
//   1. Loopback of edge bytes (0x00, 0xFF, 0x55, 0xAA, 0x41 'A')
//   2. Back-to-back burst of 8 bytes buffered in RX FIFO
//   3. Glitch rejection on start bit (short LOW spike ignored)
//   4. Framing error injection (LOW stop bit flagged)
module uart_tb;
    localparam CPB = 64; // faster simulation clock divider

    logic       clk = 0;
    logic       reset = 1;
    logic       tx_start = 0;
    logic [7:0] tx_data = 0;
    logic       tx_line, tx_busy, tx_done;

    logic       inject_rx = 0;
    logic       ext_rx = 1;
    wire        rx_line = inject_rx ? ext_rx : tx_line;

    logic [7:0] rx_data;
    logic       rx_valid, rx_err;

    logic       fifo_rd = 0;
    logic [7:0] fifo_out;
    logic       fifo_full, fifo_empty;
    logic [4:0] fifo_count;

    always #10 clk = ~clk;

    uart_tx #(.CLKS_PER_BIT(CPB)) u_tx (
        .clk(clk), .reset(reset), .start(tx_start), .data_in(tx_data),
        .tx(tx_line), .busy(tx_busy), .done(tx_done)
    );

    uart_rx #(.CLKS_PER_BIT(CPB)) u_rx (
        .clk(clk), .reset(reset), .rx_in(rx_line),
        .data_out(rx_data), .valid(rx_valid), .frame_err(rx_err)
    );

    sync_fifo #(.WIDTH(8), .DEPTH(16)) u_fifo (
        .clk(clk), .reset(reset),
        .wr_en(rx_valid), .wr_data(rx_data),
        .rd_en(fifo_rd),  .rd_data(fifo_out),
        .full(fifo_full), .empty(fifo_empty), .count(fifo_count)
    );

    int passed = 0, failed = 0;

    task automatic check(input string msg, input logic cond);
        if (cond) begin $display("[PASS] %s", msg); passed++; end
        else      begin $display("[FAIL] %s (t=%0t)", msg, $time); failed++; end
    endtask

    task automatic send_byte(input logic [7:0] b);
        @(posedge clk);
        tx_data  = b;
        tx_start = 1;
        @(posedge clk);
        tx_start = 0;
        @(posedge tx_done);
        repeat (4) @(posedge clk);
    endtask

    task automatic drive_raw_frame(input logic [7:0] b, input logic stop_bit, input int cycles=CPB);
        @(negedge clk);
        inject_rx = 1;
        ext_rx    = 0; // start bit
        repeat (cycles) @(negedge clk);
        for (int i = 0; i < 8; i++) begin
            ext_rx = b[i];
            repeat (cycles) @(negedge clk);
        end
        ext_rx = stop_bit; // 1 = good, 0 = framing error!
        repeat (cycles) @(negedge clk);
        ext_rx    = 1;
        inject_rx = 0;
    endtask

    initial begin
        $display("=== UART + FIFO Testbench Started ===");
        repeat (5) @(posedge clk);
        reset = 0;

        // 1. Edge bytes + ASCII
        begin
            static logic [7:0] vecs[5] = '{8'h00, 8'hFF, 8'h55, 8'hAA, 8'h41};
            foreach (vecs[i]) begin
                send_byte(vecs[i]);
                repeat (6) @(posedge clk);
                check($sformatf("Loopback 0x%02h", vecs[i]), !fifo_empty && fifo_out === vecs[i]);
                @(negedge clk); fifo_rd = 1;
                @(posedge clk);
                @(negedge clk); fifo_rd = 0;
            end
        end

        // 2. Back-to-back burst of 8 bytes into RX FIFO
        for (int i = 0; i < 8; i++)
            send_byte(8'h30 + i);
        repeat (8) @(posedge clk);
        check("RX FIFO holds 8 burst bytes", fifo_count == 8);
        for (int i = 0; i < 8; i++) begin
            #1;
            check($sformatf("FIFO byte %0d = 0x%02h", i, 8'h30 + i), fifo_out === (8'h30 + i));
            @(negedge clk); fifo_rd = 1;
            @(posedge clk);
            @(negedge clk); fifo_rd = 0;
        end
        #1;
        check("RX FIFO empty after drain", fifo_empty == 1'b1);

        // Overflow must preserve the oldest 16 bytes.
        for (int j=0; j<17; j++) send_byte(8'h80+j);
        repeat (8) @(posedge clk);
        check("Full after 17 writes", fifo_full && fifo_count==16);
        for (int j=0; j<16; j++) begin
            check("Overflow preserves order",fifo_out === (8'h80+j));
            @(negedge clk); fifo_rd=1;
            @(negedge clk); fifo_rd=0;
        end
        // External bit period is one clock shorter, then one clock longer.
        for (int offset=-1; offset<=1; offset+=2) begin
            drive_raw_frame(8'h96,1,CPB+offset);
            repeat (2*CPB) @(posedge clk);
            check("Bit-period mismatch",fifo_count==1 && fifo_out===8'h96);
            @(negedge clk); fifo_rd=1;
            @(negedge clk); fifo_rd=0;
        end

        // 3. Start-bit glitch rejection (short LOW pulse)
        inject_rx = 1;
        ext_rx    = 0;
        repeat (3) @(posedge clk);
        ext_rx    = 1;
        repeat (CPB * 2) @(posedge clk);
        inject_rx = 0;
        check("Short glitch ignored (FIFO still empty)", fifo_empty == 1'b1);

        // 4. Framing error injection (stop bit = 0)
        begin
            static bit saw_err = 0;
            fork
                drive_raw_frame(8'hC3, 1'b0);
                begin
                    repeat (CPB * 12) begin
                        @(posedge clk);
                        if (rx_err) saw_err = 1;
                    end
                end
            join
            check("Framing error detected on bad stop bit", saw_err == 1'b1);
            check("Bad frame NOT pushed into FIFO", fifo_empty == 1'b1);
        end

        $display("===================================");
        $display("DONE: %0d PASSED, %0d FAILED", passed, failed);
        $display("===================================");
        if (failed != 0) $fatal(1, "UART testbench failed!");
        $finish;
    end
endmodule
