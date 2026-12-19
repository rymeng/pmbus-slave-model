# PMBus slave model · User manual

[简体中文](manual_chn.md)

**Check LED7 before using the board.** It should blink once per second. If it stays on, stays off or blinks irregularly, **do not use the board**. Contact the FPGA engineer.

## 1. Configure the host

Start with 7-bit address `0x5A`, address mask `0x00`, PEC off and extended commands off. Allow clock stretching. To check communication, send `0xA5` with Send Byte and verify that Receive Byte returns `0xA5`. This byte is independent of command data.

Match the host settings to the board. On H7, a link to the same pin number on H8 means 0 and a link to H6 means 1. Power off before changing jumpers.

| H7 pin | Setting | 0 | 1 |
|---|---|---|---|
| 1 | PEC | Off | On |
| 2 | Extended commands | One command byte | Two command bytes |
| 3–9 | Address mask, bits 0–6 in order | Compare bit | Ignore bit |

Mask `0x01` accepts both `0x5A` and `0x5B`. Use broad masks only on an isolated bus to avoid address conflicts. The alert response address `0x0C` is independent of the mask.

## 2. Plan readback tests

Command codes select test data. They have no power-control or telemetry functions. **The read number for each command determines the response length**, regardless of the preceding write length.

Write each command before reading it. A successful write restarts that command’s sequence. Use STOP to finish each read. A short read followed by STOP still advances the sequence. After a reset or a failed test, rewrite the command to establish a known starting point.

| Read number for the same command | Standard mode | Extended mode |
|---|---|---|
| 1–8 | 1 data byte | 1 data byte |
| 9–16 | 2 data bytes | 2 data bytes |
| 17–269 | Count, then count data bytes. Count = read number − 14 | Repeat from 1 every 16 reads |
| 270 | Restart at 1 | Continue the 16-read cycle |

For example, write `0x1234` to command `0x10` with Write Word. The first eight Read Byte calls should return `0x34`. Use Read Word on the ninth call and expect `0x1234`. In standard mode, read 17 returns three data bytes and read 269 returns 255. Compare only positions you initialized. A shorter write leaves the remaining bytes unchanged.

### Model limits

- **Block Write** accepts 3–255 data bytes. Check the host driver's maximum block size before running the full read sequence.
- **Process Call** and **Block Write-Read Process Call** echo the supplied data. Their read phase does not advance the ordinary read sequence.
- **Group Command** supports up to four write messages in standard mode. The board commits only the first matching message at STOP and NACKs later matching write addresses. Check the address mask when testing multiple devices.
- **PEC** applies separately to each Group Command message. Quick Command and Alert Response remain PEC-free even with PEC on.

## 3. Test alert handling

Hold `ALERT_BUTTON1` for more than 1 ms. Expect ALERT to go low. The first Alert Response read at `0x0C` should return `0xB4` and clear the alert. A second read should receive an address NACK. Release the button before triggering another alert.

## 4. Inject faults over UART

With power off, bridge pins 5 and 6 of H9. Connect USB1 to the PC and power the board normally. Open the USB serial port at **115200 baud, 8N1, no flow control**. Select binary or hex send mode. Send the actual bytes in one burst, without ASCII conversion, CR or LF. The board sends no reply.

Wait for UART transmission to finish before starting the test. The **next START** consumes the command, even if it comes from a background address scan. A repeated START keeps the same fault. The fault fires at most once and expires at STOP even if the target was missed.

| Bytes to send | Effect |
|---|---|
| `F1 POS_H POS_L` | NACK a byte received by the board and discard the pending write. Positions acknowledged by the master have no effect. |
| `F2` | Flip bit 0 of the first PEC sent by the board. Turn on PEC and use a read. |
| `F3 POS_H POS_L BIT` | Extend SCL low by 100 ms before the selected bit. The master may time out. |

Count eligible bytes (`fibyte`) from zero, high position byte first. Count command bytes, block counts, data, PEC and padding in bus order across repeated STARTs. Each extended command byte counts separately. Skip addresses, other devices and Alert Response. Quick Command has no target. For `BIT`, use `07` through `00` for D7 through D0, or `0F` for ACK/NACK.

### Try one fault at a time

- **NACK** — With PEC off, use Send Byte to store `0xA5`. Send `F1 00 00` over UART, then try to store `0x3C`. Expect a data NACK. Receive Byte should still return `0xA5`.
- **Bad PEC** — Turn on PEC and store `0xA5` with Send Byte. Send `F2` over UART, then issue Receive Byte. Expect a host PEC error. LED5 should remain unchanged.
- **Timeout** — Send `F3 00 02 0F` over UART, then issue a standard Block Write. The board stretches SCL by 100 ms at the first data byte's ACK. Check the host timeout and retry behavior.

A new valid command replaces the pending one. An idle gap of 2 ms or more or a stop-bit error discards an incomplete command. Invalid or incomplete commands leave an earlier valid command pending. Reset cancels injection.

## 5. Check error indicators

Check LED5 and LED6 after STOP. Both errors can occur together and remain indicated until reset. Press `RST_BUTTON1` while the bus is idle to clear them, then rewrite the test data.

| Indicator | What to check |
|---|---|
| LED5 · PEC | Check that the host and board agree on PEC. A write with an incorrect PEC can receive an ACK but will not update stored data. |
| LED6 · Data count | Check the command's read number and the block write length. A short read or a full extra padding byte triggers this error. Skipping only the PEC does not. |

A truncated Block Write that also qualifies as a legal Write Word can update data without triggering LED6. Verify the stored data when testing truncated writes.
