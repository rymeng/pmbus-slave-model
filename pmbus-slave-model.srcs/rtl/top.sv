/**
 * @file    top.sv
 * @author  Rainer Yutai Meng
 * @license GPL-3.0-or-later
 */

`timescale 1ns / 1ps

module top #(
    parameter int unsigned CLOCK_FREQUENCY_HZ = 50_000_000
) (
    input  logic       clk_i,
    input  logic       rst_n_i,
    /* Jumper configuration signals */
    input  logic       pec_en_i,
    input  logic [6:0] addr_mask_i,
    input  logic       extcmd_en_i,
    /* Alert evnet signal */
    input  logic       alert_button_i,
    /* Error report signals */
    output logic       pec_err_n_o,
    output logic       data_cnt_err_n_o,
    /* Fault injection signal */
    input  logic       uart_rx_i,
    /* Bitstream heart-beat signal */
    output logic       heartbeat_o,
    /* PMBus IO signals */
    inout  wire        scl_io,
    inout  wire        sda_io,
    output wire        alert_io
);

    /* Import package */
    import pmbus_pkg::*;

    /* Define heartbeat timing */
    localparam int unsigned HEARTBEAT_HALF_PERIOD = CLOCK_FREQUENCY_HZ / 2;
    localparam int unsigned HEARTBEAT_CNT_WIDTH = (HEARTBEAT_HALF_PERIOD > 1) ? $clog2(HEARTBEAT_HALF_PERIOD) : 1;

    /* Define clock signals */
    logic clk;
`ifdef SYNTHESIS
    logic clk_mmcm;
    logic clk_feedback;
    logic clk_feedback_buffered;
    logic mmcm_locked;
`endif

    /* Define reset signals */
    wire rst_n_async;
    (* ASYNC_REG = "TRUE" *) logic rst_n_sync1;
    (* ASYNC_REG = "TRUE" *) logic rst_n_sync2;
    logic rst_n;

    /* Define PMBus IO signals */
    logic        scl_sample;
    logic        sda_sample;
    logic        scl_drv_low;
    logic        sda_drv_low;
    logic        alert_drv_low;

    /* Define configuration jumper signals */
    logic       pec_en_raw;
    logic       pec_en;
    logic       extcmd_en_raw;
    logic       extcmd_en;
    logic [6:0] addr_mask_raw;
    logic [6:0] addr_mask;

    /* Define read signals from core to the executing model */
    logic        exec_read_en;
    mem_type_t   exec_read_mem_type;
    logic [7:0]  exec_read_cmd;
    logic [15:0] exec_read_extcmd;
    logic        exec_read_data_consumed_pulse;
    logic        exec_read_done_pulse;

    /* Define read signals from the executing model to core */
    logic        exec_read_data_valid;
    logic [7:0]  exec_read_data_byte;
    logic [7:0]  exec_read_data_length;
    logic        exec_read_data_overflow;

    /* Define write signals from core to the executing model */
    logic        exec_write_pulse;
    mem_type_t   exec_write_mem_type;
    logic [7:0]  exec_write_cmd;
    logic [15:0] exec_write_extcmd;
    logic [7:0]  exec_write_data_length;
    logic [7:0]  exec_write_data_bytes [0:254];

    /* Define write signals from the executing model to core */
    logic        exec_write_busy;

    /* Define error reporting signals */
    logic pec_err_n;
    logic data_cnt_err_n;

    /* Define fault injection signals */
    logic        fault_inject_nack_req;
    logic [15:0] fault_inject_nack_byte_idx;
    logic        fault_inject_pec_err_req;
    logic        fault_inject_clock_stretch_timeout_req;
    logic [15:0] fault_inject_clock_stretch_timeout_byte_idx;
    logic [3:0]  fault_inject_clock_stretch_timeout_bit_idx;

    /* Define heartbeat signals */
    logic heartbeat;
    logic [HEARTBEAT_CNT_WIDTH-1:0] heartbeat_cnt;

    /* Synchronize reset release */
    always_ff @(posedge clk or negedge rst_n_async) begin
        if (!rst_n_async) begin
            rst_n_sync1 <= 1'b0;
            rst_n_sync2 <= 1'b0;
        end else begin
            rst_n_sync1 <= 1'b1;
            rst_n_sync2 <= rst_n_sync1;
        end
    end

    /* Register the internal reset */
    always_ff @(posedge clk) begin
        rst_n <= rst_n_sync2;
    end

    /* Read SCL and SDA */
    assign scl_sample = scl_io;
    assign sda_sample = sda_io;

    /* Synchronize configuration jumpers to the internal clock */
    always_ff @(posedge clk) begin
        if (!rst_n) begin
            pec_en_raw <= 1'b0;
            pec_en <= 1'b0;
            extcmd_en_raw <= 1'b0;
            extcmd_en <= 1'b0;
            addr_mask_raw <= 7'd0;
            addr_mask <= 7'd0;
        end else begin
            pec_en_raw <= pec_en_i;
            pec_en <= pec_en_raw;
            extcmd_en_raw <= extcmd_en_i;
            extcmd_en <= extcmd_en_raw;
            addr_mask_raw <= addr_mask_i;
            addr_mask <= addr_mask_raw;
        end
    end

    /* Drive the heartbeat LED */
    always_ff @(posedge clk) begin
        if (!rst_n) begin
            heartbeat <= 1'b1;
            heartbeat_cnt <= '0;
        end else begin
            if (heartbeat_cnt == HEARTBEAT_HALF_PERIOD - 1) begin
                heartbeat_cnt <= '0;
                if (heartbeat) begin
                    heartbeat <= 1'b0;
                end else begin
                    heartbeat <= 1'b1;
                end
            end else begin
                heartbeat_cnt <= heartbeat_cnt + 1'd1;
            end
        end
    end

`ifdef SYNTHESIS
    /* Generate the internal clock */
    MMCME2_BASE #(
        .CLKIN1_PERIOD (20.0),
        .CLKFBOUT_MULT_F (20.0),
        .DIVCLK_DIVIDE (1),
        .CLKOUT0_DIVIDE_F (20.0)
    ) mmcm_instance (
        .CLKFBOUT  (clk_feedback),
        .CLKFBOUTB (),
        .CLKOUT0   (clk_mmcm),
        .CLKOUT0B  (),
        .CLKOUT1   (),
        .CLKOUT1B  (),
        .CLKOUT2   (),
        .CLKOUT2B  (),
        .CLKOUT3   (),
        .CLKOUT3B  (),
        .CLKOUT4   (),
        .CLKOUT5   (),
        .CLKOUT6   (),
        .LOCKED    (mmcm_locked),
        .CLKFBIN (clk_feedback_buffered),
        .CLKIN1 (clk_i),
        .PWRDWN (1'b0),
        .RST (rst_n_i ? 1'b0 : 1'b1)
    );

    BUFG feedback_buffer_instance (.O (clk_feedback_buffered), .I (clk_feedback));
    BUFG clock_buffer_instance (.O (clk), .I (clk_mmcm));

    assign rst_n_async = mmcm_locked;
`else
    assign clk = clk_i;
    assign rst_n_async = rst_n_i;
`endif

    /* Handle PMBus transfers */
    pmbus_core #(
        .CLOCK_FREQUENCY_HZ (CLOCK_FREQUENCY_HZ)
    ) pmbus_core_instance (
        .clk_i                                         (clk),
        .rst_n_i                                       (rst_n),
        .scl_i                                         (scl_sample),
        .sda_i                                         (sda_sample),
        .pec_en_i                                      (pec_en),
        .extcmd_en_i                                   (extcmd_en),
        .addr_mask_i                                   (addr_mask),
        .alert_button_i                                (alert_button_i),
        .fault_inject_nack_pulse_i                     (fault_inject_nack_req),
        .fault_inject_nack_byte_idx_i                  (fault_inject_nack_byte_idx),
        .fault_inject_pec_err_pulse_i                  (fault_inject_pec_err_req),
        .fault_inject_clock_stretch_timeout_pulse_i    (fault_inject_clock_stretch_timeout_req),
        .fault_inject_clock_stretch_timeout_byte_idx_i (fault_inject_clock_stretch_timeout_byte_idx),
        .fault_inject_clock_stretch_timeout_bit_idx_i  (fault_inject_clock_stretch_timeout_bit_idx),
        .scl_drv_low_o                                 (scl_drv_low),
        .sda_drv_low_o                                 (sda_drv_low),
        .alert_drv_low_o                               (alert_drv_low),
        .pec_err_n_o                                   (pec_err_n),
        .data_cnt_err_n_o                              (data_cnt_err_n),
        .exec_read_en_o                                (exec_read_en),
        .exec_read_mem_type_o                          (exec_read_mem_type),
        .exec_read_cmd_o                               (exec_read_cmd),
        .exec_read_extcmd_o                            (exec_read_extcmd),
        .exec_read_data_consumed_pulse_o               (exec_read_data_consumed_pulse),
        .exec_read_done_pulse_o                        (exec_read_done_pulse),
        .exec_read_data_valid_i                        (exec_read_data_valid),
        .exec_read_data_byte_i                         (exec_read_data_byte),
        .exec_read_data_length_i                       (exec_read_data_length),
        .exec_read_data_overflow_i                     (exec_read_data_overflow),
        .exec_write_pulse_o                            (exec_write_pulse),
        .exec_write_busy_i                             (exec_write_busy),
        .exec_write_mem_type_o                         (exec_write_mem_type),
        .exec_write_cmd_o                              (exec_write_cmd),
        .exec_write_extcmd_o                           (exec_write_extcmd),
        .exec_write_data_length_o                      (exec_write_data_length),
        .exec_write_data_bytes_o                       (exec_write_data_bytes)
    );

    /* Execute read and write requests */
    pmbus_exec pmbus_exec_instance (
        .clk_i                           (clk),
        .rst_n_i                         (rst_n),
        .exec_write_pulse_i              (exec_write_pulse),
        .exec_write_mem_type_i           (exec_write_mem_type),
        .exec_write_cmd_i                (exec_write_cmd),
        .exec_write_extcmd_i             (exec_write_extcmd),
        .exec_write_data_length_i        (exec_write_data_length),
        .exec_write_data_bytes_i         (exec_write_data_bytes),
        .exec_write_busy_o               (exec_write_busy),
        .exec_read_en_i                  (exec_read_en),
        .exec_read_mem_type_i            (exec_read_mem_type),
        .exec_read_cmd_i                 (exec_read_cmd),
        .exec_read_extcmd_i              (exec_read_extcmd),
        .exec_read_data_consumed_pulse_i (exec_read_data_consumed_pulse),
        .exec_read_done_pulse_i          (exec_read_done_pulse),
        .exec_read_data_valid_o          (exec_read_data_valid),
        .exec_read_data_length_o         (exec_read_data_length),
        .exec_read_data_byte_o           (exec_read_data_byte),
        .exec_read_data_overflow_o       (exec_read_data_overflow)
    );

    /* Decode UART fault injection commands */
    uart_fault_injector #(
        .CLOCK_FREQUENCY_HZ (CLOCK_FREQUENCY_HZ)
    ) uart_fault_injector_instance (
        .clk_i                                         (clk),
        .rst_n_i                                       (rst_n),
        .uart_rx_i                                     (uart_rx_i),
        .fault_inject_nack_req_o                       (fault_inject_nack_req),
        .fault_inject_nack_byte_idx_o                  (fault_inject_nack_byte_idx),
        .fault_inject_pec_err_req_o                    (fault_inject_pec_err_req),
        .fault_inject_clock_stretch_timeout_req_o      (fault_inject_clock_stretch_timeout_req),
        .fault_inject_clock_stretch_timeout_byte_idx_o (fault_inject_clock_stretch_timeout_byte_idx),
        .fault_inject_clock_stretch_timeout_bit_idx_o  (fault_inject_clock_stretch_timeout_bit_idx)
    );

    /* Connect output ports */
    assign pec_err_n_o = pec_err_n;
    assign data_cnt_err_n_o = data_cnt_err_n;
    assign heartbeat_o = heartbeat;
    assign scl_io = scl_drv_low ? 1'b0 : 1'bz;
    assign sda_io = sda_drv_low ? 1'b0 : 1'bz;
    assign alert_io = alert_drv_low ? 1'b0 : 1'bz;

endmodule
