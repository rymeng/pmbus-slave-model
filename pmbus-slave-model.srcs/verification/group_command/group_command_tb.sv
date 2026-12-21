/**
 * @file    group_command_tb.sv
 * @author  Rainer Yutai Meng
 * @license GPL-3.0-or-later
 */

`timescale 1ns / 1ps

module group_command_tb;

    localparam logic [6:0] FOREIGN_ADDR = 7'h5b;

    pmbus_master_model #(
        .PEC_EN (1'b0)
    ) master_model ();

    logic [7:0] expected_byte [0:3];
    logic [7:0] expected_low [0:3];
    logic [7:0] expected_high [0:3];
    logic [7:0] expected_block [0:3][0:2];
    logic [7:0] group_command [0:3];
    logic [7:0] read_value;
    logic [7:0] matching_command [0:1];
    logic [7:0] matching_data [0:1];
    logic [7:0] foreign_command [0:1];
    logic [7:0] foreign_data [0:1];

    task automatic group_single_byte(input logic [7:0] first_command); begin
            for (int group = 0; group < 4; group = group + 1) begin
                group_command[group] = first_command + group[7:0];
                expected_byte[group] = 8'($urandom);
                master_model.stimulus[0] = expected_byte[group];
                master_model.group_rxmsg(7'(7'h58 + group), group == 0, group_command[group], 1);
            end
            master_model.bus_stop();
            master_model.wait_write_commit();
            master_model.check_storage_byte(group_command[0], 0, expected_byte[0]);
        end
    endtask

    task automatic group_two_bytes(input logic [7:0] first_command); begin
            for (int group = 0; group < 4; group = group + 1) begin
                group_command[group] = first_command + group[7:0];
                expected_low[group] = 8'($urandom);
                expected_high[group] = 8'($urandom);
                master_model.stimulus[0] = expected_low[group];
                master_model.stimulus[1] = expected_high[group];
                master_model.group_rxmsg(7'(7'h58 + group), group == 0, group_command[group], 2);
            end
            master_model.bus_stop();
            master_model.wait_write_commit();
            master_model.check_storage_byte(group_command[0], 0, expected_low[0]);
            master_model.check_storage_byte(group_command[0], 1, expected_high[0]);
        end
    endtask

    task automatic group_block_form(input logic [7:0] first_command); begin
            for (int group = 0; group < 4; group = group + 1) begin
                group_command[group] = first_command + group[7:0];
                master_model.stimulus[0] = 8'h03;
                for (int index = 0; index < 3; index = index + 1) begin
                    expected_block[group][index] = 8'($urandom);
                    master_model.stimulus[index + 1] = expected_block[group][index];
                end
                master_model.group_rxmsg(7'(7'h58 + group), group == 0, group_command[group], 4);
            end
            master_model.bus_stop();
            master_model.wait_write_commit();
            for (int index = 0; index < 3; index = index + 1) begin
                master_model.check_storage_byte(group_command[0], index, expected_block[0][index]);
            end
        end
    endtask

    initial begin
        master_model.configure_sweep(255);
        master_model.addr_mask = 7'h03;

        // Four matching addresses (masked), no PEC: only the first write message commits.
        master_model.reset_dut();
        for (int command = 0; command <= int'(master_model.sweep_last); command = command + int'(master_model.sweep_step)) begin
            group_single_byte(command[7:0]);
            master_model.read_byte(group_command[0], read_value);
            if (read_value !== expected_byte[0]) begin
                $fatal(1, "First Group command 0x%02x returned 0x%02x, expected 0x%02x", group_command[0], read_value, expected_byte[0]);
            end
        end

        // Two-byte write messages: first commits both bytes.
        master_model.reset_dut();
        for (int command = 0; command <= int'(master_model.sweep_last); command = command + int'(master_model.sweep_step)) begin
            group_two_bytes(command[7:0]);
        end

        // Block-form write messages: first commits the payload.
        master_model.reset_dut();
        for (int command = 0; command <= int'(master_model.sweep_last); command = command + int'(master_model.sweep_step)) begin
            group_block_form(command[7:0]);
        end

        // Interleaved matching/foreign write messages and duplicate matching addresses.
        master_model.addr_mask = 7'h00;
        master_model.reset_dut();
        master_model.write_byte(8'h9b, 8'h11);
        master_model.stimulus[0] = 8'haa;
        master_model.group_rxmsg(7'h5a, 1'b1, 8'h9c, 0);
        master_model.stimulus[0] = 8'haa;
        master_model.group_rxmsg(7'h5a, 1'b0, 8'h9b, 1);
        master_model.group_rxmsg(FOREIGN_ADDR, 1'b0, 8'h00, 0);
        master_model.bus_stop();
        master_model.wait_write_commit();
        master_model.check_storage_byte(8'h9b, 0, 8'h11);
        master_model.receive_byte(read_value);
        if (read_value !== 8'h9c) begin
            $fatal(1, "Command-only Group write message returned 0x%02x as Receive Byte, expected 0x9c", read_value);
        end

        // PEC-only payload after CMD is still a command-only write message; a later matching write message is ignored.
        master_model.pec_en = 1'b1;
        master_model.reset_dut();
        master_model.group_rxmsg(7'h5a, 1'b1, 8'ha7, 0);
        master_model.stimulus[0] = 8'hbb;
        master_model.group_rxmsg(7'h5a, 1'b0, 8'ha8, 1);
        master_model.group_rxmsg(FOREIGN_ADDR, 1'b0, 8'h00, 0);
        master_model.bus_stop();
        master_model.wait_write_commit();
        master_model.receive_byte(read_value);
        if (read_value !== 8'ha7) begin
            $fatal(1, "PEC command-only Group write message returned 0x%02x, expected 0xa7", read_value);
        end
        master_model.pec_en = 1'b0;

        master_model.reset_dut();
        matching_command[0] = 8'h20;
        matching_command[1] = 8'h21;
        foreign_command[0] = 8'h10;
        foreign_command[1] = 8'h11;
        matching_data[0] = 8'($urandom);
        matching_data[1] = 8'($urandom);
        foreign_data[0] = 8'($urandom);
        foreign_data[1] = 8'($urandom);
        master_model.write_byte(foreign_command[0], foreign_data[0]);
        master_model.write_byte(foreign_command[1], foreign_data[1]);
        master_model.write_byte(matching_command[0], 8'hc0);
        master_model.write_byte(matching_command[1], 8'hc1);
        master_model.stimulus[0] = matching_data[0];
        master_model.group_rxmsg(7'h5a, 1'b1, matching_command[0], 1);
        master_model.group_rxmsg(FOREIGN_ADDR, 1'b0, foreign_command[0], 1);
        master_model.stimulus[0] = matching_data[1];
        master_model.group_rxmsg(7'h5a, 1'b0, matching_command[1], 1);
        master_model.group_rxmsg(FOREIGN_ADDR, 1'b0, foreign_command[1], 1);
        master_model.bus_stop();
        master_model.wait_write_commit();
        master_model.check_storage_byte(matching_command[0], 0, matching_data[0]);
        master_model.check_storage_byte(matching_command[1], 0, 8'hc1);
        master_model.check_storage_byte(foreign_command[0], 0, foreign_data[0]);
        master_model.check_storage_byte(foreign_command[1], 0, foreign_data[1]);

        // PEC mode: four matching addresses, first commits.
        master_model.pec_en = 1'b1;
        master_model.addr_mask = 7'h03;
        master_model.reset_dut();
        for (int command = 0; command <= int'(master_model.sweep_last); command = command + int'(master_model.sweep_step)) begin
            group_single_byte(command[7:0]);
        end
        master_model.pec_en = 1'b0;

        // All above are valid transfers with no protocol errors.
        master_model.check_no_err_flag();

        // Duplicate matching address (no PEC): the first matching write message wins.
        master_model.addr_mask = 7'h00;
        master_model.reset_dut();
        master_model.write_byte(8'h40, 8'h11);
        master_model.write_byte(8'h41, 8'h22);
        master_model.stimulus[0] = 8'ha5;
        master_model.group_rxmsg(7'h5a, 1'b1, 8'h40, 1);
        master_model.stimulus[0] = 8'h5a;
        master_model.group_rxmsg(7'h5a, 1'b0, 8'h41, 1);
        master_model.bus_stop();
        master_model.wait_write_commit();
        master_model.check_storage_byte(8'h40, 0, 8'ha5);
        master_model.check_storage_byte(8'h41, 0, 8'h22);

        // The first matching write message has a byte-count error; a later valid matching write message is ignored.
        master_model.reset_dut();
        master_model.write_byte(8'h42, 8'h12);
        master_model.write_byte(8'h43, 8'h34);
        master_model.stimulus[0] = 8'd3;
        master_model.stimulus[1] = 8'h56;
        master_model.stimulus[2] = 8'h78;
        master_model.group_rxmsg(7'h5a, 1'b1, 8'h42, 3);
        master_model.stimulus[0] = 8'hc7;
        master_model.group_rxmsg(7'h5a, 1'b0, 8'h43, 1);
        master_model.bus_stop();
        master_model.wait_write_commit();
        master_model.check_storage_byte(8'h42, 0, 8'h12);
        master_model.check_storage_byte(8'h43, 0, 8'h34);
        if (master_model.data_cnt_err_n !== 1'b0) begin
            $fatal(1, "BYTECNT_ERR was not asserted for the first invalid matching write message");
        end

        // PEC mode: a matching write message followed by a foreign write message still commits.
        master_model.pec_en = 1'b1;
        master_model.reset_dut();
        master_model.write_byte(8'h44, 8'h00);
        master_model.stimulus[0] = 8'ha4;
        master_model.group_rxmsg(7'h5a, 1'b1, 8'h44, 1);
        master_model.group_rxmsg(FOREIGN_ADDR, 1'b0, 8'h10, 1);
        master_model.bus_stop();
        master_model.wait_write_commit();
        master_model.check_storage_byte(8'h44, 0, 8'ha4);

        // PEC error in the first matching write message: PEC_ERR, later matching write message is ignored.
        master_model.reset_dut();
        master_model.write_byte(8'h45, 8'h00);
        master_model.write_byte(8'h46, 8'h00);
        master_model.stimulus[0] = 8'hb1;
        master_model.group_rxmsg(7'h5a, 1'b1, 8'h45, 1, 1'b1);
        master_model.stimulus[0] = 8'hb2;
        master_model.group_rxmsg(7'h5a, 1'b0, 8'h46, 1);
        master_model.bus_stop();
        master_model.wait_write_commit();
        master_model.check_storage_byte(8'h45, 0, 8'h00);
        master_model.check_storage_byte(8'h46, 0, 8'h00);
        if (master_model.pec_err_n !== 1'b0) begin
            $fatal(1, "PEC_ERR was not asserted for a bad PEC in an earlier matching write message");
        end
        master_model.pec_en = 1'b0;

        $display("group_command passed: first matching write message wins, later duplicate write messages are ignored, PEC/ByteCount errors flagged");
        $finish;
    end

endmodule
