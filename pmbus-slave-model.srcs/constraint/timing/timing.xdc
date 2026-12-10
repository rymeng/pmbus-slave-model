# @file    timing.xdc
# @author  Rainer Yutai Meng
# @license GPL-3.0-or-later

create_clock -period 20.000 -name clk_i [get_ports {clk_i}]
