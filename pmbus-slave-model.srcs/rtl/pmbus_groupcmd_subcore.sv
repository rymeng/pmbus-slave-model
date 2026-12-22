/**
 * @file    pmbus_groupcmd_subcore.sv
 * @author  Rainer Yutai Meng
 * @license GPL-3.0-or-later
 */

`timescale 1ns / 1ps

module pmbus_groupcmd_subcore (
    input  logic       clk_i,
    input  logic       rst_n_i,
    /* Detect START, repeated START and STOP */
    input  logic       start_pulse_i,
    input  logic       repeated_start_pulse_i,
    input  logic       stop_pulse_i,
    /* Receive write address */
    input  logic       addr_matched_comb_i,
    input  logic       waddr_received_pulse_i,
    /* Receive command and payload bytes */
    input  logic [7:0] rx_byte_shift_i,
    input  logic       cmd_received_pulse_i,
    input  logic       payload_received_pulse_i,
    /* Check PEC */
    input  logic       pec_en_i,
    input  logic [7:0] pec_val_i,
    /* Invalidate RX message */
    input  logic       msg_invalid_pulse_i,
    /* Confirm group command */
    output logic       groupcmd_confirmed_o,
    /* Report repeated write address */
    output logic       waddr_invalid_pulse_o,
    /* Report errors */
    output logic       pec_err_o,
    output logic       data_cnt_err_o,
    /* Write to executing model */
    output logic       exec_write_pulse_o,
    output pmbus_pkg::mem_type_t exec_write_mem_type_o,
    output logic [7:0] exec_write_cmd_o,
    output logic [7:0] exec_write_data_length_o,
    output logic [7:0] exec_write_data_bytes_o [0:254]
);
    /* Import package */
    import pmbus_pkg::*;

    /* Define write address signals */
    logic waddr_received;
    logic waddr_invalid_pulse;

    /* Define command signal */
    logic [7:0] cmd_byte;

    /* Define RX-message signals */
    logic       rxmsg_active;
    logic       rxmsg_invalid;
    logic [7:0] rxmsg_payload_byte0;
    (* ram_style = "registers" *)
    logic [7:0] rxmsg_payload_bytes [0:255];
    logic [8:0] rxmsg_payload_cnt;
    logic       rxmsg_payload_overflow;
    logic       rxmsg_data_cnt_err;
    logic       rxmsg_pec_err_latched;
    logic       rxmsg_pec_err;

    /* Define group command signals */
    logic groupcmd_confirmed;
    logic groupcmd_valid;

    /* Define write signals for the executing model */
    logic       exec_write_pulse;
    mem_type_t  exec_write_mem_type;
    logic [7:0] exec_write_cmd;
    logic [7:0] exec_write_data_length;
    logic [7:0] exec_write_data_bytes [0:254];

    /* Define byte count error reporting signal */
    logic data_cnt_err;

    /* Define PEC error reporting signal */
    logic pec_err;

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
        rxmsg_active <= 1'b0;
    endtask

    /* Clear transfer context */
    task automatic clear_xfer_ctx();
        waddr_received <= 1'b0;
        cmd_byte <= 8'h00;
        rxmsg_invalid <= 1'b0;
        rxmsg_payload_byte0 <= 8'h00;
        rxmsg_payload_cnt <= 9'd0;
        rxmsg_payload_overflow <= 1'b0;
        rxmsg_pec_err_latched <= 1'b0;
        groupcmd_confirmed <= 1'b0;
        groupcmd_valid <= 1'b0;
    endtask

    /* Save RX-message payload */
    task automatic receive_rxmsg_payload_bytes();
        if (rxmsg_payload_cnt == 9'd0) begin
            rxmsg_payload_byte0 <= rx_byte_shift_i;
        end
        if (rxmsg_payload_cnt < 9'd257) begin
            if (rxmsg_payload_cnt < 9'd256) begin
                rxmsg_payload_bytes[rxmsg_payload_cnt[7:0]] <= rx_byte_shift_i;
            end
            rxmsg_payload_cnt <= rxmsg_payload_cnt + 9'd1;
        end else begin
            rxmsg_payload_overflow <= 1'b1;
        end
    endtask

    /* Receive group command */
    always_ff @(posedge clk_i) begin
        if (!rst_n_i) begin
            clear_msg_ctx();
            clear_xfer_ctx();
        end else begin
            if (start_pulse_i) begin
                clear_msg_ctx();
                clear_xfer_ctx();
            end else if (repeated_start_pulse_i) begin
                clear_msg_ctx();
                if (pec_en_i && rxmsg_active && (pec_val_i != 8'h00)) begin
                    rxmsg_pec_err_latched <= 1'b1;
                end
            end else if (stop_pulse_i) begin
                clear_msg_ctx();
                clear_xfer_ctx();
            end else begin
                /* Receive write address */
                if (waddr_received_pulse_i) begin
                    waddr_received <= 1'b1;
                    if (waddr_received) begin
                        groupcmd_confirmed <= 1'b1;
                    end

                    if (addr_matched_comb_i && !groupcmd_valid) begin
                        rxmsg_active <= 1'b1;
                        groupcmd_valid <= 1'b1;
                    end else begin
                        rxmsg_active <= 1'b0;
                    end
                end

                if (rxmsg_active) begin
                    /* Receive command */
                    if (cmd_received_pulse_i) begin
                        cmd_byte <= rx_byte_shift_i;
                    end

                    /* Receive payload */
                    if (payload_received_pulse_i) begin
                        receive_rxmsg_payload_bytes();
                    end

                    /* Invalidate RX message */
                    if (msg_invalid_pulse_i) begin
                        rxmsg_invalid <= 1'b1;
                    end
                end
            end
        end
    end

    /* Check data count error */
    always_comb begin
        rxmsg_data_cnt_err = 1'b0;

        if (rxmsg_payload_cnt >= (9'd3 + pec_en_i)) begin
            if (!check_block_xfer_rxmsg_data_cnt(pec_en_i)) begin
                rxmsg_data_cnt_err = 1'b1;
            end
        end
    end

    /* Check PEC error */
    always_comb begin
        rxmsg_pec_err = 1'b0;

        if (pec_en_i) begin
            if (rxmsg_pec_err_latched) begin
                rxmsg_pec_err = 1'b1;
            end

            if (stop_pulse_i && rxmsg_active && (pec_val_i != 8'h00)) begin
                rxmsg_pec_err = 1'b1;
            end
        end
    end

    /* Generate write signals for executing model */
    always_comb begin
        exec_write_mem_type = PMBUS_MEM_CMD;
        exec_write_cmd = cmd_byte;
        exec_write_data_length = 8'd0;
        for (int data_idx = 0; data_idx < 255; data_idx = data_idx + 1) begin
            exec_write_data_bytes[data_idx] = rxmsg_payload_bytes[data_idx];
        end

        if (rxmsg_payload_cnt == (9'd0 + pec_en_i)) begin
            exec_write_mem_type = PMBUS_MEM_BYTE;
            exec_write_data_length = 8'd1;
            exec_write_data_bytes[0] = cmd_byte;
            for (int data_idx = 1; data_idx < 255; data_idx = data_idx + 1) begin
                exec_write_data_bytes[data_idx] = 8'h00;
            end
        end else if (rxmsg_payload_cnt == (9'd1 + pec_en_i)) begin
            exec_write_data_length = 8'd1;
        end else if (rxmsg_payload_cnt == (9'd2 + pec_en_i)) begin
            exec_write_data_length = 8'd2;
        end else if (rxmsg_payload_cnt >= (9'd3 + pec_en_i)) begin
            exec_write_data_length = rxmsg_payload_byte0;
            for (int data_idx = 0; data_idx < 255; data_idx = data_idx + 1) begin
                exec_write_data_bytes[data_idx] = rxmsg_payload_bytes[data_idx + 1];
            end
        end
    end

    /* Generate write pulse for executing model */
    always_comb begin
        exec_write_pulse = 1'b0;

        if (stop_pulse_i
            && groupcmd_confirmed && groupcmd_valid
            && !rxmsg_data_cnt_err && !rxmsg_pec_err && !rxmsg_invalid
        ) begin
            if (pec_en_i) begin
                if (rxmsg_payload_cnt != 9'd0) begin
                    exec_write_pulse = 1'b1;
                end
            end else begin
                exec_write_pulse = 1'b1;
            end
        end
    end

    /* Report repeated write address */
    always_comb begin
        waddr_invalid_pulse = 1'b0;

        if (waddr_received_pulse_i && addr_matched_comb_i && groupcmd_valid) begin
            waddr_invalid_pulse = 1'b1;
        end
    end

    /* Report errors */
    always_comb begin
        data_cnt_err = 1'b0;
        pec_err = 1'b0;

        if (stop_pulse_i
            && groupcmd_confirmed
            && groupcmd_valid && rxmsg_data_cnt_err
        ) begin
            data_cnt_err = 1'b1;
        end

        if (groupcmd_confirmed && rxmsg_pec_err) begin
            pec_err = 1'b1;
        end
    end

    /* Connect output ports */
    assign waddr_invalid_pulse_o = waddr_invalid_pulse;
    assign groupcmd_confirmed_o = groupcmd_confirmed;
    assign exec_write_pulse_o = exec_write_pulse;
    assign exec_write_mem_type_o = exec_write_mem_type;
    assign exec_write_cmd_o = exec_write_cmd;
    assign exec_write_data_length_o = exec_write_data_length;
    assign exec_write_data_bytes_o = exec_write_data_bytes;
    assign data_cnt_err_o = data_cnt_err;
    assign pec_err_o = pec_err;

endmodule
