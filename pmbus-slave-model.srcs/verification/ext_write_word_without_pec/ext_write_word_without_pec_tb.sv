/**
 * @file    ext_write_word_without_pec_tb.sv
 * @author  Rainer Yutai Meng
 * @license GPL-3.0-or-later
 */

`timescale 1ns / 1ps

module ext_write_word_without_pec_tb;

    pmbus_master_model #(
        .PEC_EN    (1'b0),
        .EXTCMD_EN (1'b1)
    ) master_model ();

    logic [7:0] write_low;
    logic [7:0] write_high;
    logic [7:0] read_value;
    logic [7:0] read_low;
    logic [7:0] read_high;
    logic [15:0] representative_commands [0:3];

    initial begin
        representative_commands[0] = 16'hfe00;
        representative_commands[1] = 16'hfe55;
        representative_commands[2] = 16'hfeaa;
        representative_commands[3] = 16'hfeff;

        master_model.configure_sweep(255);

        master_model.reset_dut();
        for (int command = 0; command <= int'(master_model.sweep_last); command = command + int'(master_model.sweep_step)) begin
            write_low = 8'($urandom);
            write_high = 8'($urandom);
            master_model.ext_write_word({8'hfe, command[7:0]}, write_low, write_high);
            master_model.check_extcmd_storage_byte({8'hfe, command[7:0]}, 0, write_low);
            master_model.check_extcmd_storage_byte({8'hfe, command[7:0]}, 1, write_high);
            master_model.ext_read_byte({8'hfe, command[7:0]}, read_value);
            if (read_value !== write_low) begin
                $fatal(1, "Extended command 0xFE%02x write (0x%02x,0x%02x) read #1 returned 0x%02x", command, write_low, write_high, read_value);
            end
        end

        for (int index = 0; index < 4; index = index + 1) begin
            master_model.reset_dut();
            write_low = 8'($urandom);
            write_high = 8'($urandom);
            master_model.ext_write_word(representative_commands[index], write_low, write_high);

            for (int read_index = 0; read_index < 8; read_index = read_index + 1) begin
                master_model.ext_read_byte(representative_commands[index], read_value);
                if (read_value !== write_low) begin
                    $fatal(1, "Extended command 0xFE%02x read #%0d returned 0x%02x, expected 0x%02x", representative_commands[index], read_index + 1, read_value, write_low);
                end
            end

            master_model.ext_read_word(representative_commands[index], read_low, read_high);
            if ((read_low !== write_low) || (read_high !== write_high)) begin
                $fatal(1, "Extended command 0xFE%02x read #9 returned 0x%02x 0x%02x, expected 0x%02x 0x%02x", representative_commands[index], read_low, read_high, write_low, write_high);
            end

            master_model.ext_read_word(representative_commands[index], read_low, read_high);
            if ((read_low !== write_low) || (read_high !== write_high)) begin
                $fatal(1, "Extended command 0xFE%02x read #10 returned 0x%02x 0x%02x, expected 0x%02x 0x%02x", representative_commands[index], read_low, read_high, write_low, write_high);
            end
        end

        master_model.check_no_err_flag();
        $display("ext_write_word_without_pec passed: main sweep 0xFE00..0xFE%02x, step %0d, read order checked on 4 representative command codes", master_model.sweep_last, master_model.sweep_step);
        $finish;
    end

endmodule
