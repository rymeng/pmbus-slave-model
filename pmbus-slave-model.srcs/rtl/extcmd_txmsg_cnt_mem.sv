/**
 * @file    extcmd_txmsg_cnt_mem.sv
 * @author  Rainer Yutai Meng
 * @license GPL-3.0-or-later
 */

`timescale 1ns / 1ps

module extcmd_txmsg_cnt_mem (
    input  logic        clk_i,
    input  logic        rst_n_i,
    input  logic        write_en_i,
    input  logic [15:0] write_addr_i,
    input  logic [3:0]  write_memdata_i,
    input  logic [15:0] read_addr_i,
    output logic [3:0]  read_memdata_o
);

    logic [3:0] read_memdata;

    /* Count read messages per extended command */
    (* ram_style = "block" *) logic [3:0] extcmd_txmsg_cnt_mem [0:65535];

    /* Read & write */
    always_ff @(posedge clk_i) begin
        read_memdata <= extcmd_txmsg_cnt_mem[read_addr_i];
        if (rst_n_i && write_en_i) begin
            extcmd_txmsg_cnt_mem[write_addr_i] <= write_memdata_i;
        end
    end

    /* Connect output ports */
    assign read_memdata_o = read_memdata;

endmodule
