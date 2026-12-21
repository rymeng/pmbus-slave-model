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
    output logic start_pulse_raw_o,
    output logic stop_pulse_raw_o
);

    /* Prepare output signals */
    logic scl_sample;
    logic sda_sample;
    logic scl_rising;
    logic scl_falling;
    logic start_pulse_raw;
    logic stop_pulse_raw;

    /* Triple flip-flop synchronizer */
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

    assign scl_sample = scl_sync2;
    assign sda_sample = sda_sync2;

    /* Generate SCL rising edge signal */
    always_comb begin
        scl_rising = 1'b0;

        if (scl_sync2 && !scl_sync3) begin
            scl_rising = 1'b1;
        end
    end

    /* Generate SCL falling edge signal */
    always_comb begin
        scl_falling = 1'b0;

        if (!scl_sync2 && scl_sync3) begin
            scl_falling = 1'b1;
        end
    end

    /* Generate START condition signal */
    always_comb begin
        start_pulse_raw = 1'b0;

        if ((scl_sync2) && (!sda_sync2 && sda_sync3)) begin
            start_pulse_raw = 1'b1;
        end
    end

    /* Generate STOP condition signal */
    always_comb begin
        stop_pulse_raw = 1'b0;

        if ((scl_sync2) && (sda_sync2 && !sda_sync3)) begin
            stop_pulse_raw = 1'b1;
        end
    end

    /* Connect output ports */
    assign scl_sample_o = scl_sample;
    assign sda_sample_o = sda_sample;
    assign scl_rising_o = scl_rising;
    assign scl_falling_o = scl_falling;
    assign start_pulse_raw_o = start_pulse_raw;
    assign stop_pulse_raw_o = stop_pulse_raw;

endmodule
