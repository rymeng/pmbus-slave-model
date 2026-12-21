/**
 * @file    block_read_without_pec_tb.sv
 * @author  Rainer Yutai Meng
 * @license GPL-3.0-or-later
 */

`timescale 1ns / 1ps

module block_read_without_pec_tb;

    localparam int unsigned WRITE_LENGTH = 255;
    localparam int unsigned FIRST_BLOCK_LENGTH = 3;
    localparam int unsigned LAST_BLOCK_LENGTH = 254;

    pmbus_master_model #(
        .PEC_EN (1'b0)
    ) master_model ();

    logic [7:0] pattern [0:255];
    logic [7:0] read_value;
    logic [7:0] read_low;
    logic [7:0] read_high;

    task automatic check_block_data(
        input logic [7:0] command,
        input int unsigned length
    ); begin
            for (int unsigned index = 0; index < length; index = index + 1) begin
                if (master_model.response[index + 1] !== pattern[index]) begin
                    $fatal(1, "Command 0x%02x block length %0d byte %0d is 0x%02x, expected 0x%02x", command, length, index, master_model.response[index + 1], pattern[index]);
                end
            end
        end
    endtask

    initial begin
        master_model.configure_sweep(255);
        master_model.reset_dut();
        for (int command = 0; command <= int'(master_model.sweep_last); command = command + int'(master_model.sweep_step)) begin
            for (int index = 0; index < WRITE_LENGTH; index = index + 1) begin
                pattern[index] = 8'($urandom);
                master_model.stimulus[index] = pattern[index];
            end
            master_model.block_write(command[7:0], WRITE_LENGTH);
            master_model.wait_write_commit();

            for (int read_number = 0; read_number < 8; read_number = read_number + 1) begin
                master_model.read_byte(command[7:0], read_value);
                if (read_value !== pattern[0]) begin
                    $fatal(1, "Command 0x%02x read #%0d returned 0x%02x, expected 0x%02x", command, read_number + 1, read_value, pattern[0]);
                end
            end

            for (int read_number = 0; read_number < 8; read_number = read_number + 1) begin
                master_model.read_word(command[7:0], read_low, read_high);
                if ((read_low !== pattern[0]) || (read_high !== pattern[1])) begin
                    $fatal(1, "Command 0x%02x read #%0d returned 0x%02x%02x, expected 0x%02x%02x", command, read_number + 9, read_high, read_low, pattern[1], pattern[0]);
                end
            end

            for (int length = FIRST_BLOCK_LENGTH; length <= LAST_BLOCK_LENGTH; length = length + 1) begin
                master_model.block_read(command[7:0], length);
                check_block_data(command[7:0], length);
            end

            master_model.block_read(command[7:0], 255);
            check_block_data(command[7:0], 255);
            for (int read_number = 270; read_number <= 277; read_number = read_number + 1) begin
                master_model.read_byte(command[7:0], read_value);
                if (read_value !== pattern[0]) begin
                    $fatal(1, "Command 0x%02x read #%0d returned 0x%02x, expected 0x%02x", command, read_number, read_value, pattern[0]);
                end
            end
            master_model.read_word(command[7:0], read_low, read_high);
            if ((read_low !== pattern[0]) || (read_high !== pattern[1])) begin
                $fatal(1, "Command 0x%02x read #278 returned 0x%02x%02x, expected 0x%02x%02x", command, read_high, read_low, pattern[1], pattern[0]);
            end
        end
        master_model.check_no_err_flag();
        $display("block_read_without_pec passed: commands 0x00..0x%02x, 3/4/254/255 byte block reads per command", master_model.sweep_last);
        $finish;
    end

endmodule
