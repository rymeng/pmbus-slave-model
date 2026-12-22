/**
 * @file    uart_fault_injector.sv
 * @author  Rainer Yutai Meng
 * @license GPL-3.0-or-later
 */

`timescale 1ns / 1ps

module uart_fault_injector #(
    parameter int unsigned CLOCK_FREQUENCY_HZ = 50_000_000,
    parameter int unsigned UART_BAUD_RATE = 115_200
) (
    input  logic        clk_i,
    input  logic        rst_n_i,
    input  logic        uart_rx_i,
    output logic        fault_inject_nack_req_o,
    output logic [15:0] fault_inject_nack_byte_idx_o,
    output logic        fault_inject_pec_err_req_o,
    output logic        fault_inject_clock_stretch_timeout_req_o,
    output logic [15:0] fault_inject_clock_stretch_timeout_byte_idx_o,
    output logic [3:0]  fault_inject_clock_stretch_timeout_bit_idx_o
);

    /* Prepare output signals */
    logic        fault_inject_nack_req;
    logic [15:0] fault_inject_nack_byte_idx;
    logic        fault_inject_pec_err_req;
    logic        fault_inject_clock_stretch_timeout_req;
    logic [15:0] fault_inject_clock_stretch_timeout_byte_idx;
    logic [3:0]  fault_inject_clock_stretch_timeout_bit_idx;

    localparam int unsigned CLOCKS_PER_UART_BIT = CLOCK_FREQUENCY_HZ / UART_BAUD_RATE;
    localparam int unsigned CMD_TIMEOUT_CYCLES = CLOCK_FREQUENCY_HZ / 500;
    typedef enum logic [1:0] {WAIT_START, RECEIVE_BITS, RECEIVE_STOP} uart_state_t;
    typedef enum logic [1:0] {WAIT_OPCODE, WAIT_POSITION_HIGH, WAIT_POSITION_LOW, WAIT_BIT_POSITION} cmd_state_t;
    uart_state_t uart_state;
    uart_state_t uart_next_state;
    cmd_state_t cmd_state;
    cmd_state_t cmd_next_state;
    logic        uart_rx_sync2;
    logic [31:0] uart_clock_cnt;
    logic [3:0]  uart_bit_cnt;
    logic [7:0]  received_byte;
    logic [7:0]  received_opcode;
    logic [31:0] cmd_timeout_cnt;
    logic        uart_stop_sample;
    always_comb begin
        uart_stop_sample = 1'b0;

        if ((uart_state == RECEIVE_STOP) && (uart_clock_cnt == 32'd0)) begin
            uart_stop_sample = 1'b1;
        end
    end

    always_ff @(posedge clk_i) begin
        if (!rst_n_i) begin
            uart_state <= WAIT_START;
        end else begin
            uart_state <= uart_next_state;
        end
    end

    always_ff @(posedge clk_i) begin
        if (!rst_n_i) begin
            cmd_state <= WAIT_OPCODE;
        end else begin
            cmd_state <= cmd_next_state;
        end
    end

    always_comb begin
        uart_next_state = uart_state;

        case (uart_state)
            WAIT_START: begin
                if (!uart_rx_sync2) begin
                    uart_next_state = RECEIVE_BITS;
                end
            end

            RECEIVE_BITS: begin
                if ((uart_clock_cnt == 32'd0) && (uart_bit_cnt == 4'd7)) begin
                    uart_next_state = RECEIVE_STOP;
                end
            end

            RECEIVE_STOP: begin
                if (uart_clock_cnt == 32'd0) begin
                    uart_next_state = WAIT_START;
                end
            end

            default: begin
                uart_next_state = WAIT_START;
            end

        endcase
    end

    always_comb begin
        cmd_next_state = cmd_state;

        if ((cmd_state != WAIT_OPCODE) && (cmd_timeout_cnt == CMD_TIMEOUT_CYCLES)) begin
            cmd_next_state = WAIT_OPCODE;
        end
        if (uart_stop_sample) begin
            if (!uart_rx_sync2) begin
                cmd_next_state = WAIT_OPCODE;
            end else begin
                case (cmd_state)
                    WAIT_OPCODE: begin
                        if (received_byte == 8'hf1) begin
                            cmd_next_state = WAIT_POSITION_HIGH;
                        end

                        if (received_byte == 8'hf3) begin
                            cmd_next_state = WAIT_POSITION_HIGH;
                        end
                    end

                    WAIT_POSITION_HIGH: begin
                        cmd_next_state = WAIT_POSITION_LOW;
                    end

                    WAIT_POSITION_LOW: begin
                        if (received_opcode == 8'hf1) begin
                            cmd_next_state = WAIT_OPCODE;
                        end else begin
                            cmd_next_state = WAIT_BIT_POSITION;
                        end
                    end

                    WAIT_BIT_POSITION: begin
                        cmd_next_state = WAIT_OPCODE;
                    end

                    default: begin
                        cmd_next_state = WAIT_OPCODE;
                    end

                endcase
            end
        end
    end

    logic        uart_rx_sync1;
    logic [15:0] received_position;

    always_ff @(posedge clk_i) begin
        if (!rst_n_i) begin
            fault_inject_nack_req <= 1'b0;
            fault_inject_nack_byte_idx <= 16'd0;
            fault_inject_pec_err_req <= 1'b0;
            fault_inject_clock_stretch_timeout_req <= 1'b0;
            fault_inject_clock_stretch_timeout_byte_idx <= 16'd0;
            fault_inject_clock_stretch_timeout_bit_idx <= 4'd0;
            uart_rx_sync2 <= 1'b1;
            uart_clock_cnt <= 32'd0;
            uart_bit_cnt <= 4'd0;
            received_byte <= 8'h00;
            received_opcode <= 8'h00;
            cmd_timeout_cnt <= 32'd0;
            uart_rx_sync1 <= 1'b1;
            received_position <= 16'd0;
        end else begin
            fault_inject_nack_req <= 1'b0;
            fault_inject_pec_err_req <= 1'b0;
            fault_inject_clock_stretch_timeout_req <= 1'b0;
            uart_rx_sync2 <= uart_rx_sync1;
            uart_rx_sync1 <= uart_rx_i;
            if (cmd_state != WAIT_OPCODE) begin
                if (cmd_timeout_cnt == CMD_TIMEOUT_CYCLES) begin
                    cmd_timeout_cnt <= 32'd0;
                end else begin
                    cmd_timeout_cnt <= cmd_timeout_cnt + 32'd1;
                end
            end
            case (uart_state)
                WAIT_START: begin
                    if (!uart_rx_sync2) begin
                        uart_clock_cnt <= CLOCKS_PER_UART_BIT + CLOCKS_PER_UART_BIT / 32'd2;
                        uart_bit_cnt <= 4'd0;
                        received_byte <= 8'h00;
                    end
                end

                RECEIVE_BITS: begin
                    if (uart_clock_cnt != 32'd0) begin
                        uart_clock_cnt <= uart_clock_cnt - 32'd1;
                    end else begin
                        uart_clock_cnt <= CLOCKS_PER_UART_BIT - 32'd1;
                        received_byte[uart_bit_cnt] <= uart_rx_sync2;
                        if (uart_bit_cnt != 4'd7) begin
                            uart_bit_cnt <= uart_bit_cnt + 4'd1;
                        end
                    end
                end

                RECEIVE_STOP: begin
                    if (uart_clock_cnt != 32'd0) begin
                        uart_clock_cnt <= uart_clock_cnt - 32'd1;
                    end else begin
                        if (uart_rx_sync2) begin
                            cmd_timeout_cnt <= 32'd0;
                            case (cmd_state)
                                WAIT_OPCODE: begin
                                    if (received_byte == 8'hf2) begin
                                        fault_inject_pec_err_req <= 1'b1;
                                    end else if ((received_byte == 8'hf1) || (received_byte == 8'hf3)) begin
                                        received_opcode <= received_byte;
                                    end
                                end

                                WAIT_POSITION_HIGH: begin
                                    received_position[15:8] <= received_byte;
                                end

                                WAIT_POSITION_LOW: begin
                                    received_position[7:0] <= received_byte;
                                    if (received_opcode == 8'hf1) begin
                                        fault_inject_nack_req <= 1'b1;
                                        fault_inject_nack_byte_idx <= {received_position[15:8], received_byte};
                                    end else begin
                                        fault_inject_clock_stretch_timeout_byte_idx <= {received_position[15:8], received_byte};
                                    end
                                end

                                WAIT_BIT_POSITION: begin
                                    if ((received_byte <= 8'd7) || (received_byte == {4'b0, pmbus_pkg::ACK_BIT_IDX})) begin
                                        fault_inject_clock_stretch_timeout_req <= 1'b1;
                                        fault_inject_clock_stretch_timeout_bit_idx <= received_byte[3:0];
                                    end
                                end

                            endcase
                        end else begin
                            cmd_timeout_cnt <= 32'd0;
                        end
                    end
                end

            endcase
        end
    end

    /* Connect output ports */
    assign fault_inject_nack_req_o = fault_inject_nack_req;
    assign fault_inject_nack_byte_idx_o = fault_inject_nack_byte_idx;
    assign fault_inject_pec_err_req_o = fault_inject_pec_err_req;
    assign fault_inject_clock_stretch_timeout_req_o = fault_inject_clock_stretch_timeout_req;
    assign fault_inject_clock_stretch_timeout_byte_idx_o = fault_inject_clock_stretch_timeout_byte_idx;
    assign fault_inject_clock_stretch_timeout_bit_idx_o = fault_inject_clock_stretch_timeout_bit_idx;

endmodule
