/**
 * @file    alert_controller.sv
 * @author  Rainer Yutai Meng
 * @license GPL-3.0-or-later
 */

`timescale 1ns / 1ps

module alert_controller #(
    parameter int unsigned CLOCK_FREQUENCY_HZ = 50_000_000
) (
    input  logic clk_i,
    input  logic rst_n_i,
    input  logic alert_button_i,
    input  logic ara_acknowledged_i,
    output logic alert_pending_o
);
    /* Debounce (1 ms) */
    localparam int unsigned DEBOUNCE_CNT_LIMIT = CLOCK_FREQUENCY_HZ / 1000 - 1;

    logic        button_sync1;
    logic        button_sync2;
    logic        button_stable;
    logic [31:0] debounce_cnt;

    always_ff @(posedge clk_i) begin
        if (!rst_n_i) begin
            button_sync1 <= 1'b1;
            button_sync2 <= 1'b1;
            button_stable <= 1'b1;
            debounce_cnt <= 32'd0;
        end else begin
            button_sync1 <= alert_button_i;
            button_sync2 <= button_sync1;
            if (button_sync2 == button_stable) begin
                debounce_cnt <= 32'd0;
            end else if (debounce_cnt == DEBOUNCE_CNT_LIMIT) begin
                button_stable <= button_sync2;
                debounce_cnt <= 32'd0;
            end else begin
                debounce_cnt <= debounce_cnt + 1'b1;
            end
        end
    end

    /* Generate press confirmed signal */
    logic press_confirmed;
    always_comb begin
        if (!button_sync2 && button_stable && (debounce_cnt == DEBOUNCE_CNT_LIMIT)) begin
            press_confirmed = 1'b1;
        end else begin
            press_confirmed = 1'b0;
        end
    end

    /* Refresh alert pending signal */
    always_ff @(posedge clk_i) begin
        if (!rst_n_i) begin
            alert_pending_o <= 1'b0;
        end else begin
            if (press_confirmed) begin
                alert_pending_o <= 1'b1;
            end
            if (ara_acknowledged_i && !press_confirmed) begin
                alert_pending_o <= 1'b0;
            end
        end
    end

endmodule
