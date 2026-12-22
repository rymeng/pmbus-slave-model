# PMBus slave model user manual

[简体中文](manual_chn.md)

This project validates the reliability of communication between a PMBus host and a slave. The board uses memory to emulate slave reads and writes without performing power management. It can **report** PEC mismatches and data frame count errors and **inject** NACKs, PEC errors and clock stretch timeouts to test the host driver.

## 1. Device information

This manual covers the AC7Z020 base board V1.1.

| Item | Setting |
|---|---|
| Board supply | 12 V DC |
| PMBus logic levels | 1.8 V or 3.3 V |
| Device address | 7-bit address `0x5A`. The address mask can enable additional matches |
| Alert Response Address | `0x0C`, independent of the address mask |

## 2. Configuration options

**Change jumper settings only while the board is powered off.**

### 2.1 Hardware configuration jumpers

The voltage selectors include the PMBus logic level jumper and three jumpers for the LED current-limiting resistors. **All four must select the same voltage (1.8 V or 3.3 V).**

| Bus logic level | VCCIO | BS LEDRes | PECERR LEDRes | CNTERR LEDRes |
|---|---|---|---|---|
| 1.8 V | 1V8 | 1V8 Res | 1V8 Res | 1V8 Res |
| 3.3 V | 3V3 | 3V3 Res | 3V3 Res | 3V3 Res |

Follow the board labels and fit one jumper per selector. **Never bridge both 1V8 and 3V3 on VCCIO.**

### 2.2 Protocol configuration jumpers

In each row of `PMBus Config`, connect the center pin to the side marked `0` or `1` with one jumper.

| Label | 0 | 1 |
|---|---|---|
| PEC | Disable PEC | Enable PEC |
| ExtCmd | Standard command mode | Extended command mode |
| AddrMsk (Bit0–Bit6) | Compare this address bit | Ignore this address bit |

**Example:** Setting all AddrMsk bits to 0 selects only `0x5A`. Setting only Bit0 to 1 gives mask `0x01`. Both `0x5A` and `0x5B` then access the same data.

Check for address conflicts on a shared bus.

Check each jumper on the board and match the host address, PEC and extended command settings to the board. Quick Command and Alert Response omit PEC even when PEC is enabled.

### 2.3 UART jumper

See Section 10 for setup instructions.

## 3. Pre-use checks

### 3.1 Check voltage selection with power off

Before applying power, confirm the PMBus logic level from the board label or supplied documentation. Check that VCCIO and all three LED resistor jumpers match the same row in Section 2.1 and that the host pull-up voltage matches that row. If the voltage is unknown or the settings disagree, leave the board unpowered and the bus disconnected.

### 3.2 Check the heartbeat after power-up

LED7 (BitStream LED) should blink once per second. **If it stays on, stays off or blinks irregularly, do not use the board. Contact the FPGA engineer.** Check that LED5 and LED6 are off. See Section 9 if either is lit.

### 3.3 Check communication

**Example:** Disable PEC and ExtCmd and set the address mask to `0x00`. Verify that all jumpers in `PMBus Config` are set to `0` and that the host settings match. At `0x5A`, write `0xA5` with Send Byte, then issue Receive Byte. Expect `0xA5`. This check changes only Byte memory.

## 4. Memory areas

In the Cmd and ExtCmd memory areas, **the command code is the memory address**. Each address has its own storage space, with up to 255 accessible bytes per Cmd address and 2 per ExtCmd address. Reading or writing one address leaves the data at all other addresses unchanged. Byte memory holds one independent byte and uses no command code.

| Memory area | Address width (command code) | Storage depth | Message types |
|:---|:---|---:|:---|
| Byte | No command code | 1 entry | Send Byte<br>Receive Byte |
| Cmd | 8 bits | 256 entries | Write Byte<br>Read Byte<br>Write Word<br>Read Word<br>Block Write<br>Block Read<br>Process Call<br>Block Process Call |
| ExtCmd | 16 bits | 65,536 entries | Extended Write Byte<br>Extended Read Byte<br>Extended Write Word<br>Extended Read Word |

Storage depth in the table counts independently accessible entries. Data bytes at each address are numbered from Byte#0. The block count and PEC are excluded from both the numbering and the data length.

**Example:** Use Block Write to write eight data bytes, `0xF0` through `0xF7`, to `CMD = 0x10`. The first eight bytes at address `0x10` in Cmd memory now contain the following values.

| Byte#0 | Byte#1 | Byte#2 | Byte#3 | Byte#4 | Byte#5 | Byte#6 | Byte#7 |
|---|---|---|---|---|---|---|---|
| `0xF0` | `0xF1` | `0xF2` | `0xF3` | `0xF4` | `0xF5` | `0xF6` | `0xF7` |

Reset sets Byte memory to `0x00` and leaves Cmd and ExtCmd data intact.

## 5. Writing to memory (excluding Process Call)

Ordinary writes commit at STOP. With PEC enabled, check the error indicators after STOP even if the write was acknowledged. Writes start at Byte#0. A shorter write leaves the remaining bytes unchanged.

### 5.1 Byte memory

Disable ExtCmd and use Send Byte to replace the shared value. This operation leaves all command read counts unchanged. Quick Command writes no data.

### 5.2 Cmd memory

Disable ExtCmd. A successful write resets the read count for that command to zero.

| Operation | Effect |
|---|---|
| Write Byte | Replace Byte#0 only |
| Write Word | Replace Byte#0, then Byte#1 |
| Block Write | Replace Byte#0 through Byte#(N−1), where N is 3–255. The declared count must match the data length |

**Example:** Write word `0x1234` to command `0x10`, then write byte `0xAB` to the same command. Byte#0 changes to `0xAB` and Byte#1 remains `0x12`.

### 5.3 ExtCmd memory

Enable ExtCmd. The board accepts all 16-bit command codes from `0x0000` through `0xFFFF` without restricting the high byte. Send the high byte first. Issue a repeated START and readdress the device for writing between the command and data, with no intervening STOP.

**Example:** For extended command `0x1210`, send `0x12` followed by `0x10`.

Extended Write Byte replaces only Byte#0. Extended Write Word replaces Byte#0, then Byte#1. A successful write resets only that extended command’s read count. This mode does not support block writes or Process Call.

### 5.4 Group Command

Group Command combines writes to different devices in one transfer. Disable ExtCmd before using it.

| Eligibility | Message types |
|---|---|
| Supported | Send Byte<br>Write Byte<br>Write Word<br>Block Write |
| Unsupported | Quick Command<br>Extended Write Byte<br>Extended Write Word<br>Receive Byte<br>Read Byte<br>Read Word<br>Block Read<br>Extended Read Byte<br>Extended Read Word<br>Alert Response<br>Process Call<br>Block Process Call |

- Combine writes of the same type or mix supported types. Tests cover groups of up to four write messages.
- The board accepts only the first matching write message. It NACKs subsequent matching write addresses, including aliases enabled by the address mask.
- With PEC enabled, calculate PEC separately for each write message.
- At the final STOP, the board commits the first matching write message. Send Byte updates Byte memory. The other three write operations update Cmd memory. If the first matching message is invalid, the board writes no data.

## 6. Reading from memory (excluding Process Call)

The following rules apply after a successful write.

- **Byte memory** — After a write to Byte#0, each Receive Byte returns the stored value. The response always contains one data byte, regardless of the number of reads.
- **Cmd memory** — After a successful write to the address selected by a command code, the next ordinary read of that address counts as read 1, regardless of how many bytes were written.
- **ExtCmd memory** — After a successful write to the address selected by an extended command code, the next ordinary read of that address counts as read 1, regardless of how many bytes were written.

The board counts ordinary reads independently for each Cmd and ExtCmd address and uses that count to determine the response length. A write clears only the count for the target address. Reset preserves these counts.

Each read starts at Byte#0. A short read ending in STOP still counts.

### 6.1 Byte memory

Receive Byte requires no command code. After reset, it returns `0x00` until the first successful write to Byte memory. Reading Byte memory leaves all Cmd and ExtCmd read counts unchanged.

### 6.2 Cmd memory

For each command, the response lengths repeat every 269 ordinary reads. Read 270 uses the same length as read 1.

| Read number in this cycle | Operation | Returned data |
|---|---|---|
| 1–8 | Read Byte | Byte#0 |
| 9–16 | Read Word | Byte#0, then Byte#1 |
| 17–269 | Block Read | Count N = read number in this cycle − 14, followed by Byte#0 through Byte#(N−1) |
| 270 | Read Byte | First read of the next cycle |

**Example:** After writing block `11 22 33 44`, read 17 returns `03 11 22 33` and read 18 returns `04 11 22 33 44`. Read 19 returns five data bytes. The last write did not set Byte#4, so compare only known positions.

### 6.3 ExtCmd memory

Specify the full 16-bit extended command code. For each extended command, the response lengths repeat every 16 ordinary reads. Read 17 uses the same length as read 1. ExtCmd memory does not support Block Read.

| Read number in this cycle | Operation | Returned data |
|---|---|---|
| 1–8 | Extended Read Byte | Byte#0 |
| 9–16 | Extended Read Word | Byte#0, then Byte#1 |
| 17 | Extended Read Byte | First read of the next cycle |

## 7. Process Call and Block Process Call in Cmd memory

Disable ExtCmd before using Process Call or Block Process Call. When the board accepts the read request, it writes the data to the Cmd address selected by the command code and resets the ordinary read count for that address to zero.

- **Process Call** — After a successful two-byte write, the read phase of the same call immediately returns Byte#0 followed by Byte#1. This phase does not count as an ordinary read. The next ordinary read of the same address counts as read 1.
- **Block Process Call** — After a successful write of N bytes (3–255), the read phase of the same call returns the block count N followed by the data just written, from Byte#0 through Byte#(N−1). This phase does not count as an ordinary read. The next ordinary read of the same address counts as read 1.

**Example:** A Process Call that writes `0x1234` to `CMD = 0x10` returns `0x1234`. A subsequent Read Byte at `0x10` counts as ordinary read 1 and returns `0x34`.

**Example:** A Block Process Call that writes `F0 F1 F2` to `CMD = 0x10` returns `03 F0 F1 F2`. A subsequent Read Byte at `0x10` counts as ordinary read 1 and returns `0xF0`.

Ending the read phase early or detecting a bad response PEC on the host does not undo the write.

If the host writes only one data byte after a standard command and then requests a read, the board NACKs the read address and lights LED6 at STOP. The board also rejects the read request if the declared block count in a Block Process Call differs from the actual data length.

## 8. Slave alert

### 8.1 Triggering an alert event

Use either method below. Both use the same input and require it to stay low for more than 1 ms.

| Trigger | Action |
|---|---|
| Onboard button | Hold the button marked `ALERT EVENT` for more than 1 ms, then release it |
| External header | Connect the signal source ground to the board ground. Apply a falling edge to the `AEVT` pin in the `ALERT EVENT` area, hold it low for more than 1 ms, then release it |

An open-drain output is recommended for external triggering. **`AEVT` is the event input. `ALERT` is the bus alert output.** Before triggering another event, release both the button and the external input so that `AEVT` stays high for more than 1 ms.

### 8.2 Reading the alert response

The board pulls ALERT low when an event occurs. Releasing the button or external input does not clear the alert. When the host reads the Alert Response at `0x0C`, the board returns `0xB4` and releases ALERT. The response omits PEC even when PEC is enabled. If no new alert is pending, the board NACKs the next read address.

## 9. Fault reporting

After STOP, the board reports each fault in two ways. It lights the corresponding LED and drives the signal pin on the corresponding header low. External equipment can monitor the signal relative to `GND` on the header.

| Fault | LED indication | Header output |
|---|---|---|
| PEC error | LED5 (`PEC Error LED`) on | `PECERR` low |
| Data frame count error | LED6 (`Data Counter Error LED`) on | `CNTERR` low |

Both faults can be reported at once. The indications remain active until reset, even after a successful transfer. Press `RESET` while the bus is idle to turn off both LEDs and return both outputs to high.

### 9.1 PEC error

With PEC enabled, the board reports a PEC mismatch on an incoming write and discards the affected write. Check the indicators after STOP even if the host received an ACK. For Group Command, the board checks the first matching write message.

During a read, the host checks the PEC sent by the board. Injecting a bad PEC with the `F2` command in Section 10 leaves LED5 and `PECERR` unchanged.

### 9.2 Data frame count error

Directions below are relative to the slave. Each data frame carries one data byte. The count excludes command bytes, the block count byte and PEC.

#### 9.2.1 Slave receiving

| Message type | Error condition |
|---|---|
| Block Write<br>Block Process Call | For a recognized block operation, the declared count is below 3 or differs from the number of data frames received |
| Extended Write Byte<br>Extended Write Word | The extended write contains fewer than 1 or more than 2 data frames |
| Process Call | The host sends only one data byte after the command code before requesting a read. The board NACKs the read address |

In a Group Command, the same count check applies if the first matching write message is a Block Write. A truncated Block Write that fits the Write Word length may be accepted as a Write Word without a count error.

#### 9.2.2 Slave transmitting

See Section 6 for the expected number of data frames in ordinary reads and Section 7 for Process Call and Block Process Call responses.

| Condition | When the board reports an error |
|---|---|
| Short read | The host ends the read before receiving all expected data frames |
| Overread | After all data and the optional PEC, the host reads at least one complete padding byte. The padding value is `0x00` |

If the host reads all data and skips only the PEC, the board does not report a data frame count error.

## 10. Fault injection

Send fault injection commands over UART. With power off, choose one connection method based on the command source.

| Command source | `UART TX` jumper | Connection |
|---|---|---|
| Computer using the onboard USB-to-UART bridge | Bridge the two pins marked `-> FPGA` | Connect the `USB (To UART)` port to the computer |
| External UART module or MCU UART peripheral | Remove the jumper and leave the two pins unbridged | Connect external TX to the pin nearest the `-> FPGA` label. Leave the other pin open. Connect external GND to board GND |

For an external UART, match the TX logic level to the board’s VCCIO. No computer or external RX connection is required.

Power the board after completing the connections. Set the serial port to **115200 baud, 8N1, no flow control**. Send each command as raw hex bytes with no ASCII encoding or line ending. The board sends no reply.

Pause background polling and address scans. Wait for UART transmission to finish before starting the target transfer. **The next START consumes the pending command.** A repeated START continues the same transfer. Each command fires at most once and expires at STOP even if the target was missed. A new valid command replaces the pending one. Reset cancels it. A gap of 2 ms or a bad stop bit discards an incomplete command. An invalid or incomplete command leaves a previous pending request intact.

**Bytes eligible for fault injection**

| Byte type | F1 NACK | F2 PEC error | F3 clock stretch timeout |
|---|:---:|:---:|:---:|
| Command code sent by the host, including both bytes of an extended command | Yes | — | Yes |
| Block count sent by the host | Yes | — | Yes |
| Data sent by the host, including the Send Byte value | Yes | — | Yes |
| PEC sent by the host | Yes | — | Yes |
| Block count returned by the board | — | — | Yes |
| Data returned by the board, including the Receive Byte value | — | — | Yes |
| PEC returned by the board | — | Yes | Yes |
| Padding returned by the board during an overread | — | — | Yes |

**Determining the byte position**

Starting at START, number the bytes listed above from 0 in the order they appear on the bus. An extended command occupies two positions. Continue numbering across repeated STARTs. Address bytes, messages for other devices and Alert Response are excluded from numbering and fault injection. Quick Command has no eligible bytes. The ACK/NACK slot belongs to the preceding byte and has no separate position.

For `F1` and `F3`, send the 16-bit byte position as `POS_H` followed by `POS_L`, high byte first. `F2` requires no position.

**Example:** In a Read Word with PEC enabled, the command code occupies position 0. The board returns Byte#0, Byte#1 and PEC at positions 1, 2 and 3, respectively. To inject a clock stretch timeout on Byte#0, use `00 01` for the byte position.

### 10.1 NACK injection (F1)

**Command format** `F1 POS_H POS_L`

The board NACKs the selected byte and discards the affected write message. The command applies only to bytes that the board receives and acknowledges.

**Example:** Disable PEC and ExtCmd and use Send Byte to store `0xA5`. Send `F1 00 00`, then use Send Byte to write `0x3C`. The board should NACK `0x3C`. A subsequent Receive Byte should still return `0xA5`.

### 10.2 PEC error injection (F2)

**Command format** `F2`

The board flips bit 0 of the first PEC it sends during the transfer. No target position is required. If the board sends no PEC during the transfer, the fault does not trigger.

**Example:** Enable PEC, send `F2` and issue Receive Byte. The host should detect a PEC mismatch. LED5 and `PECERR` on the board should remain unchanged.

### 10.3 Clock stretch timeout injection (F3)

**Command format** `F3 POS_H POS_L BIT`

The board extends the SCL low period by 100 ms before the selected bit of the target byte. Set `BIT` to `07` through `00` for D7 through D0 or `0F` for the ACK/NACK slot.

**Example:** Send `F3 00 02 0F` and issue a Block Write. The command code, block count and Byte#0 have indices 0, 1 and 2, respectively. The board extends the SCL low period by 100 ms before the ACK slot of Byte#0.
