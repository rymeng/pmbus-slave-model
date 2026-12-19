# @file    timing.xdc
# @author  Rainer Yutai Meng
# @license GPL-3.0-or-later

create_clock -period 20.000 -name clk_i [get_ports {clk_i}]

set_property ASYNC_REG TRUE [get_cells -hier -regexp {
    {.*pec_en(_meta)?_reg(\[[0-9]\])?}
    {.*extcmd_en(_meta)?_reg(\[[0-9]\])?}
    {.*addr_mask(_meta)?_reg(\[[0-9]\])?}
    {.*button_sync[12]_reg(\[[0-9]\])?}
    {.*uart_rx_sync[12]_reg(\[[0-9]\])?}
    {.*scl_sync[12]_reg(\[[0-9]\])?}
    {.*sda_sync[12]_reg(\[[0-9]\])?}
}]

set_false_path \
    -from [get_ports {
        pec_en_i
        extcmd_en_i
        addr_mask_i[*]
        alert_button_i
        uart_rx_i
        scl_io
        sda_io
    }] \
    -to   [get_cells -hier -regexp {
        {.*pec_en_meta_reg(\[[0-9]\])?}
        {.*extcmd_en_meta_reg(\[[0-9]\])?}
        {.*addr_mask_meta_reg(\[[0-9]\])?}
        {.*button_sync1_reg(\[[0-9]\])?}
        {.*uart_rx_sync1_reg(\[[0-9]\])?}
        {.*scl_sync1_reg(\[[0-9]\])?}
        {.*sda_sync1_reg(\[[0-9]\])?}
    }]

set_false_path -to [get_ports {pec_err_n_o}]
set_false_path -to [get_ports {data_cnt_err_n_o}]
set_false_path -to [get_ports {heartbeat_o}]

set_max_delay 20.000 -datapath_only \
    -from [get_clocks -of_objects [get_pins clock_buffer_instance/O]] \
    -to   [get_ports {
        scl_io
        sda_io
        alert_io
    }]
