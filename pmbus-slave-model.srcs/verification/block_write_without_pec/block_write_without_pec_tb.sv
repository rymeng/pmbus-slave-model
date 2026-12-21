/**
 * @file    block_write_without_pec_tb.sv
 * @author  Rainer Yutai Meng
 * @license GPL-3.0-or-later
 */

`timescale 1ns / 1ps

module block_write_without_pec_tb;

    pmbus_master_model #(
        .PEC_EN    (1'b0),
        .EXTCMD_EN (1'b0)
    ) master_model ();

    logic [7:0] read_value;

    task automatic exercise(
        input logic [7:0] command,
        input int unsigned length
    ); begin
            for (int index = 0; index < length; index = index + 1) begin
                master_model.stimulus[index] = 8'($urandom);
            end
            master_model.block_write(command, length);
            master_model.wait_write_commit();
            for (int index = 0; index < length; index = index + 1) begin
                master_model.check_storage_byte(command, index, master_model.stimulus[index]);
            end
            master_model.read_byte(command, read_value);
            if (read_value !== master_model.stimulus[0]) begin
                $fatal(1, "Command 0x%02x block write length %0d read #1 returned 0x%02x, expected 0x%02x", command, length, read_value, master_model.stimulus[0]);
            end
        end
    endtask

    initial begin
        master_model.configure_sweep(255);
        master_model.reset_dut();
        for (int command = 0; command <= int'(master_model.sweep_last); command = command + int'(master_model.sweep_step)) begin
            exercise(command[7:0], 3);
            exercise(command[7:0], 4);
            exercise(command[7:0], 254);
            exercise(command[7:0], 255);
        end
        master_model.check_no_err_flag();
        $display("block_write_without_pec passed: commands 0x00..0x%02x, step %0d, 3/4/254/255 byte block writes per command", master_model.sweep_last, master_model.sweep_step);
        $finish;
    end

endmodule
