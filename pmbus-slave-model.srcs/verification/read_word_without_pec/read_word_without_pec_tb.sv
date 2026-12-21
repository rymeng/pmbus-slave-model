/**
 * @file    read_word_without_pec_tb.sv
 * @author  Rainer Yutai Meng
 * @license GPL-3.0-or-later
 */

`timescale 1ns / 1ps

module read_word_without_pec_tb;

    pmbus_master_model #(
        .PEC_EN (1'b0)
    ) master_model ();

    logic [7:0] written_low;
    logic [7:0] written_high;
    logic [7:0] read_value;
    logic [7:0] read_low;
    logic [7:0] read_high;

    initial begin
        master_model.configure_sweep(255);
        master_model.reset_dut();
        for (int command = 0; command <= int'(master_model.sweep_last); command = command + int'(master_model.sweep_step)) begin
            written_low = 8'($urandom);
            written_high = 8'($urandom);
            master_model.write_word(command[7:0], written_low, written_high);
            for (int read_number = 0; read_number < 8; read_number = read_number + 1) begin
                master_model.read_byte(command[7:0], read_value);
                if (read_value !== written_low) begin
                    $fatal(1, "Command 0x%02x read #%0d returned 0x%02x, expected 0x%02x", command, read_number + 1, read_value, written_low);
                end
            end
            for (int read_number = 9; read_number <= 16; read_number = read_number + 1) begin
                master_model.read_word(command[7:0], read_low, read_high);
                if ((read_low !== written_low) || (read_high !== written_high)) begin
                    $fatal(1, "Command 0x%02x read #%0d returned 0x%02x%02x, expected 0x%02x%02x", command, read_number, read_high, read_low, written_high, written_low);
                end
            end
        end
        master_model.check_no_err_flag();
        if ($test$plusargs("PMBUS_GENERIC_EDGE")) begin
            master_model.probe_overrun_fill(8'h00, 2);
        end
        $display("read_word_without_pec passed: command 0x00..0x%02x", master_model.sweep_last);
        $finish;
    end

endmodule
