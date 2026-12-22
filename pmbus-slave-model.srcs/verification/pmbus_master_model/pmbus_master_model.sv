/**
 * @file    pmbus_master_model.sv
 * @author  Rainer Yutai Meng
 * @license GPL-3.0-or-later
 */

`timescale 1ns / 1ps

module pmbus_master_model #(
    parameter bit PEC_EN = 1'b0,
    parameter bit EXTCMD_EN = 1'b0,
    parameter int unsigned CLOCK_PERIOD_NS = 20,
    parameter int unsigned PHASE_NS = 500
) ();

    localparam int unsigned RESET_SETTLE_CYCLES = 20;
    localparam int unsigned WRITE_COMMIT_CYCLES = 600;
    localparam logic [6:0] DEVICE_ADDR = 7'h5a;
    localparam logic [6:0] ALERT_RESPONSE_ADDR = 7'h0c;

    localparam int unsigned BUS_FREE_NS = 500;
    localparam int unsigned START_SETUP_NS = 300;
    localparam int unsigned STOP_TAIL_NS = 200;
    localparam int unsigned INTER_BYTE_NS = 100;

    logic clk = 1'b0;
    logic rst_n;
    logic master_scl_low;
    logic master_sda_low;
    tri1 scl;
    tri1 sda;
    tri1 alert;
    logic pec_en;
    logic extcmd;
    logic [6:0] addr_mask;
    logic alert_button;
    logic uart_rx;
    logic pec_err_n;
    logic data_cnt_err_n;

    logic [7:0] xfer_crc;
    logic [7:0] stimulus [0:256];
    logic [7:0] response [0:256];
    int unsigned response_length;
    int unsigned sweep_step;
    int unsigned sweep_last;

    initial begin
        rst_n = 1'b0;
        master_scl_low = 1'b0;
        master_sda_low = 1'b0;
        pec_en = PEC_EN;
        extcmd = EXTCMD_EN;
        addr_mask = 7'h00;
        alert_button = 1'b1;
        uart_rx = 1'b1;
        xfer_crc = '0;
        response_length = 0;
        sweep_step = 1;
        sweep_last = 0;
    end

    always #(CLOCK_PERIOD_NS / 2) clk = ~clk;

    initial begin
        #(300_000_000_000ns);
        $fatal(1, "Watchdog timeout: test did not finish within 300 s of simulation time");
    end

    assign scl = master_scl_low ? 1'b0 : 1'bz;
    assign sda = master_sda_low ? 1'b0 : 1'bz;

    top dut (
        .clk_i              (clk),
        .rst_n_i            (rst_n),
        .pec_en_i           (pec_en),
        .addr_mask_i        (addr_mask),
        .extcmd_en_i        (extcmd),
        .alert_button_i     (alert_button),
        .pec_err_n_o        (pec_err_n),
        .data_cnt_err_n_o   (data_cnt_err_n),
        .uart_rx_i          (uart_rx),
        .heartbeat_o        (),
        .scl_io             (scl),
        .sda_io             (sda),
        .alert_io           (alert)
    );

    function automatic logic [7:0] crc8_next(
        input logic [7:0] current_crc,
        input logic [7:0] next_byte
    );
        logic [7:0] value;
        value = current_crc ^ next_byte;
        for (int bit_number = 0; bit_number < 8; bit_number = bit_number + 1) begin
            if (value[7]) begin
                value = ((value << 1) ^ 8'h07);
            end else begin
                value = (value << 1);
            end
        end
        return value;
    endfunction

    task automatic crc_reset(); begin
            xfer_crc = '0;
        end
    endtask

    task automatic crc_add(input logic [7:0] value); begin
            xfer_crc = crc8_next(xfer_crc, value);
        end
    endtask

    task automatic configure_sweep(input int unsigned maximum);
        int unsigned parsed; begin
            sweep_step = 255;
            sweep_last = maximum;
            parsed = $value$plusargs("PMBUS_SWEEP_STEP=%d", sweep_step);
            parsed = $value$plusargs("PMBUS_SWEEP_LAST=%d", sweep_last);
            if (sweep_step == 0) begin
                sweep_step = 1;
            end
            if (sweep_last > maximum) begin
                sweep_last = maximum;
            end
            $display("Command sweep: 0x00..0x%02x, step %0d", sweep_last, sweep_step);
        end
    endtask

    task automatic reset_dut(); begin
            master_scl_low = 1'b0;
            master_sda_low = 1'b0;
            rst_n = 1'b0;
            xfer_crc = '0;
            repeat (20) @(posedge clk);
            rst_n = 1'b1;
            repeat (RESET_SETTLE_CYCLES) @(posedge clk);
        end
    endtask

    task automatic wait_write_commit(); begin
            repeat (WRITE_COMMIT_CYCLES) @(posedge clk);
        end
    endtask

    task automatic wait_milliseconds(input int unsigned milliseconds); begin
            repeat (milliseconds * (1_000_000 / CLOCK_PERIOD_NS)) @(posedge clk);
        end
    endtask

    task automatic release_scl(); begin
            master_scl_low = 1'b0;
            wait (scl === 1'b1);
        end
    endtask

    task automatic bus_start(); begin
            master_sda_low = 1'b0;
            release_scl();
            #(BUS_FREE_NS);
            master_sda_low = 1'b1;
            #(START_SETUP_NS);
            master_scl_low = 1'b1;
            #(START_SETUP_NS);
        end
    endtask

    task automatic bus_stop(); begin
            master_scl_low = 1'b1;
            master_sda_low = 1'b1;
            #(INTER_BYTE_NS);
            release_scl();
            #(START_SETUP_NS);
            master_sda_low = 1'b0;
            #(STOP_TAIL_NS);
        end
    endtask

    task automatic write_bus_byte(
        input logic [7:0] value,
        output bit acknowledged
    ); begin
            for (int bit_number = 7; bit_number >= 0; bit_number = bit_number - 1) begin
                master_scl_low = 1'b1;
                if (value[bit_number]) begin
                    master_sda_low = 1'b0;
                end else if (!value[bit_number]) begin
                    master_sda_low = 1'b1;
                end else begin
                    master_sda_low = 1'bx;
                end
                #(PHASE_NS);
                release_scl();
                #(PHASE_NS);
            end
            master_scl_low = 1'b1;
            master_sda_low = 1'b0;
            #(PHASE_NS);
            release_scl();
            #(PHASE_NS / 2);
            if (sda === 1'b0) begin
                acknowledged = 1'b1;
            end else begin
                acknowledged = 1'b0;
            end
            #(PHASE_NS / 2);
            master_scl_low = 1'b1;
            #(INTER_BYTE_NS);
        end
    endtask

    task automatic read_bus_byte(
        input bit acknowledge,
        output logic [7:0] value
    ); begin
            value = '0;
            master_sda_low = 1'b0;
            for (int bit_number = 7; bit_number >= 0; bit_number = bit_number - 1) begin
                master_scl_low = 1'b1;
                #(PHASE_NS);
                release_scl();
                #(PHASE_NS / 2);
                value[bit_number] = sda;
                #(PHASE_NS / 2);
            end
            master_scl_low = 1'b1;
            master_sda_low = acknowledge;
            #(PHASE_NS);
            release_scl();
            #(PHASE_NS);
            master_scl_low = 1'b1;
            #(INTER_BYTE_NS);
        end
    endtask

    task automatic write_byte_bus(input logic [7:0] value);
        bit acknowledged; begin
            write_bus_byte(value, acknowledged);
            if (!acknowledged) begin
                $fatal(1, "Slave did not acknowledge write byte 0x%02x", value);
            end
            crc_add(value);
        end
    endtask

    task automatic write_pec_byte();
        bit acknowledged; begin
            write_bus_byte(xfer_crc, acknowledged);
            if (!acknowledged) begin
                $fatal(1, "Slave did not acknowledge write PEC 0x%02x", xfer_crc);
            end
        end
    endtask

    task automatic read_data_byte(
        input bit acknowledge,
        output logic [7:0] value
    ); begin
            read_bus_byte(acknowledge, value);
            crc_add(value);
        end
    endtask

    task automatic check_read_pec();
        logic [7:0] received_pec; begin
            read_bus_byte(1'b0, received_pec);
            if (received_pec !== xfer_crc) begin
                $fatal(1, "Read back PEC 0x%02x, expected 0x%02x", received_pec, xfer_crc);
            end
        end
    endtask

    task automatic begin_rxmsg(input logic [6:0] addr);
        bit acknowledged; begin
            bus_start();
            crc_reset();
            write_bus_byte({addr, 1'b0}, acknowledged);
            if (!acknowledged) begin
                $fatal(1, "Slave did not acknowledge write addr 0x%02x", addr);
            end
            crc_add({addr, 1'b0});
        end
    endtask

    task automatic begin_txmsg(input logic [6:0] addr);
        bit acknowledged; begin
            bus_start();
            write_bus_byte({addr, 1'b1}, acknowledged);
            if (!acknowledged) begin
                $fatal(1, "Slave did not acknowledge read addr 0x%02x", addr);
            end
            crc_add({addr, 1'b1});
        end
    endtask

    task automatic repeated_start_rxmsg(input logic [6:0] addr);
        bit acknowledged; begin
            bus_start();
            write_bus_byte({addr, 1'b0}, acknowledged);
            if (!acknowledged) begin
                $fatal(1, "Slave did not acknowledge second write addr 0x%02x", addr);
            end
            crc_add({addr, 1'b0});
        end
    endtask

    task automatic quick_command(
        input logic [6:0] addr,
        input bit expect_acknowledge
    );
        bit acknowledged; begin
            bus_start();
            write_bus_byte({addr, 1'b0}, acknowledged);
            if (acknowledged !== expect_acknowledge) begin
                $fatal(1, "Quick Command addr 0x%02x acknowledge %0b, expected %0b", addr, acknowledged, expect_acknowledge);
            end
            bus_stop();
        end
    endtask

    task automatic send_byte(input logic [7:0] data); begin
            begin_rxmsg(DEVICE_ADDR);
            write_byte_bus(data);
            if (pec_en) begin
                write_pec_byte();
            end
            bus_stop();
        end
    endtask

    task automatic receive_byte(output logic [7:0] data);
        bit acknowledged; begin
            bus_start();
            crc_reset();
            write_bus_byte({DEVICE_ADDR, 1'b1}, acknowledged);
            if (!acknowledged) begin
                $fatal(1, "Receive Byte did not get addr acknowledge");
            end
            crc_add({DEVICE_ADDR, 1'b1});
            read_data_byte(pec_en, data);
            if (pec_en) begin
                check_read_pec();
            end
            bus_stop();
        end
    endtask

    task automatic write_byte(
        input logic [7:0] command,
        input logic [7:0] data
    ); begin
            begin_rxmsg(DEVICE_ADDR);
            write_byte_bus(command);
            write_byte_bus(data);
            if (pec_en) begin
                write_pec_byte();
            end
            bus_stop();
        end
    endtask

    task automatic write_word(
        input logic [7:0] command,
        input logic [7:0] data_low,
        input logic [7:0] data_high
    ); begin
            begin_rxmsg(DEVICE_ADDR);
            write_byte_bus(command);
            write_byte_bus(data_low);
            write_byte_bus(data_high);
            if (pec_en) begin
                write_pec_byte();
            end
            bus_stop();
        end
    endtask

    task automatic read_byte(
        input logic [7:0] command,
        output logic [7:0] data
    ); begin
            begin_rxmsg(DEVICE_ADDR);
            write_byte_bus(command);
            begin_txmsg(DEVICE_ADDR);
            read_data_byte(pec_en, data);
            if (pec_en) begin
                check_read_pec();
            end
            bus_stop();
        end
    endtask

    task automatic read_word(
        input logic [7:0] command,
        output logic [7:0] data_low,
        output logic [7:0] data_high
    ); begin
            begin_rxmsg(DEVICE_ADDR);
            write_byte_bus(command);
            begin_txmsg(DEVICE_ADDR);
            read_data_byte(1'b1, data_low);
            read_data_byte(pec_en, data_high);
            if (pec_en) begin
                check_read_pec();
            end
            bus_stop();
        end
    endtask

    task automatic block_read(
        input logic [7:0] command,
        input int unsigned expected_length
    );
        logic [7:0] length_value; begin
            begin_rxmsg(DEVICE_ADDR);
            write_byte_bus(command);
            begin_txmsg(DEVICE_ADDR);
            read_data_byte(1'b1, length_value);
            response_length = length_value;
            response[0] = length_value;
            if (length_value !== expected_length[7:0]) begin
                $fatal(1, "Block Read command 0x%02x returned length %0d, expected %0d", command, length_value, expected_length);
            end
            for (int unsigned index = 0; index < expected_length; index = index + 1) begin
                read_data_byte(pec_en || (index < expected_length - 1), response[index + 1]);
            end
            if (pec_en) begin
                check_read_pec();
            end
            bus_stop();
        end
    endtask

    task automatic block_write(
        input logic [7:0] command,
        input int unsigned length
    ); begin
            begin_rxmsg(DEVICE_ADDR);
            write_byte_bus(command);
            write_byte_bus(length[7:0]);
            for (int unsigned index = 0; index < length; index = index + 1) begin
                write_byte_bus(stimulus[index]);
            end
            if (pec_en) begin
                write_pec_byte();
            end
            bus_stop();
        end
    endtask

    /* Check process call handshakes through STOP */
    bit check_call_txmsg;
    bit expect_block_call;
    int call_writes;
    int call_read_completions;

    always @(posedge clk) begin
        if (!check_call_txmsg) begin
            call_writes = 0;
            call_read_completions = 0;
        end else begin
            if ((dut.pmbus_core_instance.state == pmbus_pkg::SLAVE_ACK_HIGH)
                && (dut.pmbus_core_instance.state_next == pmbus_pkg::SLAVE_TX_WAIT)
            ) begin
                if ((dut.pmbus_core_instance.process_call_txmsg_pre_pulse !== !expect_block_call)
                    || (dut.pmbus_core_instance.block_process_call_txmsg_pre_pulse !== expect_block_call)) begin
                    $fatal(1, "Incorrect process call pulse at read address ACK");
                end
                if ((dut.exec_write_pulse !== 1'b1) || (dut.exec_read_en !== 1'b1)) begin
                    $fatal(1, "Missing process call write or read at address ACK");
                end
                call_writes++;
            end else begin
                if ((dut.pmbus_core_instance.process_call_txmsg_pre_pulse !== 1'b0)
                    || (dut.pmbus_core_instance.block_process_call_txmsg_pre_pulse !== 1'b0)
                    || (dut.exec_write_pulse !== 1'b0)) begin
                    $fatal(1, "Unexpected process call pulse outside read address ACK");
                end
            end

            if (dut.pmbus_core_instance.txmsg_active) begin
                if ((dut.exec_read_en !== 1'b1) || (dut.pmbus_exec_instance.exec_read_process_call_active !== 1'b1)) begin
                    $fatal(1, "Exec lost process call during TX message");
                end
            end

            if (dut.exec_read_done_pulse !== dut.pmbus_core_instance.stop_pulse) begin
                $fatal(1, "Process call read completion must coincide with STOP");
            end
            if (dut.exec_read_done_pulse) begin
                call_read_completions++;
            end
        end
    end

    task automatic check_call_stop();
        check_call_txmsg = 0;
        if ((call_writes != 1) || (call_read_completions != 1)
            || (dut.pmbus_core_instance.txmsg_active !== 1'b0)
            || (dut.pmbus_exec_instance.exec_read_process_call_active !== 1'b0)) begin
            $fatal(1, "Expected one process call write, one read completion and idle TX after STOP");
        end
    endtask

    task automatic process_call(
        input logic [7:0] command,
        input logic [7:0] data_low,
        input logic [7:0] data_high,
        output logic [7:0] read_low,
        output logic [7:0] read_high
    ); begin
            begin_rxmsg(DEVICE_ADDR);
            write_byte_bus(command);
            write_byte_bus(data_low);
            write_byte_bus(data_high);
            expect_block_call = 0;
            check_call_txmsg = 1;
            begin_txmsg(DEVICE_ADDR);
            read_data_byte(1'b1, read_low);
            read_data_byte(pec_en, read_high);
            if (pec_en) begin
                check_read_pec();
            end
            bus_stop();
            check_call_stop();
        end
    endtask

    task automatic block_write_read_process_call(
        input logic [7:0] command,
        input int unsigned length
    ); begin
            begin_rxmsg(DEVICE_ADDR);
            write_byte_bus(command);
            write_byte_bus(length[7:0]);
            for (int unsigned index = 0; index < length; index = index + 1) begin
                write_byte_bus(stimulus[index]);
            end
            expect_block_call = 1;
            check_call_txmsg = 1;
            begin_txmsg(DEVICE_ADDR);
            read_data_byte(1'b1, response[0]);
            response_length = response[0];
            if (response[0] !== length[7:0]) begin
                $fatal(1, "Block write read process call command 0x%02x returned length %0d, expected %0d", command, response[0], length);
            end
            for (int unsigned index = 0; index < length; index = index + 1) begin
                read_data_byte(pec_en || (index < length - 1), response[index + 1]);
            end
            if (pec_en) begin
                check_read_pec();
            end
            bus_stop();
            check_call_stop();
        end
    endtask

    task automatic ext_cmd_rxmsg(input logic [15:0] command); begin
            if ((command[15:8] != 8'hfe) && (command[15:8] != 8'hff)) begin
                $fatal(1, "Extended command first byte must be 0xFE or 0xFF: 0x%04x", command);
            end
            begin_rxmsg(DEVICE_ADDR);
            write_byte_bus(command[15:8]);
            write_byte_bus(command[7:0]);
        end
    endtask

    task automatic ext_write_byte(
        input logic [15:0] command,
        input logic [7:0] data
    ); begin
            ext_cmd_rxmsg(command);
            repeated_start_rxmsg(DEVICE_ADDR);
            write_byte_bus(data);
            if (pec_en) begin
                write_pec_byte();
            end
            bus_stop();
        end
    endtask

    task automatic ext_write_word(
        input logic [15:0] command,
        input logic [7:0] data_low,
        input logic [7:0] data_high
    ); begin
            ext_cmd_rxmsg(command);
            repeated_start_rxmsg(DEVICE_ADDR);
            write_byte_bus(data_low);
            write_byte_bus(data_high);
            if (pec_en) begin
                write_pec_byte();
            end
            bus_stop();
        end
    endtask

    task automatic ext_read_byte(
        input logic [15:0] command,
        output logic [7:0] data
    ); begin
            ext_cmd_rxmsg(command);
            begin_txmsg(DEVICE_ADDR);
            read_data_byte(pec_en, data);
            if (pec_en) begin
                check_read_pec();
            end
            bus_stop();
        end
    endtask

    task automatic ext_read_word(
        input logic [15:0] command,
        output logic [7:0] data_low,
        output logic [7:0] data_high
    ); begin
            ext_cmd_rxmsg(command);
            begin_txmsg(DEVICE_ADDR);
            read_data_byte(1'b1, data_low);
            read_data_byte(pec_en, data_high);
            if (pec_en) begin
                check_read_pec();
            end
            bus_stop();
        end
    endtask

    task automatic alert_response(
        output logic [7:0] addr_byte,
        output bit acknowledged
    ); begin
            bus_start();
            write_bus_byte({ALERT_RESPONSE_ADDR, 1'b1}, acknowledged);
            if (acknowledged) begin
                read_bus_byte(1'b0, addr_byte);
            end else begin
                addr_byte = 8'h00;
            end
            bus_stop();
        end
    endtask

    task automatic group_rxmsg(
        input logic [6:0] addr,
        input bit matching,
        input logic [7:0] command,
        input int unsigned payload_length,
        input bit bad_pec = 1'b0
    );
        bit acknowledged; begin
            bus_start();
            crc_reset();
            write_bus_byte({addr, 1'b0}, acknowledged);
            if (acknowledged !== matching) begin
                $fatal(1, "Group command addr 0x%02x acknowledge %0b, expected %0b", addr, acknowledged, matching);
            end
            if (!matching) begin
                return;
            end
            crc_add({addr, 1'b0});
            write_byte_bus(command);
            for (int unsigned index = 0; index < payload_length; index = index + 1) begin
                write_byte_bus(stimulus[index]);
            end
            if (pec_en) begin
                if (bad_pec) begin
                    write_bus_byte(xfer_crc ^ 8'h01, acknowledged);
                    if (!acknowledged) begin
                        $fatal(1, "Slave did not acknowledge bad write PEC 0x%02x", xfer_crc ^ 8'h01);
                    end
                end else begin
                    write_pec_byte();
                end
            end
        end
    endtask

    /* Identical padding bytes can hide repeated reads from the executing model. */
    int unsigned padding_consumed = 0;
    always @(posedge clk) begin
        if (dut.exec_read_data_consumed_pulse && dut.exec_read_data_overflow) begin
            padding_consumed <= padding_consumed + 1;
        end
    end

    task automatic probe_overrun_fill(
        input logic [7:0] command,
        input int unsigned data_length
    );
        logic [7:0] discarded;
        int unsigned initial_padding_count;
        logic [7:0] expected_pec; begin
            write_byte(command, 8'h5a);
            for (int unsigned index = 0; index < 8 * (data_length - 1); index = index + 1) begin
                read_byte(command, discarded);
            end
            begin_rxmsg(DEVICE_ADDR);
            write_byte_bus(command);
            initial_padding_count = padding_consumed;
            begin_txmsg(DEVICE_ADDR);
            for (int unsigned index = 0; index < data_length; index = index + 1) begin
                read_data_byte(1'b1, discarded);
            end
            if (pec_en) begin
                expected_pec = xfer_crc;
                read_bus_byte(1'b1, discarded);
                if (discarded !== expected_pec) begin
                    $fatal(1, "Overrun probe PEC is 0x%02x, expected 0x%02x", discarded, expected_pec);
                end
            end
            for (int index = 0; index < 3; index++) begin
                read_bus_byte(index < 2, discarded);
                if (discarded !== 8'h00) begin
                    $fatal(1, "Overrun fill byte is 0x%02x, expected 0x00", discarded);
                end
            end
            if (padding_consumed - initial_padding_count != 3) begin
                $fatal(1, "Expected 3 padding consumptions, got %0d", padding_consumed - initial_padding_count);
            end
            if (data_cnt_err_n !== 1'b1) begin
                $fatal(1, "BYTECNT_ERR asserted before STOP");
            end
            bus_stop();
            wait_write_commit();
            if (data_cnt_err_n !== 1'b0) begin
                $fatal(1, "BYTECNT_ERR did not latch after overrun of %0d data bytes", data_length);
            end
            if (pec_err_n !== 1'b1) begin
                $fatal(1, "Overrun unexpectedly asserted PEC_ERR");
            end
        end
    endtask

    task automatic check_no_err_flag(); begin
            wait_write_commit();
            if (pec_err_n !== 1'b1) begin
                $fatal(1, "PEC_ERR was pulled low unexpectedly");
            end
            if (data_cnt_err_n !== 1'b1) begin
                $fatal(1, "BYTECNT_ERR was pulled low unexpectedly");
            end
        end
    endtask

    task automatic check_storage_byte(
        input logic [7:0] command,
        input int unsigned index,
        input logic [7:0] expected
    );
        logic [16:0] addr;
        logic [7:0] actual; begin
            addr = {1'b0, command, 8'h00} + index[16:0];
            actual = dut.pmbus_exec_instance.cmd_mem_instance.cmd_mem[addr[15:0]];
            if (actual !== expected) begin
                $fatal(1, "Command 0x%02x storage [%0d] is 0x%02x, expected 0x%02x", command, index, actual, expected);
            end
        end
    endtask

    task automatic check_extcmd_storage_byte(
        input logic [15:0] command,
        input int unsigned index,
        input logic [7:0] expected
    );
        logic [16:0] addr;
        logic [7:0] actual; begin
            addr = {command, 1'b0} + index[16:0];
            actual = dut.pmbus_exec_instance.extcmd_mem_instance.extcmd_mem[addr];
            if (actual !== expected) begin
                $fatal(1, "Extended command 0x%04x storage [%0d] is 0x%02x, expected 0x%02x", command, index, actual, expected);
            end
        end
    endtask

endmodule
