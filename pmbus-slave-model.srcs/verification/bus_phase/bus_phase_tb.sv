/**
 * @file    bus_phase_tb.sv
 * @author  Rainer Yutai Meng
 * @license GPL-3.0-or-later
 */

`timescale 1ns / 1ps

module bus_phase_tb;

    import pmbus_pkg::*;

    pmbus_master_model #(
        .PEC_EN (1'b1)
    ) m ();

    /* Count trigger cycles */
    int nack_cycles;
    int pec_cycles;
    int stretch_cycles;

    always @(posedge m.clk) begin
        if (m.dut.pmbus_core_instance.xfer_nack_trigger_pulse) begin
            nack_cycles++;
            if (!m.dut.pmbus_core_instance.scl_rising || (m.dut.pmbus_core_instance.rx_byte_bit_idx != 0)) begin
                $fatal(1, "NACK trigger outside RX bit 0");
            end
        end
        if (m.dut.pmbus_core_instance.xfer_pec_err_trigger_pulse) begin
            pec_cycles++;
            if ((m.dut.pmbus_core_instance.state_next != SLAVE_TX_LOAD) || !m.dut.pmbus_core_instance.txmsg_pec_load_pulse) begin
                $fatal(1, "PEC trigger outside PEC load");
            end
        end
        if (m.dut.pmbus_core_instance.xfer_clock_stretch_timeout_trigger_pulse) begin
            stretch_cycles++;
            if (!m.dut.pmbus_core_instance.scl_falling) begin
                $fatal(1, "Stretch trigger outside SCL falling edge");
            end
        end
    end

    /* Count clocks at the pins independently of the DUT state and bit index. */
    int expected_slot;
    int slot;
    int stretches;
    bit watching;
    bit reading;
    time low_start;
    time setup_start;
    time hold_start;
    logic [7:0] loaded_byte;

    /* Check the slave's own stretch request even when the master holds SCL. */
    always @(m.dut.pmbus_core_instance.state) begin
        #1ps;
        case (m.dut.pmbus_core_instance.state)
            SLAVE_TX_LOAD: begin
                setup_start = $time;
                loaded_byte = m.dut.pmbus_core_instance.tx_byte_buffer;
                if (m.dut.scl_drv_low !== 1'b1) begin
                    $fatal(1, "SCL released before D7 setup");
                end
            end
            SLAVE_TX_MSB_DRV: begin
                hold_start = $time;
                if ((hold_start - setup_start != m.CLOCK_PERIOD_NS)
                    || (m.dut.scl_drv_low !== 1'b1) || (m.dut.sda_drv_low !== ~loaded_byte[7])
                ) begin
                    $fatal(1, "D7 drive or stretch incorrect during SLAVE_TX_MSB_DRV");
                end
            end
            SLAVE_TX_LOW: begin
                if ((m.dut.pmbus_core_instance.tx_byte_bit_idx == 7)
                    && (($time - hold_start != m.CLOCK_PERIOD_NS) || (m.dut.sda_drv_low !== ~loaded_byte[7]))
                ) begin
                    $fatal(1, "D7 not held for one system clock");
                end
            end
            default: begin
            end
        endcase
    end

    /* Each transfer has an RX address followed by data and PEC.
       Both bit indices park at D7 during ACK and while the other side is active. */
    task automatic check_indices(input int position);
        logic [2:0] rx_expected;
        logic [2:0] tx_expected;
        rx_expected = 3'd7;
        tx_expected = 3'd7;
        if ((position < 27) && (position % 9 != 8)) begin
            if (reading && (position >= 9)) begin
                tx_expected = 3'(7 - position % 9);
            end else begin
                rx_expected = 3'(7 - position % 9);
            end
        end
        if ((m.dut.pmbus_core_instance.rx_byte_bit_idx !== rx_expected)
            || (m.dut.pmbus_core_instance.tx_byte_bit_idx !== tx_expected)
        ) begin
            $fatal(1, "Wrong RX/TX indices at slot %0d, expected %0d/%0d", position, rx_expected, tx_expected);
        end
    endtask

    always @(negedge m.scl) begin
        low_start = $time;
        if (watching && (slot > 0)) begin
            check_indices(slot - 1);
        end
    end

    always @(posedge m.scl) begin
        if (watching) begin
            check_indices(slot);
            if ($time - low_start > 2us) begin
                if ((slot != expected_slot) || ($time - low_start < 100ms) || ($time - low_start > 100ms + 1us)) begin
                    $fatal(1, "Stretch at slot %0d (expected %0d), low time %0t", slot, expected_slot, $time - low_start);
                end
                stretches++;
            end
            slot++;
        end
    end

    /* SDA drive may change only while the external SCL pin is low. */
    always @(m.dut.sda_drv_low) begin
        if (m.rst_n && (m.scl === 1'b1)) begin
            $fatal(1, "Slave changed its SDA drive during SCL high");
        end
    end

    task automatic uart_byte(input logic [7:0] value);
        m.uart_rx = 1'b0;
        #8680ns;
        for (int i = 0; i < 8; i++) begin
            m.uart_rx = value[i];
            #8680ns;
        end
        m.uart_rx = 1'b1;
        #9000ns;
    endtask

    task automatic check_stretch(input bit is_read, input int byte_idx, input int bit_number);
        logic [7:0] value;
        uart_byte(8'hf3);
        uart_byte(8'h00);
        uart_byte(byte_idx[7:0]);
        uart_byte(bit_number[7:0]);

        /* Skip the address and its ACK. Byte 0 is data, byte 1 is PEC. */
        if (bit_number == ACK_BIT_IDX) begin
            expected_slot = 9 + 9 * byte_idx + 8;
        end else begin
            expected_slot = 9 + 9 * byte_idx + 7 - bit_number;
        end
        slot = 0;
        stretches = 0;
        reading = is_read;
        watching = 1'b1;
        if (is_read) begin
            m.receive_byte(value);
            if (value !== 8'ha5) begin
                $fatal(1, "Read back 0x%02x during stretch", value);
            end
        end else begin
            m.send_byte(8'ha5);
        end
        watching = 1'b0;
        if (stretches != 1) begin
            $fatal(1, "Expected one stretch at slot %0d, observed %0d", expected_slot, stretches);
        end
    endtask

    initial begin
        logic [7:0] value;
        logic [7:0] pec;
        bit ack;
        m.reset_dut();
        m.send_byte(8'ha5);

        /* A rejected write must not change storage or poison the next read. */
        uart_byte(8'hf1);
        uart_byte(0);
        uart_byte(0);
        m.begin_rxmsg(DEVICE_ADDR);
        m.write_bus_byte(8'h3c, ack);
        if (ack) begin
            $fatal(1, "F1 did not NACK the data byte");
        end
        m.bus_stop();
        m.receive_byte(value);
        if (value !== 8'ha5) begin
            $fatal(1, "NACKed write changed storage");
        end

        /* Corrupt only the PEC, then verify that the fault is consumed. */
        uart_byte(8'hf2);
        m.crc_reset();
        m.begin_txmsg(DEVICE_ADDR);
        m.read_data_byte(1'b1, value);
        m.read_bus_byte(1'b0, pec);
        m.bus_stop();
        if ((value !== 8'ha5) || (pec !== (m.xfer_crc ^ 8'h01))) begin
            $fatal(1, "Incorrect F2 data or PEC");
        end
        m.receive_byte(value);

        check_stretch(0, 0, 7);
        check_stretch(1, 1, 7);
        if ($test$plusargs("PMBUS_ALL_FTBITS")) begin
            check_stretch(0, 1, 7);
            check_stretch(1, 0, 7);
            for (int i = 0; i < 7; i++) begin
                check_stretch(0, 0, i);
                check_stretch(1, 1, i);
            end
            check_stretch(0, 0, ACK_BIT_IDX);
            check_stretch(1, 1, ACK_BIT_IDX);
        end

        /* ARA has no continuation even if the master accidentally ACKs. */
        m.alert_button = 1'b0;
        m.wait_milliseconds(2);
        m.bus_start();
        m.write_bus_byte({m.ALERT_RESPONSE_ADDR, 1'b1}, ack);
        m.read_bus_byte(1'b1, value);
        if (!ack || (value !== {DEVICE_ADDR, 1'b0})) begin
            $fatal(1, "Invalid ARA response");
        end
        #500ns;
        if (m.dut.scl_drv_low || m.dut.sda_drv_low) begin
            $fatal(1, "ARA did not release the bus");
        end
        m.bus_stop();
        m.check_no_err_flag();
        if ((nack_cycles != 1) || (pec_cycles != 1)) begin
            $fatal(1, "Trigger cycles F1=%0d F2=%0d", nack_cycles, pec_cycles);
        end
        if ($test$plusargs("PMBUS_ALL_FTBITS")) begin
            if (stretch_cycles != 20) begin
                $fatal(1, "Trigger cycles F3=%0d", stretch_cycles);
            end
        end else if (stretch_cycles != 2) begin
            $fatal(1, "Trigger cycles F1=%0d F2=%0d F3=%0d", nack_cycles, pec_cycles, stretch_cycles);
        end
        $display("bus_phase passed");
        $finish;
    end

    initial begin
        #3s;
        $fatal(1, "Bus phase timeout");
    end

endmodule
