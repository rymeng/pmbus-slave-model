/**
 * @file    write_byte_without_pec_tb.sv
 * @author  Rainer Yutai Meng
 * @license GPL-3.0-or-later
 */

`timescale 1ns / 1ps

module write_byte_without_pec_tb;

    pmbus_master_model #(
        .PEC_EN (1'b0)
    ) master_model ();

    logic [7:0] written_data;
    logic [7:0] read_value;

    initial begin
        master_model.configure_sweep(255);
        master_model.reset_dut();
        for (int command = 0; command <= int'(master_model.sweep_last); command = command + int'(master_model.sweep_step)) begin
            written_data = 8'($urandom);
            master_model.write_byte(command[7:0], written_data);
            for (int read_number = 0; read_number < 2; read_number = read_number + 1) begin
                master_model.read_byte(command[7:0], read_value);
                if (read_value !== written_data) begin
                    $fatal(1, "Command 0x%02x write 0x%02x, read #%0d returned 0x%02x, expected 0x%02x", command[7:0], written_data, read_number + 1, read_value, written_data);
                end
            end
            master_model.check_storage_byte(command[7:0], 0, written_data);
        end
        master_model.check_no_err_flag();
        $display("write_byte_without_pec passed: command 0x00..0x%02x", master_model.sweep_last);
        $finish;
    end

endmodule
