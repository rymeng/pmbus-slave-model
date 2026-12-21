/**
 * @file    ext_write_byte_without_pec_tb.sv
 * @author  Rainer Yutai Meng
 * @license GPL-3.0-or-later
 */

`timescale 1ns / 1ps

module ext_write_byte_without_pec_tb;

    pmbus_master_model #(
        .PEC_EN    (1'b0),
        .EXTCMD_EN (1'b1)
    ) master_model ();

    logic [7:0] read_value;
    logic [7:0] written_data;

    initial begin
        master_model.configure_sweep(255);
        master_model.reset_dut();
        for (int command = 0; command <= int'(master_model.sweep_last); command = command + int'(master_model.sweep_step)) begin
            written_data = 8'($urandom);
            master_model.ext_write_byte({8'hfe, command[7:0]}, written_data);
            master_model.ext_read_byte({8'hfe, command[7:0]}, read_value);
            if (read_value !== written_data) begin
                $fatal(1, "Extended command 0xFE%02x write 0x%02x read back 0x%02x", command, written_data, read_value);
            end
            master_model.check_extcmd_storage_byte({8'hfe, command[7:0]}, 0, written_data);
        end
        master_model.check_no_err_flag();
        $display("ext_write_byte_without_pec passed: extended commands 0xFE00..0xFE%02x, step %0d", master_model.sweep_last, master_model.sweep_step);
        $finish;
    end

endmodule
