/**
 * @file    receive_byte_without_pec_tb.sv
 * @author  Rainer Yutai Meng
 * @license GPL-3.0-or-later
 */

`timescale 1ns / 1ps

module receive_byte_without_pec_tb;

    pmbus_master_model #(
        .PEC_EN (1'b0)
    ) master_model ();

    logic [7:0] read_value;

    initial begin
        master_model.reset_dut();
        for (int data = 0; data < 256; data = data + 1) begin
            master_model.send_byte(data[7:0]);
            master_model.receive_byte(read_value);
            if (read_value !== data[7:0]) begin
                $fatal(1, "Send Byte 0x%02x then Receive Byte returned 0x%02x, expected 0x%02x", data[7:0], read_value, data[7:0]);
            end
        end
        master_model.check_no_err_flag();
        $display("receive_byte_without_pec passed: 256 data bytes");
        $finish;
    end

endmodule
