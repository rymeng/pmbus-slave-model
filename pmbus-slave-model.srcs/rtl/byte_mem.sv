/**
 * @file    byte_mem.sv
 * @author  Rainer Yutai Meng
 * @license GPL-3.0-or-later
 */

`timescale 1ns / 1ps

module byte_mem (
    input  logic       clk_i,
    input  logic       rst_n_i,
    input  logic       write_en_i,
    input  logic [7:0] write_memdata_i,
    output logic [7:0] read_memdata_o
);

    logic [7:0] read_memdata;

    /* Byte memory */
    logic [7:0] byte_mem;

    /* Read & write */
    always_ff @(posedge clk_i) begin
        read_memdata <= byte_mem;
        if (!rst_n_i) begin
            byte_mem <= 8'h00;
        end else begin
            if (write_en_i) begin
                byte_mem <= write_memdata_i;
            end
        end
    end

    /* Connect output ports */
    assign read_memdata_o = read_memdata;

endmodule
