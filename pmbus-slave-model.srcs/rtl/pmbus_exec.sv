/**
 * @file    pmbus_exec.sv
 * @author  Rainer Yutai Meng
 * @license GPL-3.0-or-later
 */

`timescale 1ns / 1ps

module pmbus_exec (
    input  logic        clk_i,
    input  logic        rst_n_i,
    /* Write signals */
    input  logic        exec_write_pulse_i,
    input  pmbus_pkg::pmbus_mem_type_t exec_write_mem_type_i,
    input  logic [7:0]  exec_write_cmd_i,
    input  logic [15:0] exec_write_extcmd_i,
    input  logic [8:0]  exec_write_data_length_i,
    input  logic [7:0]  exec_write_data_bytes_i [0:254],
    output logic        exec_write_busy_o,
    /* Read signals */
    input  logic        exec_read_en_i,
    input  pmbus_pkg::pmbus_mem_type_t exec_read_mem_type_i,
    input  logic [7:0]  exec_read_cmd_i,
    input  logic [15:0] exec_read_extcmd_i,
    input  logic        core_read_data_consumed_pulse_i,
    input  logic        core_read_msg_stop_pulse_i,
    output logic        exec_read_data_valid_o,
    output logic [8:0]  exec_read_data_length_o,
    output logic [7:0]  exec_read_data_byte_o,
    output logic        exec_read_data_overflow_o
);
    /* Import package */
    import pmbus_pkg::*;

    /* Byte memory */
    logic       byte_mem_write_en;
    logic [7:0] byte_mem_write_memdata;
    logic [7:0] byte_mem_read_memdata;

    byte_mem byte_mem_instance (
        .clk_i           (clk_i),
        .rst_n_i         (rst_n_i),
        .write_en_i      (byte_mem_write_en),
        .write_memdata_i (byte_mem_write_memdata),
        .read_memdata_o  (byte_mem_read_memdata)
    );

    /* Command memory */
    logic        cmd_mem_write_en;
    logic [15:0] cmd_mem_write_addr;
    logic [7:0]  cmd_mem_write_memdata;
    logic [15:0] cmd_mem_read_addr;
    logic [7:0]  cmd_mem_read_memdata;

    cmd_mem cmd_mem_instance (
        .clk_i           (clk_i),
        .rst_n_i         (rst_n_i),
        .write_en_i      (cmd_mem_write_en),
        .write_addr_i    (cmd_mem_write_addr),
        .write_memdata_i (cmd_mem_write_memdata),
        .read_addr_i     (cmd_mem_read_addr),
        .read_memdata_o  (cmd_mem_read_memdata)
    );

    /* Extended command memory */
    logic        extcmd_mem_write_en;
    logic [16:0] extcmd_mem_write_addr;
    logic [7:0]  extcmd_mem_write_memdata;
    logic [16:0] extcmd_mem_read_addr;
    logic [7:0]  extcmd_mem_read_memdata;

    extcmd_mem extcmd_mem_instance (
        .clk_i           (clk_i),
        .rst_n_i         (rst_n_i),
        .write_en_i      (extcmd_mem_write_en),
        .write_addr_i    (extcmd_mem_write_addr),
        .write_memdata_i (extcmd_mem_write_memdata),
        .read_addr_i     (extcmd_mem_read_addr),
        .read_memdata_o  (extcmd_mem_read_memdata)
    );

    /* Command read message counter memory */
    logic       cmd_read_msg_cnt_write_en;
    logic [7:0] cmd_read_msg_cnt_write_addr;
    logic [8:0] cmd_read_msg_cnt_write_memdata;
    logic [8:0] cmd_read_msg_cnt_read_memdata;

    cmd_readmsg_cnt_mem cmd_readmsg_cnt_mem_instance (
        .clk_i           (clk_i),
        .rst_n_i         (rst_n_i),
        .write_en_i      (cmd_read_msg_cnt_write_en),
        .write_addr_i    (cmd_read_msg_cnt_write_addr),
        .write_memdata_i (cmd_read_msg_cnt_write_memdata),
        .read_addr_i     (exec_read_cmd_i),
        .read_memdata_o  (cmd_read_msg_cnt_read_memdata)
    );

    /* Extended command read message counter memory */
    logic        extcmd_read_msg_cnt_write_en;
    logic [15:0] extcmd_read_msg_cnt_write_addr;
    logic [3:0]  extcmd_read_msg_cnt_write_memdata;
    logic [3:0]  extcmd_read_msg_cnt_read_memdata;

    extcmd_readmsg_cnt_mem extcmd_readmsg_cnt_mem_instance (
        .clk_i           (clk_i),
        .rst_n_i         (rst_n_i),
        .write_en_i      (extcmd_read_msg_cnt_write_en),
        .write_addr_i    (extcmd_read_msg_cnt_write_addr),
        .write_memdata_i (extcmd_read_msg_cnt_write_memdata),
        .read_addr_i     (exec_read_extcmd_i),
        .read_memdata_o  (extcmd_read_msg_cnt_read_memdata)
    );

    /* Generate write driver signals */
    pmbus_mem_type_t write_mem_type;
    logic        write_busy;
    logic [7:0]  write_cmd;
    logic [15:0] write_extcmd;
    logic [8:0]  write_data_length;
    logic [8:0]  write_data_idx;
    logic [7:0]  write_data_buffer [0:254];

    always_ff @(posedge clk_i) begin
        if (!rst_n_i) begin
            write_busy <= 1'b0;
            write_mem_type <= PMBUS_MEM_BYTE;
            write_cmd <= 8'h0;
            write_extcmd <= 16'h0;
            write_data_length <= 9'd0;
            write_data_idx <= 9'd0;
        end else begin
            if (write_busy) begin
                if (write_data_idx + 1'd1 >= write_data_length) begin
                    write_busy <= 1'b0;
                end else begin
                    write_data_idx <= write_data_idx + 1'd1;
                end
            end else begin
                if (exec_write_pulse_i && (exec_write_data_length_i != 9'd0)) begin
                    write_busy <= 1'b1;
                    write_mem_type <= exec_write_mem_type_i;
                    write_cmd <= exec_write_cmd_i;
                    write_extcmd <= exec_write_extcmd_i;
                    write_data_length <= exec_write_data_length_i;
                    write_data_idx <= 9'd0;
                    for (int data_idx = 0; data_idx < 255; data_idx = data_idx + 1) begin
                        write_data_buffer[data_idx] <= exec_write_data_bytes_i[data_idx];
                    end
                end
            end
        end
    end

    assign exec_write_busy_o = write_busy;

    /* Generate byte memory write signal */
    assign byte_mem_write_en = write_busy && write_mem_type == PMBUS_MEM_BYTE;
    assign byte_mem_write_memdata = write_data_buffer[write_data_idx];

    /* Generate command memory write signal */
    assign cmd_mem_write_en = write_busy && write_mem_type == PMBUS_MEM_CMD;
    assign cmd_mem_write_addr = {write_cmd, 8'h00} + write_data_idx;
    assign cmd_mem_write_memdata = write_data_buffer[write_data_idx];

    /* Generate extended command memory write signal */
    assign extcmd_mem_write_en = write_busy && write_mem_type == PMBUS_MEM_EXTCMD;
    assign extcmd_mem_write_addr = {write_extcmd, 1'h0} + write_data_idx;
    assign extcmd_mem_write_memdata = write_data_buffer[write_data_idx];

    /* Read latched parameter */
    pmbus_mem_type_t read_mem_type;
    logic [7:0]  read_cmd;
    logic [15:0] read_extcmd;

    /* Read state */
    logic       read_active;
    logic       process_call_read_phase_active;
    logic [8:0] read_data_idx;
    logic [7:0] read_memdata;

    /* Select read data from 3 memory */
    always_comb begin
        read_memdata = 8'd0;

        case (read_mem_type)
            PMBUS_MEM_BYTE: begin
                read_memdata = byte_mem_read_memdata;
            end
            PMBUS_MEM_CMD: begin
                read_memdata = cmd_mem_read_memdata;
            end
            PMBUS_MEM_EXTCMD: begin
                read_memdata = extcmd_mem_read_memdata;
            end
        endcase
    end

    /* Generate command memory & extended command memory read address */
    assign cmd_mem_read_addr = {read_cmd, 8'h00} + read_data_idx;
    assign extcmd_mem_read_addr = {read_extcmd, 1'h0} + read_data_idx;

    /* Read FSM */
    typedef enum logic [1:0] {
        MEM_READ_IDLE,
        MEM_READ_FETCH,
        MEM_READ_BUSY,
        MEM_READ_READY
    } read_state_t;

    read_state_t read_state;
    read_state_t read_state_next;

    always_ff @(posedge clk_i) begin
        if (!rst_n_i) begin
            read_state <= MEM_READ_IDLE;
        end else begin
            read_state <= read_state_next;
        end
    end

    always_comb begin
        read_state_next = read_state;

        if (!exec_read_en_i) begin
            read_state_next = MEM_READ_IDLE;
        end else begin
            case (read_state)
                MEM_READ_IDLE: begin
                    read_state_next = MEM_READ_FETCH;
                end

                MEM_READ_FETCH: begin
                    if (!write_busy) begin
                        read_state_next = MEM_READ_BUSY;
                    end
                end

                MEM_READ_BUSY: begin
                    read_state_next = MEM_READ_READY;
                end

                MEM_READ_READY: begin
                    if (core_read_data_consumed_pulse_i) begin
                        read_state_next = MEM_READ_FETCH;
                    end
                end

                default: begin
                    read_state_next = MEM_READ_IDLE;
                end
            endcase
        end
    end

    always_ff @(posedge clk_i) begin
        if (!rst_n_i) begin
            read_active <= 1'b0;
            process_call_read_phase_active <= 1'b0;
            read_mem_type <= PMBUS_MEM_BYTE;
            read_cmd <= 8'd0;
            read_extcmd <= 16'd0;
            read_data_idx <= 9'd0;
            exec_read_data_length_o <= 9'd1;
            exec_read_data_byte_o <= 8'd0;
            exec_read_data_overflow_o <= 1'b0;
        end else begin
            if (!exec_read_en_i) begin
                read_active <= 1'b0;
                process_call_read_phase_active <= 1'b0;
                read_mem_type <= PMBUS_MEM_BYTE;
                read_cmd <= 8'd0;
                read_extcmd <= 16'd0;
                read_data_idx <= 9'd0;
                exec_read_data_length_o <= 9'd1;
                exec_read_data_byte_o <= 8'd0;
                exec_read_data_overflow_o <= 1'b0;
            end else begin
                if (!read_active) begin
                    read_active <= 1'b1;
                    process_call_read_phase_active <= exec_write_pulse_i;
                    read_mem_type <= exec_read_mem_type_i;
                    read_cmd <= exec_read_cmd_i;
                    read_extcmd <= exec_read_extcmd_i;
                    read_data_idx <= 9'd0;
                    if (exec_read_mem_type_i == PMBUS_MEM_EXTCMD) begin
                        if (extcmd_read_msg_cnt_read_memdata < 4'd8) begin
                            exec_read_data_length_o <= 9'd1;
                        end else begin
                            exec_read_data_length_o <= 9'd2;
                        end
                    end else if (exec_read_mem_type_i == PMBUS_MEM_BYTE) begin
                        exec_read_data_length_o <= 9'd1;
                    end else begin
                        if (exec_write_pulse_i) begin
                            exec_read_data_length_o <= exec_write_data_length_i;
                        end else begin
                            if (cmd_read_msg_cnt_read_memdata < 9'd8) begin
                                exec_read_data_length_o <= 9'd1;
                            end else if (cmd_read_msg_cnt_read_memdata < 9'd16) begin
                                exec_read_data_length_o <= 9'd2;
                            end else if ((cmd_read_msg_cnt_read_memdata >= 9'd16) && (cmd_read_msg_cnt_read_memdata <= 9'd267)) begin
                                exec_read_data_length_o <= cmd_read_msg_cnt_read_memdata - 9'd13;
                            end else if (cmd_read_msg_cnt_read_memdata >= 9'd268) begin
                                exec_read_data_length_o <= 9'd255;
                            end else begin
                                exec_read_data_length_o <= 9'd1;
                            end
                        end
                    end
                    exec_read_data_byte_o <= 8'd0;
                    exec_read_data_overflow_o <= 1'b0;
                end else begin
                    case (read_state)
                        MEM_READ_BUSY: begin
                            if (read_data_idx >= exec_read_data_length_o) begin
                                exec_read_data_byte_o <= READ_MSG_OVERFLOW_PADDING_BYTE;
                                exec_read_data_overflow_o <= 1'b1;
                            end else begin
                                exec_read_data_byte_o <= read_memdata;
                                exec_read_data_overflow_o <= 1'b0;
                            end
                        end

                        MEM_READ_READY: begin
                            if (core_read_data_consumed_pulse_i) begin
                                if (read_data_idx != 9'h1ff) begin
                                    read_data_idx <= read_data_idx + 1'b1;
                                end
                            end
                        end
                        default: begin
                        end
                    endcase
                end
            end
        end
    end

    /* Output read valid signal */
    always_comb begin
        exec_read_data_valid_o = 1'b0;
        if (read_state == MEM_READ_READY) begin
            exec_read_data_valid_o = 1'b1;
        end
    end

    /* Refresh command read message counter memory (exclude [block] process call) */
    always_comb begin
        cmd_read_msg_cnt_write_en = 1'b0;
        cmd_read_msg_cnt_write_addr = exec_write_cmd_i;
        cmd_read_msg_cnt_write_memdata = 9'd0;

        if (exec_write_mem_type_i == PMBUS_MEM_CMD) begin
            if (exec_write_pulse_i) begin
                cmd_read_msg_cnt_write_en = 1'b1;
                cmd_read_msg_cnt_write_addr = exec_write_cmd_i;
                cmd_read_msg_cnt_write_memdata = 9'd0;
            end
        end

        if (read_mem_type == PMBUS_MEM_CMD) begin
            if (read_active && !process_call_read_phase_active && core_read_msg_stop_pulse_i) begin
                cmd_read_msg_cnt_write_en = 1'b1;
                cmd_read_msg_cnt_write_addr = read_cmd;
                if (cmd_read_msg_cnt_read_memdata < 9'd268) begin
                    cmd_read_msg_cnt_write_memdata = cmd_read_msg_cnt_read_memdata + 9'd1;
                end else begin
                    cmd_read_msg_cnt_write_memdata = 9'd0;
                end
            end
        end
    end

    /* Refresh extended command read message counter memory (exclude [block] process call) */
    always_comb begin
        extcmd_read_msg_cnt_write_en = 1'b0;
        extcmd_read_msg_cnt_write_addr = exec_write_extcmd_i;
        extcmd_read_msg_cnt_write_memdata = 4'd0;

        if (exec_write_mem_type_i == PMBUS_MEM_EXTCMD) begin
            if (exec_write_pulse_i) begin
                extcmd_read_msg_cnt_write_en = 1'b1;
                extcmd_read_msg_cnt_write_addr = exec_write_extcmd_i;
                extcmd_read_msg_cnt_write_memdata = 4'd0;
            end
        end

        if (read_mem_type == PMBUS_MEM_EXTCMD) begin
            if (read_active
                && !process_call_read_phase_active
                && core_read_msg_stop_pulse_i
            ) begin
                extcmd_read_msg_cnt_write_en = 1'b1;
                extcmd_read_msg_cnt_write_addr = read_extcmd;
                extcmd_read_msg_cnt_write_memdata = extcmd_read_msg_cnt_read_memdata + 4'd1;
            end
        end
    end

endmodule
