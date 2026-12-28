# 50 MHz board clock
create_clock -name MAX10_CLK1_50 -period 20.000 [get_ports {MAX10_CLK1_50}]

derive_clock_uncertainty

# Async board & UART pins (115200 baud)
set_false_path -from [get_ports {KEY[*] SW[*] ARDUINO_IO[*]}]
set_false_path -to   [get_ports {LEDR[*] HEX0[*] HEX1[*] HEX2[*] HEX3[*] HEX4[*] HEX5[*] ARDUINO_IO[*]}]
