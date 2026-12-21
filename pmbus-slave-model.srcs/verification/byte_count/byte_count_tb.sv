/**
 * @file    byte_count_tb.sv
 * @author  Rainer Yutai Meng
 * @license GPL-3.0-or-later
 */

`timescale 1ns / 1ps

module byte_count_tb;

    pmbus_master_model m ();
    localparam logic [6:0] ADDR = 7'h5a;
    localparam logic [7:0] CMD = 8'h42;
    localparam logic [15:0] EXT = 16'hfe42;

    task automatic reset_bus(input bit ext_mode);
        m.extcmd = ext_mode;
        m.reset_dut();
        m.check_no_err_flag();
    endtask

    /* Check message activation at the address ACK boundary */
    bit checking_abort;

    always @(posedge m.clk) begin
        if (checking_abort && m.dut.exec_write_pulse) begin
            $fatal(1, "Write committed before address ACK");
        end
    end

    /* Check RX storage at ACK entry and defer message activation */
    always @(posedge m.clk) begin
        if ((m.dut.pmbus_core_instance.state == pmbus_pkg::SLAVE_RX_HIGH)
            && (m.dut.pmbus_core_instance.state_next == pmbus_pkg::SLAVE_ACK_LOW)
        ) begin
            if (m.dut.pmbus_core_instance.addr_active) begin
                #1ps;
                if (m.dut.pmbus_core_instance.rxmsg_active || m.dut.pmbus_core_instance.txmsg_active) begin
                    $fatal(1, "Message activated before address ACK completed");
                end
            end else if (!m.dut.pmbus_core_instance.cmd_received) begin
                #1ps;
                if (!m.dut.pmbus_core_instance.cmd_received
                    || (m.dut.pmbus_core_instance.cmd_byte !== m.dut.pmbus_core_instance.rx_byte_shift)
                ) begin
                    $fatal(1, "Command missing at ACK entry");
                end
            end else if (m.extcmd && !m.dut.pmbus_core_instance.extcmd_received) begin
                #1ps;
                if (!m.dut.pmbus_core_instance.extcmd_received
                    || (m.dut.pmbus_core_instance.extcmd_byte[7:0] !== m.dut.pmbus_core_instance.rx_byte_shift)
                ) begin
                    $fatal(1, "Extended command missing at ACK entry");
                end
            end else if (m.dut.pmbus_core_instance.rxmsg_payload_cnt < 9'd256) begin
                logic [8:0] idx;
                idx = m.dut.pmbus_core_instance.rxmsg_payload_cnt;
                #1ps;
                if ((m.dut.pmbus_core_instance.rxmsg_payload_cnt !== idx + 9'd1)
                    || (m.dut.pmbus_core_instance.rxmsg_payload_bytes[idx[7:0]] !== m.dut.pmbus_core_instance.rx_byte_shift)
                ) begin
                    $fatal(1, "Payload byte %0d missing at ACK entry", idx);
                end
            end
        end
    end

    task automatic drive_address_to_bit0(input logic [7:0] address);
        m.bus_start();
        for (int i = 7; i >= 0; i--) begin
            m.master_scl_low = 1;
            if (address[i] == 1'b0) begin
                m.master_sda_low = 1'b1;
            end else begin
                m.master_sda_low = 1'b0;
            end
            #(m.PHASE_NS);
            m.release_scl();
            #(m.PHASE_NS);
        end
    endtask

    task automatic check_aborted_address(input bit read_bit);
        bit ack;
        reset_bus(1);
        checking_abort = 1;
        m.ext_cmd_rxmsg(EXT);
        if (m.dut.pmbus_core_instance.rxmsg_active !== 1'b1) begin
            $fatal(1, "Write message inactive after address ACK");
        end
        drive_address_to_bit0({ADDR, read_bit});
        if ((m.dut.pmbus_core_instance.rxmsg_active !== 1'b0) ||
            (m.dut.pmbus_core_instance.txmsg_active !== 1'b0)) begin
            $fatal(1, "Message active before address ACK");
        end
        if (read_bit) begin
            m.bus_start();
            m.write_bus_byte({7'h10, 1'b1}, ack);
            if (ack) begin
                $fatal(1, "Foreign address ACK after repeated START");
            end
            m.bus_stop();
        end else begin
            m.master_sda_low = 0;
            #(m.PHASE_NS);
        end
        m.check_no_err_flag();
        checking_abort = 0;
    endtask

    /* Sample error sources before STOP clears the transfer */
    typedef enum logic [2:0] {
        CNT_OK = 3'b000,
        CNT_RX = 3'b100,
        CNT_TX = 3'b010,
        CNT_GROUP = 3'b001
    } cnt_source_t;

    logic [2:0] stop_sources;

    always @(posedge m.clk) begin
        if (m.dut.pmbus_core_instance.stop_pulse) begin
            stop_sources <= {m.dut.pmbus_core_instance.rxmsg_data_cnt_err,
                             m.dut.pmbus_core_instance.txmsg_data_cnt_err,
                             m.dut.pmbus_core_instance.groupcmd_data_cnt_err};
        end
    end

    task automatic finish_xfer(input cnt_source_t expected);
        bit expect_err;
        if (expected == CNT_OK) begin
            expect_err = 1'b0;
        end else begin
            expect_err = 1'b1;
        end
        if (m.data_cnt_err_n !== 1'b1) begin
            $fatal(1, "BYTECNT_ERR asserted before STOP");
        end
        m.bus_stop();
        m.wait_write_commit();
        if (stop_sources !== expected) begin
            $fatal(1, "Expected RX/TX/Group count errors %b, got %b", expected, stop_sources);
        end
        if ((m.data_cnt_err_n !== !expect_err) || (m.pec_err_n !== 1'b1)) begin
            $fatal(1, "Expected count error %b, got BYTECNT_ERR_N=%b PEC_ERR_N=%b",
                   expect_err, m.data_cnt_err_n, m.pec_err_n);
        end
    endtask

    task automatic start_cmd();
        m.begin_rxmsg(ADDR);
        m.write_byte_bus(CMD);
    endtask

    task automatic check_write(input bit ext_mode, input int length, input bit bad);
        reset_bus(ext_mode);
        if (ext_mode) begin
            m.ext_cmd_rxmsg(EXT);
            m.repeated_start_rxmsg(ADDR);
        end else begin
            start_cmd();
            m.write_byte_bus(8'd3);
        end
        for (int i = 0; i < length; i++) begin
            m.write_byte_bus(8'(i + 1));
        end
        if (m.pec_en) begin
            m.write_pec_byte();
        end
        if (bad) begin
            finish_xfer(CNT_RX);
        end else begin
            finish_xfer(CNT_OK);
        end
    endtask

    task automatic check_call(input bit block_mode, input bit bad_write);
        bit ack;
        logic [7:0] value;
        reset_bus(0);
        start_cmd();
        if (block_mode) begin
            if (bad_write) begin
                m.write_byte_bus(8'd4);
            end else begin
                m.write_byte_bus(8'd3);
            end
            m.write_byte_bus(8'h11);
        end
        m.write_byte_bus(8'h22);
        if (block_mode || !bad_write) begin
            m.write_byte_bus(8'h33);
        end
        if (bad_write) begin
            m.bus_start();
            m.write_bus_byte({ADDR, pmbus_pkg::MASTER_READ}, ack);
            if (ack) begin
                $fatal(1, "Malformed process call received address ACK");
            end
            if (m.dut.pmbus_core_instance.rxmsg_data_cnt_err_latched !== 1'b1) begin
                $fatal(1, "Missing RX count error after rejected process call");
            end
        end else begin
            m.begin_txmsg(ADDR);
            m.read_data_byte(0, value);
            if (block_mode && (value !== 8'd3)) begin
                $fatal(1, "Unexpected block length");
            end
        end
        if (bad_write) begin
            finish_xfer(CNT_RX);
        end else begin
            finish_xfer(CNT_TX);
        end
    endtask

    /* Check block length rejection before the address ACK */
    task automatic check_call_address(input logic [6:0] addr, input cnt_source_t expected);
        bit ack;
        reset_bus(0);
        start_cmd();
        m.write_byte_bus(8'd4);
        repeat (3) m.write_byte_bus(8'h33);
        drive_address_to_bit0({addr, pmbus_pkg::MASTER_READ});
        if ((m.dut.pmbus_core_instance.state !== pmbus_pkg::SLAVE_RX_HIGH)
            || (m.dut.pmbus_core_instance.slave_ack_bit !== pmbus_pkg::NACK)
            || (m.dut.pmbus_core_instance.rxmsg_data_cnt_err_latched !== (expected == CNT_RX))
        ) begin
            $fatal(1, "Incorrect block call rejection at address bit 0 for %h", addr);
        end
        m.bus_start();
        m.write_bus_byte({7'h10, pmbus_pkg::MASTER_READ}, ack);
        if (ack) begin
            $fatal(1, "Foreign address ACK after interrupted block call");
        end
        finish_xfer(expected);
    endtask

    task automatic check_short_read(input bit ext_mode, input bit block_mode);
        logic [7:0] value;
        logic [7:0] high_byte;
        bit ack;
        reset_bus(ext_mode);
        if (ext_mode) begin
            m.ext_write_word(EXT, 8'h55, 8'haa);
            repeat (8) m.ext_read_byte(EXT, value);
            m.ext_cmd_rxmsg(EXT);
        end else begin
            m.write_word(CMD, 8'h55, 8'haa);
            repeat (8) m.read_byte(CMD, value);
            if (block_mode) begin
                repeat (8) m.read_word(CMD, value, high_byte);
            end
            start_cmd();
        end
        m.begin_txmsg(ADDR);
        if (block_mode) begin
            m.read_data_byte(1, value);
            if (value !== 8'd3) begin
                $fatal(1, "Expected first block length 3");
            end
        end
        m.read_data_byte(0, value);
        if (!ext_mode && !block_mode) begin
            m.bus_start();
            m.write_bus_byte({7'h10, 1'b1}, ack);
            if (ack) begin
                $fatal(1, "Unexpected foreign address ACK");
            end
        end
        finish_xfer(CNT_TX);
        m.quick_command(ADDR, 1);
        if (m.data_cnt_err_n !== 1'b0) begin
            $fatal(1, "Count error did not persist until reset");
        end
    endtask

    /* Stop during D7 before the master ACK slot */
    task automatic check_stop_during_tx();
        reset_bus(0);
        m.send_byte(8'hff);
        m.begin_txmsg(ADDR);
        #(m.PHASE_NS);
        if ((m.dut.pmbus_core_instance.txmsg_data_cnt_err !== 1'b0)
            || (m.dut.pmbus_core_instance.txmsg_payload_byte0_loaded !== 1'b1)
        ) begin
            $fatal(1, "Expected a pending byte without a count error before STOP");
        end
        finish_xfer(CNT_TX);
    endtask

    /* Reject an incomplete block in a group command */
    task automatic check_group_count();
        reset_bus(0);
        m.stimulus[0] = 8'd3;
        m.stimulus[1] = 8'h11;
        m.stimulus[2] = 8'h22;
        m.group_rxmsg(ADDR, 1'b1, CMD, 3);
        m.group_rxmsg(7'h10, 1'b0, CMD, 0);
        finish_xfer(CNT_GROUP);
    endtask

    task automatic check_padding();
        logic [7:0] value;
        reset_bus(0);
        m.send_byte(8'h5a);
        m.begin_txmsg(ADDR);
        m.read_data_byte(1, value);
        if (m.pec_en) begin
            m.read_bus_byte(1, value);
        end
        #300;
        if (m.dut.pmbus_core_instance.txmsg_data_cnt_err !== 1'b0) begin
            $fatal(1, "Padding counted before bit 0");
        end
        m.read_bus_byte(0, value);
        if (m.dut.pmbus_core_instance.txmsg_data_cnt_err !== 1'b1) begin
            $fatal(1, "Missing overrun after padding byte");
        end
        finish_xfer(CNT_TX);
    endtask

    task automatic check_bad_pec_and_count();
        bit ack;
        reset_bus(0);
        start_cmd();
        m.write_byte_bus(8'd4);
        repeat (3) m.write_byte_bus(8'h33);
        m.write_bus_byte(m.xfer_crc ^ 8'h01, ack);
        m.check_no_err_flag();
        m.bus_stop();
        m.wait_write_commit();
        if (!ack || (m.data_cnt_err_n !== 1'b0) || (m.pec_err_n !== 1'b0)) begin
            $fatal(1, "Expected both count and PEC errors");
        end
    endtask

    initial begin
        #100;
        for (int mode = 0; mode < 2; mode++) begin
            m.pec_en = mode[0];
            check_aborted_address(0);
            check_aborted_address(1);
            check_stop_during_tx();
            check_group_count();
            check_padding();
            check_write(0, 1, 0);
            check_write(0, 2, 1);
            check_write(0, 4, 1);
            check_write(1, 0, 1);
            check_write(1, 3, 1);
            check_call(0, 1);
            check_call(1, 1);
            check_call_address(ADDR, CNT_RX);
            check_call_address(7'h10, CNT_OK);
            m.addr_mask = ADDR ^ pmbus_pkg::ALERT_RESP_ADDR;
            check_call_address(pmbus_pkg::ALERT_RESP_ADDR, CNT_OK);
            m.addr_mask = 7'h00;
            check_call(0, 0);
            check_call(1, 0);
            check_short_read(0, 0);
            check_short_read(0, 1);
            check_short_read(1, 0);
        end
        check_bad_pec_and_count();
        $display("byte_count passed");
        $finish;
    end

    initial begin
        #50_000_000;
        $fatal(1, "Byte count timeout");
    end

endmodule
