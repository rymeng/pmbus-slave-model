# PMBus Slave Model

[简体中文](README_CHN.md) · [User manual](doc/manual.md) · **[GPL-3.0-or-later](LICENSE)**

PMBus Slave Model is an FPGA-based slave for validating PMBus host communication. Write known data to a command address and read it back to check data integrity. Trigger a slave alert or inject a fault at a selected point in a transfer to exercise host error handling and recovery.

The model stores data in memory to emulate command responses. It performs no power regulation and measures no physical voltage, current or temperature. This repository includes SystemVerilog sources, simulation tests, a Vivado project and the design and manufacturing files for the AC7Z020 base board.

| Task | Where to start |
|---|---|
| Host software development and validation | With a programmed board, follow Sections 1–3 of the [user manual](doc/manual.md) for setup and checks. Use Sections 4–10 to plan tests |
| FPGA development | Open the [Vivado project](pmbus-slave-model.xpr) and review the [build instructions](#build-and-load-the-bitstream) |
| PCB design and fabrication | Review the [base board project](hardware/ac7z020-base-board/) and [manufacturing files](#base-board-and-manufacturing-files). Check the revision and interface voltages |

## What you can test

| Test | Model behavior |
|---|---|
| Basic communication | Supports Quick Command, PEC, address masking and extended commands |
| Data storage | Byte memory supports Send Byte and Receive Byte. Cmd memory stores up to 255 bytes per 8-bit command code. ExtCmd memory stores two bytes per 16-bit command code |
| Combined operations | Process Call and Block Process Call return the data written in the same transfer. Group Command commits the first matching write at STOP if valid. Later duplicate addresses cannot overwrite it |
| Slave alerts | Press the button or apply a falling edge to `AEVT`. Use Alert Response to identify the alert source |
| Fault reporting | A PEC error lights LED5 and pulls `PECERR` low. A data frame count error lights LED6 and pulls `CNTERR` low |
| Fault injection | Send binary UART commands to inject a NACK, corrupt a PEC or stretch SCL for 100 ms to test host timeouts. See Section 10 of the manual for command formats |

**The ordinary read count at each command address determines the response length.** For example, after a successful write to a Cmd address, use Read Byte for reads 1–8, Read Word for reads 9–16 and Block Read starting at read 17. Each address has its own count. Sections 6 and 7 of the manual describe the full cycles and how Process Call affects the count.

## First board check

1. **Power off before changing jumpers.** Check the FPGA I/O standard, board `VCCIO` and host pull-up voltage together. Set `VCCIO` and all three LED resistor selectors to the same voltage, either 1.8 V or 3.3 V. Verify the actual settings against the board labels.
2. Supply 12 V DC to the V1.1 base board. After FPGA configuration, check that LED7 blinks once per second and LED5 and LED6 are off. **If the heartbeat is abnormal, stop and contact the FPGA engineer.**
3. Check that the host address, PEC and extended command settings match the board before communicating.

**Example:** Set PEC, ExtCmd and all AddrMsk bits in `PMBus Config` to `0`. At the 7-bit address `0x5A`, write `0xA5` with Send Byte and then issue Receive Byte. Expect `0xA5`. This example overwrites Byte#0 in Byte memory.

## FPGA project

The project uses Vivado 2025.2.1 and targets `xc7z020clg400-2`. The top-level module `top` takes a 50 MHz input clock. The design uses only the Zynq programmable logic (PL) and requires no processing system (PS) software.

| Path | Contents |
|---|---|
| [rtl/](pmbus-slave-model.srcs/rtl/) | [top.sv](pmbus-slave-model.srcs/rtl/top.sv) integrates the bus sampler, protocol core, executing model, memory, alert handling and fault injection |
| [constraint/](pmbus-slave-model.srcs/constraint/) | [Pins and I/O standards](pmbus-slave-model.srcs/constraint/pin/pin.xdc), [timing constraints](pmbus-slave-model.srcs/constraint/timing/timing.xdc) and [waivers](pmbus-slave-model.srcs/constraint/waiver/waiver.xdc) |
| [verification/](pmbus-slave-model.srcs/verification/) | Shared PMBus master model and testbenches. Human review is pending |
| [scripts/](pmbus-slave-model.scripts/) | Batch build and workspace cleanup scripts. Review the cleanup script before running it because it deletes files outside its keep list |

### Build and load the bitstream

The checked-in `pin.xdc` uses `LVCMOS18`. For a 3.3 V bus, verify the relevant I/O bank supply and pin assignments, adapt the constraints to the hardware and rebuild the bitstream.

Run this command from the repository root in PowerShell with `vivado` on your path.

```powershell
./pmbus-slave-model.scripts/build/build.ps1
```

The [build script](pmbus-slave-model.scripts/build/build.tcl) resets `synth_1` and `impl_1`, runs synthesis and implementation, and generates the bitstream. On success, the `Bitstream:` line prints the path to the `.bit` file under `pmbus-slave-model.runs/impl_1/`. Review the timing and DRC reports. In Vivado Hardware Manager, connect over JTAG, select the target device and load the file with **Program Device**.

## Base board and manufacturing files

The [AC7Z020 base board directory](hardware/ac7z020-base-board/) contains editable design sources and manufacturing outputs. To edit the board, open the [project file](hardware/ac7z020-base-board/ac7z020-base-board.eprj3) with the directory structure intact.

| Task | Files |
|---|---|
| Review connectivity and layout | [Schematic](hardware/ac7z020-base-board/sch/Schematic/) · [PCB](hardware/ac7z020-base-board/pcb/PCB.epcb2) · [Panel](hardware/ac7z020-base-board/panel/Panel.epan2) |
| Fabricate and assemble V1.1 | [Gerber V1.1](hardware/ac7z020-base-board/gerber/gerber-v1.1.zip) · [BOM V1.1](hardware/ac7z020-base-board/bom/bom-v1.1.xlsx) |

Before fabrication, check the board revision and compare the module connector pinout with the FPGA pin constraints. The `gerber/` directory also contains a V1.0 archive. Use the matching V1.1 files linked above for a V1.1 build.

## License

This project is open source under the **GNU General Public License, version 3 or later (GPL-3.0-or-later)**. See [LICENSE](LICENSE) for the terms governing use, modification and redistribution.
