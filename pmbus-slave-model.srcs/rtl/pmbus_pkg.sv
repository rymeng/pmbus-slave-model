/**
 * @file    pmbus_pkg.sv
 * @author  Rainer Yutai Meng
 * @license GPL-3.0-or-later
 */

`timescale 1ns / 1ps

package pmbus_pkg;
    /* Constants */
    localparam logic        ACK = 1'b0;
    localparam logic        NACK = 1'b1;
    localparam logic        MASTER_WRITE = 1'b0;
    localparam logic        MASTER_READ = 1'b1;
    localparam logic        WITH_PEC = 1'b1;
    localparam logic        WITHOUT_PEC = 1'b0;
    localparam logic [6:0]  DEVICE_ADDR = 7'h5a;
    localparam logic [6:0]  ALERT_RESP_ADDR = 7'h0c;
    localparam logic [3:0]  ACK_BIT_IDX = 4'b1111;
    localparam logic [16:0] FAULT_INJECT_BYTE_IDX_LIMIT = 17'h10000;
    localparam logic [7:0]  FAULT_INJECT_PEC_ERR_MASK = 8'h01;
    localparam logic [1:0]  FAULT_INJECT_NONE = 2'd0;
    localparam logic [1:0]  FAULT_INJECT_NACK = 2'd1;
    localparam logic [1:0]  FAULT_INJECT_PEC_ERR = 2'd2;
    localparam logic [1:0]  FAULT_INJECT_CLOCK_STRETCH_TIMEOUT = 2'd3;
    localparam logic [7:0]  TXMSG_OVERFLOW_PADDING_BYTE = 8'h00;

    /* Memory type */
    typedef enum logic [1:0] {
        PMBUS_MEM_BYTE,
        PMBUS_MEM_CMD,
        PMBUS_MEM_EXTCMD
    } mem_type_t;

    /* PMBus slave machine */
    typedef enum logic [3:0] {
        IDLE,
        START,

        SLAVE_RX_LOW,
        SLAVE_RX_HIGH,
        SLAVE_ACK_LOW,
        SLAVE_ACK_HIGH,

        SLAVE_TX_WAIT,
        SLAVE_TX_LOAD,
        SLAVE_TX_MSB_DRV,
        SLAVE_TX_LOW,
        SLAVE_TX_HIGH,
        MASTER_ACK_LOW,
        MASTER_ACK_HIGH,

        IGNORE
    } pmbus_slave_state_t;

    /* PMBus PEC calculate function */
    function automatic logic [7:0] calc_pec(
        input logic [7:0] data_out,
        input logic [7:0] data_in
    );
        logic [7:0] val;
        val = data_out ^ data_in;
        for (int bit_idx = 0; bit_idx < 8; bit_idx = bit_idx + 1) begin
            if (val[7]) begin
                val = (val << 1'd1) ^ 8'h07;
            end else begin
                val = val << 1'd1;
            end
        end
        return val;
    endfunction

endpackage
