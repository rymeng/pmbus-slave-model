/**
 * @file    alert_response_tb.sv
 * @author  Rainer Yutai Meng
 * @license GPL-3.0-or-later
 */

`timescale 1ns / 1ps

module alert_response_tb;

    pmbus_master_model #(
        .PEC_EN (1'b0)
    ) master_model ();

    logic [7:0] addr_byte;
    bit acknowledged;

    task automatic exercise_alert_sequence(); begin
            master_model.alert_response(addr_byte, acknowledged);
            if (acknowledged) begin
                $fatal(1, "ARA acknowledged when no alert pending");
            end

            master_model.alert_button = 1'b0;
            master_model.wait_milliseconds(2);
            if (master_model.alert !== 1'b0) begin
                $fatal(1, "ALERT not asserted after button falling edge");
            end

            master_model.alert_response(addr_byte, acknowledged);
            if (!acknowledged || (addr_byte !== 8'hb4)) begin
                $fatal(1, "ARA acknowledge %0b, returned 0x%02x, expected acknowledge and 0xb4", acknowledged, addr_byte);
            end
            if (master_model.alert !== 1'b1) begin
                $fatal(1, "ALERT not released after ARA acknowledge");
            end

            master_model.wait_milliseconds(2);
            if (master_model.alert !== 1'b1) begin
                $fatal(1, "ALERT asserted again while button held down");
            end
            master_model.alert_response(addr_byte, acknowledged);
            if (acknowledged) begin
                $fatal(1, "ARA still acknowledged after pending cleared");
            end

            master_model.alert_button = 1'b1;
            master_model.wait_milliseconds(2);
            master_model.alert_button = 1'b0;
            master_model.wait_milliseconds(2);
            if (master_model.alert !== 1'b0) begin
                $fatal(1, "ALERT not asserted after second press");
            end
            master_model.alert_response(addr_byte, acknowledged);
            if (!acknowledged || (addr_byte !== 8'hb4)) begin
                $fatal(1, "Second ARA acknowledge %0b, returned 0x%02x", acknowledged, addr_byte);
            end
            master_model.alert_button = 1'b1;
        end
    endtask

    initial begin
        master_model.pec_en = 1'b0;
        master_model.reset_dut();
        exercise_alert_sequence();

        master_model.pec_en = 1'b1;
        master_model.reset_dut();
        exercise_alert_sequence();
        master_model.pec_en = 1'b0;

        master_model.check_no_err_flag();
        $display("alert_response passed: ARA carries no PEC with PEC off and on");
        $finish;
    end

endmodule
