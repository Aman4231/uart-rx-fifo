# UART transceiver with receive FIFO

An 8N1 UART at 115200 baud with a 16-byte receive FIFO, internal loopback and external GPIO mode on DE10-Lite.

[Board guide (PDF)](docs/uart_fifo_guide.pdf) | [RTL](rtl/) | [Testbench](tb/uart_tb.sv) | [DE10-Lite portfolio](https://github.com/Aman4231/DE10_Lite_Portfolio)

## Verification

The testbench sends five loopback patterns and an eight-byte burst. It checks the receive order, injects a short start-bit glitch and verifies that a bad stop bit raises a framing error without pushing the byte into the FIFO.

**ModelSim result** · 18 checks passed, 0 failed. The check count describes one simulation run.

From the project directory, run these commands with ModelSim on your path.

```sh
vlib work
vlog rtl/*.v tb/*.sv
vsim -c work.uart_tb -do "run -all; quit -f"
```

## Build for the board

Open [the Quartus project](fpga/uart_fifo.qpf) in Quartus Prime Lite with MAX 10 support installed. Select **Processing > Start Compilation**, then use **Tools > Programmer** to load the generated SOF onto the DE10-Lite.

## Files

```text
uart-rx-fifo/
├── rtl/
│   ├── uart_tx.v       # 8N1 UART transmitter (115200 baud @ 50 MHz)
│   ├── uart_rx.v       # 8N1 UART receiver (2-FF sync, mid-bit sample, glitch & framing error check)
│   ├── sync_fifo.v     # Parameterized synchronous FIFO (16 x 8-bit)
│   └── uart_top.v      # DE10-Lite demo (debounced KEY[1] send, loopback/external mux)
├── tb/
│   └── uart_tb.sv      # Self-checking testbench (loopback, 8B burst, glitch, framing error)
├── fpga/
│   ├── uart_fifo.qpf
│   ├── uart_fifo.qsf
│   └── uart_fifo.sdc
├── docs/
│   └── uart_fifo_guide.pdf   # Architecture diagram + operation + problems & interview Q&A
└── README.md
```

## DE10-Lite Controls

| Control / Display | Function |
| :--- | :--- |
| **`SW[7:0]`** | 8-bit byte to transmit (shown on `HEX5–HEX4`) |
| **`KEY[1]`** | Press once to send `SW[7:0]` (debounced single-shot) |
| **`SW[9] = 0`** | Internal loopback (`tx_line → rx_line`, no wires needed!) |
| **`SW[9] = 1`** | External UART (`ARDUINO_IO[1]` = TX, `ARDUINO_IO[0]` = RX) |
| **`KEY[0]`** | Reset (active-LOW, 2-FF synchronized) |
| **`HEX5–HEX4`** | Byte to send (`SW[7:0]`) |
| **`HEX3–HEX2`** | Last byte received (through RX + FIFO) |
| **`HEX1–HEX0`** | Total valid bytes received (`00`–`FF`) |
| **`LEDR[0]`** | **MATCH PASS** (last received byte == `SW[7:0]`) |
| **`LEDR[1]`** | Sticky framing error flag |
| **`LEDR[2]`** / **`LEDR[3]`** | TX Busy / RX FIFO Full |
| **`LEDR[9]`** | `1 Hz` heartbeat |

## Implementation snapshot

Quartus Prime Lite 24.1std reported **484 logic elements** and **288 registers**. Slow 85 C setup slack was **14.084 ns**. See the [build comparison](https://github.com/Aman4231/DE10_Lite_Portfolio#quartus-implementation) for clock order and device details.

The PDF and HTML guides record earlier bring-up experiments. The figures above come from the saved Quartus implementation reports.
