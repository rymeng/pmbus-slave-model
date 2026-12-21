/**
 * @file    process_call_with_pec_tb.sv
 * @author  Rainer Yutai Meng
 * @license GPL-3.0-or-later
 */

`timescale 1ns / 1ps

module process_call_with_pec_tb;

    pmbus_master_model #(
        .PEC_EN (1'b1)
    ) master_model ();

    logic [7:0] written_low;
    logic [7:0] written_high;
    logic [7:0] read_low;
    logic [7:0] read_high;
    logic [7:0] read_value;
    bit read_addr_acknowledged;

    initial begin
        master_model.configure_sweep(255);
        master_model.reset_dut();
        for (int command = 0; command <= int'(master_model.sweep_last); command = command + int'(master_model.sweep_step)) begin
            written_low = 8'($urandom);
            written_high = 8'($urandom);
            master_model.process_call(command[7:0], written_low, written_high, read_low, read_high);
            if ((read_low !== written_low) || (read_high !== written_high)) begin
                $fatal(1, "Command 0x%02x returned 0x%02x%02x, expected 0x%02x%02x", command, read_high, read_low, written_high, written_low);
            end
            master_model.check_storage_byte(command[7:0], 0, written_low);
            master_model.check_storage_byte(command[7:0], 1, written_high);
            for (int read_number = 0; read_number < 8; read_number = read_number + 1) begin
                master_model.read_byte(command[7:0], read_value);
                if (read_value !== written_low) begin
                    $fatal(1, "Command 0x%02x read #%0d after process call returned 0x%02x, expected 0x%02x", command, read_number + 1, read_value, written_low);
                end
            end
            master_model.read_word(command[7:0], read_low, read_high);
            if ((read_low !== written_low) || (read_high !== written_high)) begin
                $fatal(1, "Command 0x%02x read #9 returned 0x%02x%02x, expected 0x%02x%02x", command, read_high, read_low, written_high, written_low);
            end
        end
        master_model.write_word(8'h55, 8'h12, 8'h34);
        master_model.check_no_err_flag();
        master_model.begin_rxmsg(master_model.DEVICE_ADDR);
        master_model.write_byte_bus(8'h55);
        master_model.write_byte_bus(8'h56);
        master_model.bus_start();
        master_model.write_bus_byte({master_model.DEVICE_ADDR, 1'b1}, read_addr_acknowledged);
        if (read_addr_acknowledged) begin
            $fatal(1, "Incomplete process call read address was acknowledged");
        end
        master_model.check_no_err_flag();
        master_model.bus_stop();
        master_model.wait_write_commit();
        if ((master_model.data_cnt_err_n !== 1'b0) || (master_model.pec_err_n !== 1'b1)) begin
            $fatal(1, "Expected only a byte count error after incomplete process call");
        end
        master_model.check_storage_byte(8'h55, 0, 8'h12);
        master_model.check_storage_byte(8'h55, 1, 8'h34);
        $display("process_call_with_pec passed: commands 0x00..0x%02x", master_model.sweep_last);
        $finish;
    end

endmodule
