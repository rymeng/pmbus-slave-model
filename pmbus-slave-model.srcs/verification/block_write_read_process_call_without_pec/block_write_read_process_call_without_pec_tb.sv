/**
 * @file    block_write_read_process_call_without_pec_tb.sv
 * @author  Rainer Yutai Meng
 * @license GPL-3.0-or-later
 */

`timescale 1ns / 1ps

module block_write_read_process_call_without_pec_tb;

    pmbus_master_model #(
        .PEC_EN (1'b0)
    ) master_model ();

    int unsigned test_lengths [0:3];
    int unsigned test_length;
    int unsigned length_index;
    int unsigned data_index;
    logic [7:0] read_value;

    initial begin
        test_lengths[0] = 3;
        test_lengths[1] = 4;
        test_lengths[2] = 254;
        test_lengths[3] = 255;
        master_model.configure_sweep(255);
        master_model.reset_dut();
        for (int command = 0; command <= int'(master_model.sweep_last); command = command + int'(master_model.sweep_step)) begin
            for (length_index = 0; length_index < 4; length_index = length_index + 1) begin
                test_length = test_lengths[length_index];
                for (data_index = 0; data_index < test_length; data_index = data_index + 1) begin
                    master_model.stimulus[data_index] = 8'($urandom);
                end
                master_model.block_write_read_process_call(command[7:0], test_length);
                master_model.wait_write_commit();
                if (master_model.response_length != test_length) begin
                    $fatal(1, "Command 0x%02x LEN=%0d returned length %0d", command, test_length, master_model.response_length);
                end
                for (data_index = 0; data_index < test_length; data_index = data_index + 1) begin
                    if (master_model.response[1 + data_index] !== master_model.stimulus[data_index]) begin
                        $fatal(1, "Command 0x%02x LEN=%0d byte %0d returned 0x%02x, expected 0x%02x", command, test_length, data_index, master_model.response[1 + data_index], master_model.stimulus[data_index]);
                    end
                    master_model.check_storage_byte(command[7:0], data_index, master_model.stimulus[data_index]);
                end
                master_model.read_byte(command[7:0], read_value);
                if (read_value !== master_model.stimulus[0]) begin
                    $fatal(1, "Command 0x%02x LEN=%0d read #1 after process call returned 0x%02x, expected 0x%02x", command, test_length, read_value, master_model.stimulus[0]);
                end
            end
        end
        master_model.check_no_err_flag();
        $display("block_write_read_process_call_without_pec passed: commands 0x00..0x%02x", master_model.sweep_last);
        $finish;
    end

endmodule
