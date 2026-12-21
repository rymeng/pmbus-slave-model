/**
 * @file    ext_read_word_without_pec_tb.sv
 * @author  Rainer Yutai Meng
 * @license GPL-3.0-or-later
 */

`timescale 1ns / 1ps

module ext_read_word_without_pec_tb;

    pmbus_master_model #(
        .PEC_EN    (1'b0),
        .EXTCMD_EN (1'b1)
    ) master_model ();

    logic [7:0] written_low;
    logic [7:0] written_high;
    logic [7:0] read_value;
    logic [7:0] read_low;
    logic [7:0] read_high;
    logic [15:0] command_code;

    initial begin
        master_model.configure_sweep(255);
        master_model.reset_dut();
        for (int command = 0; command <= int'(master_model.sweep_last); command = command + int'(master_model.sweep_step)) begin
            command_code = {8'hfe, command[7:0]};
            written_low = 8'($urandom);
            written_high = 8'($urandom);
            master_model.ext_write_word(command_code, written_low, written_high);
            for (int read_number = 0; read_number < 8; read_number = read_number + 1) begin
                master_model.ext_read_byte(command_code, read_value);
                if (read_value !== written_low) begin
                    $fatal(1, "Extended command 0xFE%02x read #%0d returned 0x%02x, expected 0x%02x", command, read_number + 1, read_value, written_low);
                end
            end
            for (int read_number = 9; read_number <= 16; read_number = read_number + 1) begin
                master_model.ext_read_word(command_code, read_low, read_high);
                if ((read_low !== written_low) || (read_high !== written_high)) begin
                    $fatal(1, "Extended command 0xFE%02x read #%0d returned 0x%02x 0x%02x, expected 0x%02x 0x%02x", command, read_number, read_low, read_high, written_low, written_high);
                end
            end
            for (int read_number = 17; read_number <= 24; read_number = read_number + 1) begin
                master_model.ext_read_byte(command_code, read_value);
                if (read_value !== written_low) begin
                    $fatal(1, "Extended command 0xFE%02x read #%0d returned 0x%02x, expected 0x%02x", command, read_number, read_value, written_low);
                end
            end
            master_model.ext_read_word(command_code, read_low, read_high);
            if ((read_low !== written_low) || (read_high !== written_high)) begin
                $fatal(1, "Extended command 0xFE%02x read #25 returned 0x%02x 0x%02x, expected 0x%02x 0x%02x", command, read_low, read_high, written_low, written_high);
            end
        end
        master_model.check_no_err_flag();
        $display("ext_read_word_without_pec passed: extended commands 0xFE00..0xFE%02x", master_model.sweep_last);
        $finish;
    end

endmodule
