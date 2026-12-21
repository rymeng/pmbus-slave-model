/**
 * @file    quick_command_tb.sv
 * @author  Rainer Yutai Meng
 * @license GPL-3.0-or-later
 */

`timescale 1ns / 1ps

module quick_command_tb;

    pmbus_master_model #(
        .PEC_EN (1'b0)
    ) master_model ();

    localparam logic [6:0] DEVICE_ADDR = 7'h5a;
    localparam logic [6:0] ALERT_RESPONSE_ADDR = 7'h0c;

    int unsigned expected_cnt;
    int unsigned acknowledge_cnt;
    bit expect_acknowledge;

    function automatic int unsigned cnt_ones(input logic [6:0] value);
        int unsigned cnt; begin
            cnt = 0;
            for (int bit_number = 0; bit_number < 7; bit_number = bit_number + 1) begin
                if (value[bit_number]) begin
                    cnt = cnt + 1;
                end
            end
            return cnt;
        end
    endfunction

    function automatic bit addr_matches(
        input logic [6:0] addr,
        input logic [6:0] mask
    ); begin
            if (((addr ^ DEVICE_ADDR) & ~mask) == 7'h00) begin
                return 1'b1;
            end else begin
                return 1'b0;
            end
        end
    endfunction

    function automatic int unsigned expected_acknowledge_cnt(
        input logic [6:0] mask
    );
        int unsigned cnt; begin
            cnt = 1 << cnt_ones(mask);
            if (addr_matches(ALERT_RESPONSE_ADDR, mask)) begin
                cnt = cnt - 1;
            end
            return cnt;
        end
    endfunction

    task automatic sweep_addr_space(input logic [6:0] mask); begin
            acknowledge_cnt = 0;
            for (int addr = 0; addr < 128; addr = addr + 1) begin
                if (addr[6:0] != ALERT_RESPONSE_ADDR) begin
                    expect_acknowledge = addr_matches(addr[6:0], mask);
                    master_model.quick_command(addr[6:0], expect_acknowledge);
                    if (expect_acknowledge) begin
                        acknowledge_cnt = acknowledge_cnt + 1;
                    end
                end
            end
            if (acknowledge_cnt != expected_cnt) begin
                $fatal(1, "Mask 0x%02x acknowledged %0d addres, expected %0d", mask, acknowledge_cnt, expected_cnt);
            end
        end
    endtask

    initial begin
        for (int pec_mode = 0; pec_mode < 2; pec_mode = pec_mode + 1) begin
            master_model.pec_en = pec_mode[0];
            for (int mask = 0; mask < 128; mask = mask + 1) begin
                expected_cnt = expected_acknowledge_cnt(mask[6:0]);
                master_model.addr_mask = mask[6:0];
                master_model.reset_dut();
                sweep_addr_space(mask[6:0]);
            end
        end
        master_model.pec_en = 1'b0;
        master_model.addr_mask = 7'h00;
        master_model.check_no_err_flag();
        $display("quick_command passed: %0d masks x 127 addresses x 2 PEC modes, 0x%02x excluded", 128, ALERT_RESPONSE_ADDR);
        $finish;
    end

endmodule
