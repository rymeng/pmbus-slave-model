/**
 * @file    pmbus_core.sv
 * @author  Rainer Yutai Meng
 * @license GPL-3.0-or-later
 */

`timescale 1ns / 1ps

module pmbus_core #(
    parameter int unsigned CLOCK_FREQUENCY_HZ = 50_000_000
) (
    input  logic        clk_i,
    input  logic        rst_n_i,
    /* Sample bus inputs */
    input  logic        scl_i,
    input  logic        sda_i,
    /* Set PEC, extended mode and address mask */
    input  logic        pec_en_i,
    input  logic        extcmd_en_i,
    input  logic [6:0]  addr_mask_i,
    /* Read alert button */
    input  logic        alert_button_i,
    /* Request fault injection */
    input  logic        fault_inject_nack_pulse_i,
    input  logic [15:0] fault_inject_nack_byte_idx_i,
    input  logic        fault_inject_pec_err_pulse_i,
    input  logic        fault_inject_clock_stretch_timeout_pulse_i,
    input  logic [15:0] fault_inject_clock_stretch_timeout_byte_idx_i,
    input  logic [3:0]  fault_inject_clock_stretch_timeout_bit_idx_i,
    /* PMBus IO */
    output logic        scl_drv_low_o,
    output logic        sda_drv_low_o,
    output logic        alert_drv_low_o,
    /* Report errors */
    output logic        pec_err_n_o,
    output logic        data_cnt_err_n_o,
    /* Read from executing model */
    output logic        exec_read_en_o,
    output pmbus_pkg::mem_type_t exec_read_mem_type_o,
    output logic [7:0]  exec_read_cmd_o,
    output logic [15:0] exec_read_extcmd_o,
    output logic        exec_read_data_consumed_pulse_o,
    output logic        exec_read_done_pulse_o,
    input  logic        exec_read_data_valid_i,
    input  logic [7:0]  exec_read_data_byte_i,
    input  logic [7:0]  exec_read_data_length_i,
    input  logic        exec_read_data_overflow_i,
    /* Write to executing model */
    output logic        exec_write_pulse_o,
    input  logic        exec_write_busy_i,
    output pmbus_pkg::mem_type_t exec_write_mem_type_o,
    output logic [7:0]  exec_write_cmd_o,
    output logic [15:0] exec_write_extcmd_o,
    output logic [7:0]  exec_write_data_length_o,
    output logic [7:0]  exec_write_data_bytes_o [0:254]
);
    /* Import package */
    import pmbus_pkg::*;

    /* Convert stretch time to clock cycles */
    localparam int unsigned CLOCK_STRETCH_TIMEOUT_CYCLES = CLOCK_FREQUENCY_HZ / 10;

    /* Define FSM state signals */
    pmbus_slave_state_t state;
    pmbus_slave_state_t state_next;

    /* Define PMBus IO signals */
    logic sda;
    logic scl_rising;
    logic scl_falling;
    logic scl_drv_low;
    logic sda_drv_low;
    logic alert_drv_low;

    /* Define START, repeated START and STOP detection signals */
    logic start_pulse_raw;
    logic stop_pulse_raw;
    logic start_pulse;
    logic repeated_start_pulse;
    logic stop_pulse;

    /* Define RX byte signals */
    logic [7:0] rx_byte_shift;
    logic [2:0] rx_byte_bit_idx;

    /* Define TX byte signals */
    logic [7:0] tx_byte_buffer;
    logic [2:0] tx_byte_bit_idx;

    /* Define ACK signals */
    logic master_ack_bit;
    logic slave_ack_bit;

    /* Define address frame signals */
    logic addr_active;
    logic addr_matched_comb;
    logic addr_accepted_comb;
    logic addr_direction;

    /* Define command and extended command signals */
    logic [7:0]  cmd_byte;
    logic [15:0] extcmd_byte;
    logic        cmd_received;
    logic        extcmd_received;

    /* Define PEC signal */
    logic [7:0] pec_val;

    /* Define RX-message signals */
    logic       rxmsg_active;
    logic [7:0] rxmsg_payload_byte0;
    logic [7:0] rxmsg_payload_bytes [0:255];
    logic [8:0] rxmsg_payload_cnt;
    logic       rxmsg_payload_overflow;
    logic       rxmsg_data_cnt_err_latched;
    logic       rxmsg_data_cnt_err;
    logic       rxmsg_pec_err;

    /* Define TX-message signals */
    logic       txmsg_active;
    logic       txmsg_payload_byte0_loaded;
    logic       txmsg_data_byte_loaded;
    logic [7:0] txmsg_data_length;
    logic [7:0] txmsg_data_cnt;
    logic       txmsg_data_cnt_err_latched;
    logic       txmsg_data_cnt_err;
    logic       txmsg_pec_load_pulse;
    logic       txmsg_pec_loaded;

    /* Define process call TX message signals */
    logic process_call_txmsg_pre_pulse;
    logic block_process_call_txmsg_pre_pulse;

    /* Define alert response signal */
    logic alert_resp_active;

    /* Define extended command write signal */
    logic extcmd_write_active;

    /* Define core-to-subcore group command signals */
    logic groupcmd_waddr_received_pulse;
    logic groupcmd_cmd_received_pulse;
    logic groupcmd_payload_received_pulse;
    logic groupcmd_msg_invalid_pulse;

    /* Define subcore-to-core group command signals */
    logic groupcmd_confirmed;
    logic groupcmd_waddr_invalid_pulse;
    logic groupcmd_data_cnt_err;
    logic groupcmd_pec_err;

    /* Define read signals for the executing model */
    logic        exec_read_en;
    mem_type_t   exec_read_mem_type;
    logic [7:0]  exec_read_cmd;
    logic [15:0] exec_read_extcmd;
    logic        exec_read_data_consumed_pulse;
    logic        exec_read_done_pulse;

    /* Define write signals for the executing model */
    logic        exec_write_pulse;
    mem_type_t   exec_write_mem_type;
    logic [7:0]  exec_write_cmd;
    logic [15:0] exec_write_extcmd;
    logic [7:0]  exec_write_data_length;
    logic [7:0]  exec_write_data_bytes [0:254];

    /* Define group command write signals for the executing model */
    logic       groupcmd_exec_write_pulse;
    mem_type_t  groupcmd_exec_write_mem_type;
    logic [7:0] groupcmd_exec_write_cmd;
    logic [7:0] groupcmd_exec_write_data_length;
    logic [7:0] groupcmd_exec_write_data_bytes [0:254];

    /* Define PEC error reporting signals */
    logic pec_err_comb;
    logic pec_err;
    logic pec_err_n;

    /* Define byte count error reporting signals */
    logic data_cnt_err_comb;
    logic data_cnt_err;
    logic data_cnt_err_n;

    /* Define alert event signals */
    logic alert_event_pending;
    logic alert_event_clear_pulse;

    /* Define FI-byte signals */
    logic        fibyte_valid;
    logic [16:0] fibyte_idx;

    /* Define pending fault injection signals */
    logic [1:0]  pending_fault_inject_type;
    logic [15:0] pending_fault_inject_byte_idx;
    logic [3:0]  pending_fault_inject_bit_idx;

    /* Define active fault injection signals */
    logic [1:0]  active_fault_inject_type;
    logic [15:0] active_fault_inject_byte_idx;
    logic [3:0]  active_fault_inject_bit_idx;

    /* Define fault injection trigger and status signals */
    logic        xfer_nack_trigger_pulse;
    logic        xfer_nack_injected;
    logic        xfer_pec_err_trigger_pulse;
    logic        xfer_clock_stretch_timeout_trigger_pulse;
    logic [31:0] xfer_clock_stretch_timeout_cnt;

    /* Check block length */
    function automatic logic check_block_xfer_rxmsg_data_cnt(input logic rxmsg_has_pec);
        if (rxmsg_payload_overflow) begin
            return 1'b0;
        end else if (rxmsg_payload_byte0 < 8'd3) begin
            return 1'b0;
        end else begin
            if (rxmsg_has_pec) begin
                if ({1'b0, rxmsg_payload_byte0} == rxmsg_payload_cnt - 9'd2) begin
                    return 1'b1;
                end else begin
                    return 1'b0;
                end
            end else begin
                if ({1'b0, rxmsg_payload_byte0} == rxmsg_payload_cnt - 9'd1) begin
                    return 1'b1;
                end else begin
                    return 1'b0;
                end
            end
        end
    endfunction

    /* Clear message context */
    task automatic clear_msg_ctx();
        sda_drv_low <= 1'b0;
        rx_byte_shift <= 8'h00;
        rx_byte_bit_idx <= 3'd7;
        tx_byte_buffer <= 8'h00;
        tx_byte_bit_idx <= 3'd7;
        master_ack_bit <= NACK;
        slave_ack_bit <= NACK;
        addr_direction <= MASTER_WRITE;
        rxmsg_active <= 1'b0;
        txmsg_active <= 1'b0;
        txmsg_payload_byte0_loaded <= 1'b0;
        txmsg_data_byte_loaded <= 1'b0;
        txmsg_data_length <= 8'd0;
        txmsg_data_cnt <= 8'd0;
        txmsg_pec_loaded <= 1'b0;
        alert_resp_active <= 1'b0;
    endtask

    /* Clear transfer context */
    task automatic clear_xfer_ctx();
        cmd_byte <= 8'h00;
        extcmd_byte <= 16'h0000;
        cmd_received <= 1'b0;
        extcmd_received <= 1'b0;
        pec_val <= 8'h00;
        rxmsg_payload_byte0 <= 8'h00;
        rxmsg_payload_cnt <= 9'd0;
        rxmsg_payload_overflow <= 1'b0;
        rxmsg_data_cnt_err_latched <= 1'b0;
        txmsg_data_cnt_err_latched <= 1'b0;
        extcmd_write_active <= 1'b0;
    endtask

    /* Save RX-message payload */
    task automatic receive_rxmsg_payload_bytes();
        if (rxmsg_payload_cnt == 9'd0) begin
            rxmsg_payload_byte0 <= rx_byte_shift;
        end
        if (rxmsg_payload_cnt < 9'd257) begin
            if (rxmsg_payload_cnt < 9'd256) begin
                rxmsg_payload_bytes[rxmsg_payload_cnt[7:0]] <= rx_byte_shift;
            end
            rxmsg_payload_cnt <= rxmsg_payload_cnt + 9'd1;
        end else begin
            rxmsg_payload_overflow <= 1'b1;
        end
    endtask

    /* Sample SCL and SDA */
    pmbus_sampler pmbus_sampler_instance (
        .clk_i             (clk_i),
        .rst_n_i           (rst_n_i),
        .scl_i             (scl_i),
        .sda_i             (sda_i),
        .scl_sample_o      (),
        .sda_sample_o      (sda),
        .scl_rising_o      (scl_rising),
        .scl_falling_o     (scl_falling),
        .start_pulse_raw_o (start_pulse_raw),
        .stop_pulse_raw_o  (stop_pulse_raw)
    );

    /* Detect START, repeated START and STOP condition */
    always_comb begin
        start_pulse = 1'b0;
        repeated_start_pulse = 1'b0;
        stop_pulse = 1'b0;

        if (state == IDLE) begin
            start_pulse = start_pulse_raw;
        end else begin
            repeated_start_pulse = start_pulse_raw;
            stop_pulse = stop_pulse_raw;
        end
    end

    /* Stretch SCL for TX setup, the executing model or fault injection */
    always_comb begin
        scl_drv_low = 1'b0;

        if (state == SLAVE_TX_WAIT) begin
            scl_drv_low = 1'b1;
        end

        if (state == SLAVE_TX_LOAD) begin
            scl_drv_low = 1'b1;
        end

        if (state == SLAVE_TX_MSB_DRV) begin
            scl_drv_low = 1'b1;
        end

        if (exec_write_busy_i) begin
            scl_drv_low = 1'b1;
        end

        if (xfer_clock_stretch_timeout_cnt != 32'd0) begin
            scl_drv_low = 1'b1;
        end
    end

    /* Drive ALERT */
    assign alert_drv_low = alert_event_pending;

    /* Generate address matched or not signal */
    always_comb begin
        addr_matched_comb = 1'b0;

        if (((rx_byte_shift[6:0] ^ DEVICE_ADDR) & ~addr_mask_i) == 7'd0) begin
            addr_matched_comb = 1'b1;
        end
    end

    /* Generate address accepted or not signal */
    always_comb begin
        addr_accepted_comb = 1'b0;

        if ((rx_byte_shift[6:0] == ALERT_RESP_ADDR) && alert_event_pending) begin
            if (sda == MASTER_READ) begin
                addr_accepted_comb = 1'b1;
            end
        end

        if ((rx_byte_shift[6:0] != ALERT_RESP_ADDR) && addr_matched_comb) begin
            if (sda == MASTER_WRITE) begin
                if (!groupcmd_waddr_invalid_pulse) begin
                    addr_accepted_comb = 1'b1;
                end
            end

            if (sda == MASTER_READ) begin
                if (extcmd_en_i) begin
                    if (rxmsg_payload_cnt == 9'd0) begin
                        addr_accepted_comb = 1'b1;
                    end
                end else begin
                    if (rxmsg_payload_cnt == 9'd0) begin
                        addr_accepted_comb = 1'b1;
                    end

                    if (rxmsg_payload_cnt == 9'd2) begin
                        addr_accepted_comb = 1'b1;
                    end

                    if (rxmsg_payload_cnt >= 9'd3) begin
                        if (check_block_xfer_rxmsg_data_cnt(WITHOUT_PEC)) begin
                            addr_accepted_comb = 1'b1;
                        end
                    end
                end
            end
        end
    end

    /* Generate TX-message PEC load pulse */
    always_comb begin
        txmsg_pec_load_pulse = 1'b0;

        if ((state == SLAVE_TX_WAIT)
            && pec_en_i
            && !start_pulse && !repeated_start_pulse && !stop_pulse
            && !alert_resp_active
            && (txmsg_data_length != 8'd0) && (txmsg_data_cnt == txmsg_data_length) && !txmsg_pec_loaded
        ) begin
            txmsg_pec_load_pulse = 1'b1;
        end
    end

    /* Generate [block] process call TX-message prepare pulse */
    always_comb begin
        process_call_txmsg_pre_pulse = 1'b0;
        block_process_call_txmsg_pre_pulse = 1'b0;

        if ((state == SLAVE_ACK_HIGH) && (state_next == SLAVE_TX_WAIT)
            && !extcmd_en_i
            && !alert_resp_active
            && cmd_received
            && !xfer_nack_injected
        ) begin
            if (rxmsg_payload_cnt == 9'd2) begin
                process_call_txmsg_pre_pulse = 1'b1;
            end else if (rxmsg_payload_cnt > 9'd2) begin
                block_process_call_txmsg_pre_pulse = 1'b1;
            end
        end
    end

    /* Generate write-address report pulse for group command sub-core */
    always_comb begin
        groupcmd_waddr_received_pulse = 1'b0;

        if ((state == SLAVE_RX_LOW)
            && !extcmd_en_i
            && !start_pulse && !repeated_start_pulse && !stop_pulse
            && addr_active
            && (rx_byte_shift[6:0] != ALERT_RESP_ADDR) && (rx_byte_bit_idx == 3'd0)
            && scl_rising && (sda == MASTER_WRITE)
        ) begin
            groupcmd_waddr_received_pulse = 1'b1;
        end
    end

    /* Generate bytes received pulse for group command sub-core */
    always_comb begin
        groupcmd_cmd_received_pulse = 1'b0;
        groupcmd_payload_received_pulse = 1'b0;

        if ((state == SLAVE_RX_HIGH) && (state_next == SLAVE_ACK_LOW)
            && !extcmd_en_i
            && !addr_active
        ) begin
            if (!cmd_received) begin
                groupcmd_cmd_received_pulse = 1'b1;
            end else begin
                groupcmd_payload_received_pulse = 1'b1;
            end
        end
    end

    /* Generate message invalid pulse for group command sub-core */
    always_comb begin
        groupcmd_msg_invalid_pulse = 1'b0;

        if ((state == SLAVE_RX_HIGH) && (state_next == SLAVE_ACK_LOW)
            && !extcmd_en_i
            && !addr_active
            && xfer_nack_injected
        ) begin
            groupcmd_msg_invalid_pulse = 1'b1;
        end
    end

    /* Group command sub-core */
    pmbus_groupcmd_subcore pmbus_groupcmd_subcore_instance (
        .clk_i                    (clk_i),
        .rst_n_i                  (rst_n_i),
        .start_pulse_i            (start_pulse),
        .repeated_start_pulse_i   (repeated_start_pulse),
        .stop_pulse_i             (stop_pulse),
        .addr_matched_comb_i      (addr_matched_comb),
        .waddr_received_pulse_i   (groupcmd_waddr_received_pulse),
        .rx_byte_shift_i          (rx_byte_shift),
        .cmd_received_pulse_i     (groupcmd_cmd_received_pulse),
        .payload_received_pulse_i (groupcmd_payload_received_pulse),
        .pec_en_i                 (pec_en_i),
        .pec_val_i                (pec_val),
        .msg_invalid_pulse_i      (groupcmd_msg_invalid_pulse),
        .groupcmd_confirmed_o     (groupcmd_confirmed),
        .waddr_invalid_pulse_o    (groupcmd_waddr_invalid_pulse),
        .pec_err_o                (groupcmd_pec_err),
        .data_cnt_err_o           (groupcmd_data_cnt_err),
        .exec_write_pulse_o       (groupcmd_exec_write_pulse),
        .exec_write_mem_type_o    (groupcmd_exec_write_mem_type),
        .exec_write_cmd_o         (groupcmd_exec_write_cmd),
        .exec_write_data_length_o (groupcmd_exec_write_data_length),
        .exec_write_data_bytes_o  (groupcmd_exec_write_data_bytes)
    );

    /* Generate read signals for executing model */
    always_comb begin
        exec_read_en = 1'b0;

        if (txmsg_active) begin
            exec_read_en = 1'b1;
        end

        if (process_call_txmsg_pre_pulse) begin
            exec_read_en = 1'b1;
        end

        if (block_process_call_txmsg_pre_pulse) begin
            exec_read_en = 1'b1;
        end
    end

    always_comb begin
        exec_read_mem_type = PMBUS_MEM_BYTE;

        if (cmd_received) begin
            if (extcmd_en_i) begin
                exec_read_mem_type = PMBUS_MEM_EXTCMD;
            end else begin
                exec_read_mem_type = PMBUS_MEM_CMD;
            end
        end
    end

    assign exec_read_cmd = cmd_byte;
    assign exec_read_extcmd = extcmd_byte;

    always_comb begin
        exec_read_data_consumed_pulse = 1'b0;

        if ((state == SLAVE_TX_WAIT)
            && !start_pulse && !repeated_start_pulse && !stop_pulse
            && !alert_resp_active
            && !txmsg_pec_load_pulse
            && exec_read_data_valid_i
        ) begin
            if (txmsg_payload_byte0_loaded) begin
                exec_read_data_consumed_pulse = 1'b1;
            end else begin
                if (exec_read_data_length_i < 8'd3) begin
                    exec_read_data_consumed_pulse = 1'b1;
                end
            end
        end
    end

    always_comb begin
        exec_read_done_pulse = 1'b0;

        if (stop_pulse && exec_read_en) begin
            exec_read_done_pulse = 1'b1;
        end
    end

    /* Generate write signals for executing model */
    always_comb begin
        exec_write_pulse = 1'b0;
        exec_write_mem_type = PMBUS_MEM_BYTE;
        exec_write_cmd = cmd_byte;
        exec_write_extcmd = extcmd_byte;
        exec_write_data_length = 8'd0;
        for (int data_idx = 0; data_idx < 255; data_idx = data_idx + 1) begin
            exec_write_data_bytes[data_idx] = 8'h00;
        end

        if (groupcmd_exec_write_pulse) begin
            exec_write_pulse = 1'b1;
            exec_write_mem_type = groupcmd_exec_write_mem_type;
            exec_write_cmd = groupcmd_exec_write_cmd;
            exec_write_data_length = groupcmd_exec_write_data_length;
            for (int data_idx = 0; data_idx < 255; data_idx = data_idx + 1) begin
                exec_write_data_bytes[data_idx] = groupcmd_exec_write_data_bytes[data_idx];
            end
        end

        if (!rxmsg_data_cnt_err) begin
            if (process_call_txmsg_pre_pulse) begin
                exec_write_pulse = 1'b1;
                exec_write_mem_type = PMBUS_MEM_CMD;
                exec_write_data_length = 8'd2;
                for (int data_idx = 0; data_idx < 2; data_idx = data_idx + 1) begin
                    exec_write_data_bytes[data_idx] = rxmsg_payload_bytes[data_idx];
                end
            end

            if (block_process_call_txmsg_pre_pulse) begin
                exec_write_pulse = 1'b1;
                exec_write_mem_type = PMBUS_MEM_CMD;
                exec_write_data_length = rxmsg_payload_bytes[0];
                for (int data_idx = 0; data_idx < 255; data_idx = data_idx + 1) begin
                    exec_write_data_bytes[data_idx] = rxmsg_payload_bytes[data_idx + 1];
                end
            end
        end

        if (stop_pulse
            && !groupcmd_confirmed
            && rxmsg_active
            && cmd_received && (!pec_en_i || (pec_val == 8'h00))
            && !xfer_nack_injected
        ) begin
            if (extcmd_en_i) begin
                if (extcmd_write_active) begin
                    if (rxmsg_payload_cnt == (9'd1 + pec_en_i)) begin
                        exec_write_pulse = 1'b1;
                        exec_write_mem_type = PMBUS_MEM_EXTCMD;
                        exec_write_data_length = 8'd1;
                        for (int data_idx = 0; data_idx < 1; data_idx = data_idx + 1) begin
                            exec_write_data_bytes[data_idx] = rxmsg_payload_bytes[data_idx];
                        end
                    end else if (rxmsg_payload_cnt == (9'd2 + pec_en_i)) begin
                        exec_write_pulse = 1'b1;
                        exec_write_mem_type = PMBUS_MEM_EXTCMD;
                        exec_write_data_length = 8'd2;
                        for (int data_idx = 0; data_idx < 2; data_idx = data_idx + 1) begin
                            exec_write_data_bytes[data_idx] = rxmsg_payload_bytes[data_idx];
                        end
                    end
                end
            end else begin
                if (rxmsg_payload_cnt == (9'd0 + pec_en_i)) begin
                    exec_write_pulse = 1'b1;
                    exec_write_mem_type = PMBUS_MEM_BYTE;
                    exec_write_data_length = 8'd1;
                    for (int data_idx = 0; data_idx < 1; data_idx = data_idx + 1) begin
                        exec_write_data_bytes[data_idx] = cmd_byte;
                    end
                end else if (rxmsg_payload_cnt == (9'd1 + pec_en_i)) begin
                    exec_write_pulse = 1'b1;
                    exec_write_mem_type = PMBUS_MEM_CMD;
                    exec_write_data_length = 8'd1;
                    for (int data_idx = 0; data_idx < 1; data_idx = data_idx + 1) begin
                        exec_write_data_bytes[data_idx] = rxmsg_payload_bytes[data_idx];
                    end
                end else if (rxmsg_payload_cnt == (9'd2 + pec_en_i)) begin
                    exec_write_pulse = 1'b1;
                    exec_write_mem_type = PMBUS_MEM_CMD;
                    exec_write_data_length = 8'd2;
                    for (int data_idx = 0; data_idx < 2; data_idx = data_idx + 1) begin
                        exec_write_data_bytes[data_idx] = rxmsg_payload_bytes[data_idx];
                    end
                end else if (check_block_xfer_rxmsg_data_cnt(pec_en_i)) begin
                    exec_write_pulse = 1'b1;
                    exec_write_mem_type = PMBUS_MEM_CMD;
                    exec_write_data_length = rxmsg_payload_bytes[0];
                    for (int data_idx = 0; data_idx < 255; data_idx = data_idx + 1) begin
                        exec_write_data_bytes[data_idx] = rxmsg_payload_bytes[data_idx + 1];
                    end
                end
            end
        end
    end

    /* Check PEC error */
    always_comb begin
        rxmsg_pec_err = 1'b0;

        if (pec_en_i
            && stop_pulse
            && !groupcmd_confirmed
            && rxmsg_active
            && cmd_received && (pec_val != 8'h00)
            && !xfer_nack_injected
        ) begin
            rxmsg_pec_err = 1'b1;
        end
    end

    always_comb begin
        pec_err_comb = 1'b0;

        if (rxmsg_pec_err) begin
            pec_err_comb = 1'b1;
        end

        if (groupcmd_pec_err) begin
            pec_err_comb = 1'b1;
        end
    end

    always_ff @(posedge clk_i) begin
        if (!rst_n_i) begin
            pec_err <= 1'b0;
        end else begin
            if (stop_pulse && pec_err_comb) begin
                pec_err <= 1'b1;
            end
        end
    end

    assign pec_err_n = ~pec_err;

    /* Check data count error */
    always_comb begin
        rxmsg_data_cnt_err = rxmsg_data_cnt_err_latched;

        if (stop_pulse
            && !groupcmd_confirmed
            && rxmsg_active
            && cmd_received
            && !xfer_nack_injected
        ) begin
            if (extcmd_en_i) begin
                if (extcmd_write_active) begin
                    if (rxmsg_payload_cnt < (9'd1 + pec_en_i)) begin
                        rxmsg_data_cnt_err = 1'b1;
                    end

                    if (rxmsg_payload_cnt > (9'd2 + pec_en_i)) begin
                        rxmsg_data_cnt_err = 1'b1;
                    end
                end
            end else begin
                if ((rxmsg_payload_cnt > (9'd2 + pec_en_i)) && !check_block_xfer_rxmsg_data_cnt(pec_en_i)) begin
                    rxmsg_data_cnt_err = 1'b1;
                end
            end
        end
    end

    always_comb begin
        txmsg_data_cnt_err = txmsg_data_cnt_err_latched;

        if (stop_pulse && txmsg_active) begin
            if (!txmsg_payload_byte0_loaded) begin
                txmsg_data_cnt_err = 1'b1;
            end

            if (txmsg_data_cnt < txmsg_data_length) begin
                txmsg_data_cnt_err = 1'b1;
            end
        end
    end

    always_comb begin
        data_cnt_err_comb = 1'b0;

        if (rxmsg_data_cnt_err) begin
            data_cnt_err_comb = 1'b1;
        end

        if (txmsg_data_cnt_err) begin
            data_cnt_err_comb = 1'b1;
        end

        if (groupcmd_data_cnt_err) begin
            data_cnt_err_comb = 1'b1;
        end
    end

    always_ff @(posedge clk_i) begin
        if (!rst_n_i) begin
            data_cnt_err <= 1'b0;
        end else begin
            if (stop_pulse && data_cnt_err_comb) begin
                data_cnt_err <= 1'b1;
            end
        end
    end

    assign data_cnt_err_n = ~data_cnt_err;

    /* Generate alert event clear pulse for alert sub-core */
    always_comb begin
        alert_event_clear_pulse = 1'b0;

        if ((state == MASTER_ACK_LOW)
            && !start_pulse && !repeated_start_pulse && !stop_pulse
            && alert_resp_active
            && scl_rising
        ) begin
            alert_event_clear_pulse = 1'b1;
        end
    end

    /* Alert sub-core */
    pmbus_alert_subcore #(
        .CLOCK_FREQUENCY_HZ (CLOCK_FREQUENCY_HZ)
    ) pmbus_alert_subcore_instance (
        .clk_i                     (clk_i),
        .rst_n_i                   (rst_n_i),
        .alert_button_i            (alert_button_i),
        .alert_event_clear_pulse_i (alert_event_clear_pulse),
        .alert_event_pending_o     (alert_event_pending)
    );

    /* Generate FI-byte valid flag signal */
    always_comb begin
        fibyte_valid = 1'b0;

        if (!alert_resp_active && !addr_active) begin
            fibyte_valid = 1'b1;
        end
    end

    /* Load pending fault injection event information signals */
    always_ff @(posedge clk_i) begin
        if (!rst_n_i) begin
            pending_fault_inject_type <= FAULT_INJECT_NONE;
            pending_fault_inject_byte_idx <= 16'd0;
            pending_fault_inject_bit_idx <= 4'd0;
        end else begin
            if (start_pulse) begin
                pending_fault_inject_type <= FAULT_INJECT_NONE;
            end else if (fault_inject_nack_pulse_i) begin
                pending_fault_inject_type <= FAULT_INJECT_NACK;
                pending_fault_inject_byte_idx <= fault_inject_nack_byte_idx_i;
            end else if (fault_inject_pec_err_pulse_i) begin
                pending_fault_inject_type <= FAULT_INJECT_PEC_ERR;
            end else if (fault_inject_clock_stretch_timeout_pulse_i) begin
                pending_fault_inject_type <= FAULT_INJECT_CLOCK_STRETCH_TIMEOUT;
                pending_fault_inject_byte_idx <= fault_inject_clock_stretch_timeout_byte_idx_i;
                pending_fault_inject_bit_idx <= fault_inject_clock_stretch_timeout_bit_idx_i;
            end
        end
    end

    /* Generate NACK trigger pulse */
    always_comb begin
        xfer_nack_trigger_pulse = 1'b0;

        if ((state == SLAVE_RX_LOW) && (state_next == SLAVE_RX_HIGH)
            && (rx_byte_bit_idx == 3'd0)
            && fibyte_valid && (fibyte_idx == active_fault_inject_byte_idx)
            && (active_fault_inject_type == FAULT_INJECT_NACK)
        ) begin
            xfer_nack_trigger_pulse = 1'b1;
        end
    end

    /* Generate PEC error trigger pulse */
    always_comb begin
        xfer_pec_err_trigger_pulse = 1'b0;

        if (txmsg_pec_load_pulse
            && (active_fault_inject_type == FAULT_INJECT_PEC_ERR)
        ) begin
            xfer_pec_err_trigger_pulse = 1'b1;
        end
    end

    /* Generate clock stretch timeout trigger pulse */
    always_comb begin
        xfer_clock_stretch_timeout_trigger_pulse = 1'b0;

        if (scl_falling
            && (active_fault_inject_type == FAULT_INJECT_CLOCK_STRETCH_TIMEOUT)
            && (fibyte_idx == active_fault_inject_byte_idx)
        ) begin
            case (state_next)
                SLAVE_RX_LOW: begin
                    if ((state == SLAVE_RX_HIGH)
                        && fibyte_valid
                        && (active_fault_inject_bit_idx == {1'b0, rx_byte_bit_idx - 3'd1})
                    ) begin
                        xfer_clock_stretch_timeout_trigger_pulse = 1'b1;
                    end

                    if ((state == SLAVE_ACK_HIGH)
                        && !alert_resp_active
                        && (active_fault_inject_bit_idx == 4'd7)
                    ) begin
                        xfer_clock_stretch_timeout_trigger_pulse = 1'b1;
                    end
                end

                SLAVE_ACK_LOW: begin
                    if (fibyte_valid
                        && (active_fault_inject_bit_idx == ACK_BIT_IDX)
                    ) begin
                        xfer_clock_stretch_timeout_trigger_pulse = 1'b1;
                    end
                end

                SLAVE_TX_WAIT: begin
                    if ((state == SLAVE_ACK_HIGH)
                        && !alert_resp_active
                        && (active_fault_inject_bit_idx == 4'd7)
                    ) begin
                        xfer_clock_stretch_timeout_trigger_pulse = 1'b1;
                    end

                    if ((state == MASTER_ACK_HIGH)
                        && !alert_resp_active
                        && (active_fault_inject_bit_idx == 4'd7)
                    ) begin
                        xfer_clock_stretch_timeout_trigger_pulse = 1'b1;
                    end
                end

                SLAVE_TX_LOW: begin
                    if ((state == SLAVE_TX_HIGH)
                        && fibyte_valid
                        && (active_fault_inject_bit_idx == {1'b0, tx_byte_bit_idx - 3'd1})
                    ) begin
                        xfer_clock_stretch_timeout_trigger_pulse = 1'b1;
                    end
                end

                MASTER_ACK_LOW: begin
                    if (fibyte_valid
                        && (active_fault_inject_bit_idx == ACK_BIT_IDX)
                    ) begin
                        xfer_clock_stretch_timeout_trigger_pulse = 1'b1;
                    end
                end

                default: begin
                end

            endcase
        end
    end

    always_ff @(posedge clk_i) begin
        if (!rst_n_i) begin
            xfer_clock_stretch_timeout_cnt <= 32'd0;
        end else begin
            if (xfer_clock_stretch_timeout_trigger_pulse) begin
                xfer_clock_stretch_timeout_cnt <= CLOCK_STRETCH_TIMEOUT_CYCLES;
            end else if (xfer_clock_stretch_timeout_cnt != 32'd0) begin
                xfer_clock_stretch_timeout_cnt <= xfer_clock_stretch_timeout_cnt - 32'd1;
            end
        end
    end

    /* FSM Part 1: Register current state */
    always_ff @(posedge clk_i) begin
        if (!rst_n_i) begin
            state <= IDLE;
        end else begin
            state <= state_next;
        end
    end

    /* FSM Part 2: Select next state */
    always_comb begin
        state_next = state;

        if (start_pulse) begin
            state_next = START;
        end else if (repeated_start_pulse) begin
            state_next = START;
        end else if (stop_pulse) begin
            state_next = IDLE;
        end else begin
            case (state)
                IDLE: begin
                    state_next = state;
                end

                START: begin
                    if (scl_falling) begin
                        state_next = SLAVE_RX_LOW;
                    end
                end

                SLAVE_RX_LOW: begin
                    if (scl_rising) begin
                        state_next = SLAVE_RX_HIGH;
                    end
                end

                SLAVE_RX_HIGH: begin
                    if (scl_falling) begin
                        if (rx_byte_bit_idx == 3'd0) begin
                            state_next = SLAVE_ACK_LOW;
                        end else begin
                            state_next = SLAVE_RX_LOW;
                        end
                    end
                end

                SLAVE_ACK_LOW: begin
                    if (scl_rising) begin
                        state_next = SLAVE_ACK_HIGH;
                    end
                end

                SLAVE_ACK_HIGH: begin
                    if (scl_falling) begin
                        if (slave_ack_bit == NACK) begin
                            state_next = IGNORE;
                        end else if (addr_direction == MASTER_READ) begin
                            state_next = SLAVE_TX_WAIT;
                        end else begin
                            state_next = SLAVE_RX_LOW;
                        end
                    end
                end

                SLAVE_TX_WAIT: begin
                    if (alert_resp_active) begin
                        state_next = SLAVE_TX_LOAD;
                    end

                    if (txmsg_pec_load_pulse) begin
                        state_next = SLAVE_TX_LOAD;
                    end

                    if (exec_read_data_valid_i) begin
                        state_next = SLAVE_TX_LOAD;
                    end
                end

                SLAVE_TX_LOAD: begin
                    state_next = SLAVE_TX_MSB_DRV;
                end

                SLAVE_TX_MSB_DRV: begin
                    state_next = SLAVE_TX_LOW;
                end

                SLAVE_TX_LOW: begin
                    if (scl_rising) begin
                        state_next = SLAVE_TX_HIGH;
                    end
                end

                SLAVE_TX_HIGH: begin
                    if (scl_falling) begin
                        if (tx_byte_bit_idx == 3'd0) begin
                            state_next = MASTER_ACK_LOW;
                        end else begin
                            state_next = SLAVE_TX_LOW;
                        end
                    end
                end

                MASTER_ACK_LOW: begin
                    if (scl_rising) begin
                        state_next = MASTER_ACK_HIGH;
                    end
                end

                MASTER_ACK_HIGH: begin
                    if (scl_falling) begin
                        if (master_ack_bit == NACK) begin
                            state_next = IGNORE;
                        end else if (alert_resp_active) begin
                            state_next = IGNORE;
                        end else begin
                            state_next = SLAVE_TX_WAIT;
                        end
                    end
                end

                IGNORE: begin
                    state_next = state;
                end

                default: begin
                    state_next = IDLE;
                end

            endcase
        end
    end

    /* FSM Part 3A: Handle RX and TX */
    always_ff @(posedge clk_i) begin
        if (!rst_n_i) begin
            clear_msg_ctx();
            clear_xfer_ctx();
            addr_active <= 1'b0;
        end else begin
            if (start_pulse) begin
                clear_msg_ctx();
                clear_xfer_ctx();
                addr_active <= 1'b1;
            end else if (repeated_start_pulse) begin
                clear_msg_ctx();
                addr_active <= 1'b1;
                if (txmsg_active
                    && (!txmsg_payload_byte0_loaded || (txmsg_data_cnt < txmsg_data_length))
                ) begin
                    txmsg_data_cnt_err_latched <= 1'b1;
                end
            end else if (stop_pulse) begin
                clear_msg_ctx();
                clear_xfer_ctx();
                addr_active <= 1'b0;
            end else if (state_next != state) begin
                case (state_next)
                    SLAVE_RX_LOW: begin
                        sda_drv_low <= 1'b0;

                        if ((state == SLAVE_ACK_HIGH) && addr_active) begin
                            addr_active <= 1'b0;
                            rxmsg_active <= 1'b1;
                            if (extcmd_en_i) begin
                                extcmd_write_active <= extcmd_received;
                            end else begin
                                cmd_received <= 1'b0;
                                rxmsg_payload_cnt <= 9'd0;
                            end
                        end

                        if (state == SLAVE_RX_HIGH) begin
                            rx_byte_bit_idx <= rx_byte_bit_idx - 3'd1;
                        end
                    end

                    SLAVE_RX_HIGH: begin
                        rx_byte_shift <= {rx_byte_shift[6:0], sda};

                        if (rx_byte_bit_idx == 3'd0) begin
                            if (addr_active) begin
                                addr_direction <= sda;
                                if (rx_byte_shift[6:0] == ALERT_RESP_ADDR) begin
                                    alert_resp_active <= 1'b1;
                                end else begin
                                    alert_resp_active <= 1'b0;
                                end
                                if (addr_accepted_comb) begin
                                    slave_ack_bit <= ACK;
                                end else begin
                                    slave_ack_bit <= NACK;

                                    if (!extcmd_en_i
                                        && !groupcmd_confirmed && (rx_byte_shift[6:0] != ALERT_RESP_ADDR)
                                        && addr_matched_comb && (sda == MASTER_READ)
                                        && cmd_received
                                        && !xfer_nack_injected
                                    ) begin
                                        if (rxmsg_payload_cnt == 9'd1) begin
                                            rxmsg_data_cnt_err_latched <= 1'b1;
                                        end

                                        if (rxmsg_payload_cnt >= 9'd3) begin
                                            rxmsg_data_cnt_err_latched <= 1'b1;
                                        end
                                    end
                                end
                            end else if (xfer_nack_trigger_pulse) begin
                                slave_ack_bit <= NACK;
                            end else begin
                                slave_ack_bit <= ACK;
                            end
                        end
                    end

                    SLAVE_ACK_LOW: begin
                        rx_byte_bit_idx <= 3'd7;

                        if (slave_ack_bit == ACK) begin
                            sda_drv_low <= 1'b1;
                        end else begin
                            sda_drv_low <= 1'b0;
                        end

                        if (addr_active && (addr_direction == MASTER_READ)) begin
                            if (!alert_resp_active) begin
                                pec_val <= calc_pec(pec_val, rx_byte_shift);
                            end
                        end else if (addr_active && (addr_direction == MASTER_WRITE)) begin
                            if (extcmd_en_i) begin
                                pec_val <= calc_pec(pec_val, rx_byte_shift);
                            end else begin
                                pec_val <= calc_pec(8'h00, rx_byte_shift);
                            end
                        end else begin
                            pec_val <= calc_pec(pec_val, rx_byte_shift);
                        end

                        if (!addr_active) begin
                            if (extcmd_en_i) begin
                                if (!cmd_received) begin
                                    cmd_byte <= rx_byte_shift;
                                    extcmd_byte[15:8] <= rx_byte_shift;
                                    cmd_received <= 1'b1;
                                end else if (!extcmd_received) begin
                                    extcmd_byte[7:0] <= rx_byte_shift;
                                    extcmd_received <= 1'b1;
                                end else begin
                                    receive_rxmsg_payload_bytes();
                                end
                            end else begin
                                if (!cmd_received) begin
                                    cmd_byte <= rx_byte_shift;
                                    cmd_received <= 1'b1;
                                end else begin
                                    receive_rxmsg_payload_bytes();
                                end
                            end
                        end
                    end

                    SLAVE_ACK_HIGH: begin
                    end

                    SLAVE_TX_WAIT: begin
                        sda_drv_low <= 1'b0;

                        if (state == SLAVE_ACK_HIGH) begin
                            addr_active <= 1'b0;
                            if (!alert_resp_active) begin
                                txmsg_active <= 1'b1;
                            end
                        end
                    end

                    SLAVE_TX_LOAD: begin
                        txmsg_data_byte_loaded <= exec_read_data_consumed_pulse;

                        if (alert_resp_active) begin
                            tx_byte_buffer <= {DEVICE_ADDR, 1'b0};
                        end else if (txmsg_pec_load_pulse) begin
                            txmsg_pec_loaded <= 1'b1;
                            if (xfer_pec_err_trigger_pulse) begin
                                tx_byte_buffer <= pec_val ^ FAULT_INJECT_PEC_ERR_MASK;
                            end else begin
                                tx_byte_buffer <= pec_val;
                            end
                        end else if (exec_read_data_overflow_i) begin
                            tx_byte_buffer <= exec_read_data_byte_i;
                        end else if (!txmsg_payload_byte0_loaded) begin
                            txmsg_payload_byte0_loaded <= 1'b1;
                            txmsg_data_length <= exec_read_data_length_i;
                            if (exec_read_data_length_i >= 8'd3) begin
                                tx_byte_buffer <= exec_read_data_length_i;
                            end else begin
                                tx_byte_buffer <= exec_read_data_byte_i;
                            end
                        end else begin
                            tx_byte_buffer <= exec_read_data_byte_i;
                        end
                    end

                    SLAVE_TX_MSB_DRV: begin
                        if (tx_byte_buffer[7] == 1'b0) begin
                            sda_drv_low <= 1'b1;
                        end else begin
                            sda_drv_low <= 1'b0;
                        end
                    end

                    SLAVE_TX_LOW: begin
                        if (state == SLAVE_TX_HIGH) begin
                            tx_byte_bit_idx <= tx_byte_bit_idx - 3'd1;
                            if (tx_byte_buffer[tx_byte_bit_idx - 3'd1] == 1'b0) begin
                                sda_drv_low <= 1'b1;
                            end else begin
                                sda_drv_low <= 1'b0;
                            end
                        end
                    end

                    SLAVE_TX_HIGH: begin
                    end

                    MASTER_ACK_LOW: begin
                        sda_drv_low <= 1'b0;
                        tx_byte_bit_idx <= 3'd7;
                        if (txmsg_data_byte_loaded) begin
                            if (txmsg_data_cnt < txmsg_data_length) begin
                                txmsg_data_cnt <= txmsg_data_cnt + 8'd1;
                            end else begin
                                txmsg_data_cnt_err_latched <= 1'b1;
                            end
                        end
                        if (!alert_resp_active && !txmsg_pec_loaded) begin
                            pec_val <= calc_pec(pec_val, tx_byte_buffer);
                        end
                    end

                    MASTER_ACK_HIGH: begin
                        master_ack_bit <= sda;

                        if ((sda == NACK)
                            && txmsg_active
                            && (!txmsg_payload_byte0_loaded || (txmsg_data_cnt < txmsg_data_length))
                        ) begin
                            txmsg_data_cnt_err_latched <= 1'b1;
                        end
                    end

                    IGNORE: begin
                        sda_drv_low <= 1'b0;
                        addr_active <= 1'b0;
                    end

                    default: begin
                        sda_drv_low <= 1'b0;
                    end

                endcase
            end
        end
    end

    /* FSM Part 3B: Track the FI-byte index and consume injected faults */
    always_ff @(posedge clk_i) begin
        if (!rst_n_i) begin
            fibyte_idx <= 17'd0;
            active_fault_inject_type <= FAULT_INJECT_NONE;
            active_fault_inject_byte_idx <= 16'd0;
            active_fault_inject_bit_idx <= 4'd0;
            xfer_nack_injected <= 1'b0;
        end else begin
            if (start_pulse) begin
                fibyte_idx <= 17'd0;
                active_fault_inject_type <= pending_fault_inject_type;
                active_fault_inject_byte_idx <= pending_fault_inject_byte_idx;
                active_fault_inject_bit_idx <= pending_fault_inject_bit_idx;
                xfer_nack_injected <= 1'b0;
            end else if (repeated_start_pulse) begin
            end else if (stop_pulse) begin
                fibyte_idx <= 17'd0;
                active_fault_inject_type <= FAULT_INJECT_NONE;
                active_fault_inject_byte_idx <= 16'd0;
                active_fault_inject_bit_idx <= 4'd0;
                xfer_nack_injected <= 1'b0;
            end else if (state_next != state) begin
                if (xfer_clock_stretch_timeout_trigger_pulse) begin
                    active_fault_inject_type <= FAULT_INJECT_NONE;
                end

                case (state_next)
                    SLAVE_RX_HIGH: begin
                        if (xfer_nack_trigger_pulse) begin
                            active_fault_inject_type <= FAULT_INJECT_NONE;
                            xfer_nack_injected <= 1'b1;
                        end
                    end

                    SLAVE_ACK_LOW, MASTER_ACK_LOW: begin
                        if (fibyte_valid && (fibyte_idx < FAULT_INJECT_BYTE_IDX_LIMIT)) begin
                            fibyte_idx <= fibyte_idx + 17'd1;
                        end
                    end

                    SLAVE_TX_LOAD: begin
                        if (xfer_pec_err_trigger_pulse) begin
                            active_fault_inject_type <= FAULT_INJECT_NONE;
                        end
                    end

                    default: begin
                    end

                endcase
            end
        end
    end

    /* Connect output ports */
    assign scl_drv_low_o = scl_drv_low;
    assign sda_drv_low_o = sda_drv_low;
    assign alert_drv_low_o = alert_drv_low;
    assign pec_err_n_o = pec_err_n;
    assign data_cnt_err_n_o = data_cnt_err_n;
    assign exec_read_en_o = exec_read_en;
    assign exec_read_mem_type_o = exec_read_mem_type;
    assign exec_read_cmd_o = exec_read_cmd;
    assign exec_read_extcmd_o = exec_read_extcmd;
    assign exec_read_data_consumed_pulse_o = exec_read_data_consumed_pulse;
    assign exec_read_done_pulse_o = exec_read_done_pulse;
    assign exec_write_pulse_o = exec_write_pulse;
    assign exec_write_mem_type_o = exec_write_mem_type;
    assign exec_write_cmd_o = exec_write_cmd;
    assign exec_write_extcmd_o = exec_write_extcmd;
    assign exec_write_data_length_o = exec_write_data_length;
    assign exec_write_data_bytes_o = exec_write_data_bytes;

endmodule
