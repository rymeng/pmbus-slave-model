/**
 * @file    cmd_readmsg_cnt_mem.sv
 * @author  Rainer Yutai Meng
 * @license GPL-3.0-or-later
 */

`timescale 1ns / 1ps

module cmd_readmsg_cnt_mem (
    input  logic       clk_i,
    input  logic       rst_n_i,
    input  logic       write_en_i,
    input  logic [7:0] write_addr_i,
    input  logic [8:0] write_memdata_i,
    input  logic [7:0] read_addr_i,
    output logic [8:0] read_memdata_o
);
    /* Read-message with command counter memory */
    (* ram_style = "block" *) logic [8:0] cmd_readmsg_cnt_mem [0:255];

    /* Read & Write */
    always_ff @(posedge clk_i) begin
        read_memdata_o <= cmd_readmsg_cnt_mem[read_addr_i];
        if (rst_n_i && write_en_i) begin
            cmd_readmsg_cnt_mem[write_addr_i] <= write_memdata_i;
        end
    end

endmodule
