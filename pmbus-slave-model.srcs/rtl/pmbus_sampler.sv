/**
 * @file    pmbus_sampler.sv
 * @author  Rainer Yutai Meng
 * @license GPL-3.0-or-later
 */

`timescale 1ns / 1ps

module pmbus_sampler (
    input  logic clk_i,
    input  logic rst_n_i,
    input  logic scl_i,
    input  logic sda_i,
    output logic scl_sample_o,
    output logic sda_sample_o,
    output logic scl_rising_o,
    output logic scl_falling_o,
    output logic start_detected_o,
    output logic stop_detected_o
);
    /* Trible flip-flop synchronizer */
    logic scl_sync1;
    logic scl_sync2;
    logic scl_sync3;

    logic sda_sync1;
    logic sda_sync2;
    logic sda_sync3;

    always_ff @(posedge clk_i) begin
        if (!rst_n_i) begin
            scl_sync1 <= 1'b1;
            scl_sync2 <= 1'b1;
            scl_sync3 <= 1'b1;
            sda_sync1 <= 1'b1;
            sda_sync2 <= 1'b1;
            sda_sync3 <= 1'b1;
        end else begin
            scl_sync1 <= scl_i;
            scl_sync2 <= scl_sync1;
            scl_sync3 <= scl_sync2;
            sda_sync1 <= sda_i;
            sda_sync2 <= sda_sync1;
            sda_sync3 <= sda_sync2;
        end
    end

    assign scl_sample_o = scl_sync2;
    assign sda_sample_o = sda_sync2;

    /* Generate SCL rising edge signal */
    always_comb begin
        if (scl_sync2 && !scl_sync3) begin
            scl_rising_o = 1'b1;
        end else begin
            scl_rising_o = 1'b0;
        end
    end

    /* Generate SDA rising edge signal */
    always_comb begin
        if (!scl_sync2 && scl_sync3) begin
            scl_falling_o = 1'b1;
        end else begin
            scl_falling_o = 1'b0;
        end
    end

    /* Generate START condition signal */
    always_comb begin
        if ((scl_sync2) && (!sda_sync2 && sda_sync3)) begin
            start_detected_o = 1'b1;
        end else begin
            start_detected_o = 1'b0;
        end
    end

    /* Generate STOP condition signal */
    always_comb begin
        if ((scl_sync2) && (sda_sync2 && !sda_sync3)) begin
            stop_detected_o = 1'b1;
        end else begin
            stop_detected_o = 1'b0;
        end
    end

endmodule
