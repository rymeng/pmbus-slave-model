# PMBus Slave Model

[English](README.md) · [中文使用手册](doc/manual_chn.md) · **[开源协议 GPL-3.0-or-later](LICENSE)**

PMBus Slave Model 是一套用于验证 PMBus 主机通信可靠性的 FPGA 从机模型。主机可以向指定命令码写入已知数据，再读回并比对，从而验证数据传输。还可以主动触发从机告警，或在指定的通信环节注入故障，检查主机的异常处理和恢复行为。

模型用存储区模拟命令的读写行为，不执行电源控制，也不采集实际电压、电流或温度。仓库包含 SystemVerilog 源码、仿真用例、Vivado 工程以及 AC7Z020 底板的设计和生产文件。

| 工作内容 | 建议从这里开始 |
|---|---|
| 软件开发与验证 | 已拿到配置好 FPGA 的板卡时，按[使用手册](doc/manual_chn.md)第 1–3 节检查板卡，再按第 4–10 节设计测试 |
| FPGA 开发 | 打开 [Vivado 工程](pmbus-slave-model.xpr)，参阅[生成和加载比特流](#生成和加载比特流) |
| PCB 设计与制板 | 查看[底板工程](hardware/ac7z020-base-board/)和[生产文件](#底板与生产文件)，核对版本与接口电平 |

## 模型支持的测试

| 测试内容 | 模型行为 |
|---|---|
| 基本通信 | 支持 Quick Command、PEC、地址掩码和扩展命令模式 |
| 数据读写 | Byte 存储区用于 Send Byte 和 Receive Byte。Cmd 按 8 位命令码寻址，每个地址可存 255 字节。ExtCmd 按 16 位命令码寻址，每个地址可存 2 字节 |
| 组合操作 | Process Call 和 Block Process Call 在同一次传输中读回写入的数据。Group Command 只接受首条匹配本机的写消息。若该消息有效，则在 STOP 时提交，否则不写入 |
| 从机告警 | 通过按键或 `AEVT` 输入的下降沿触发告警，主机通过 Alert Response 查询告警来源 |
| 故障报告 | PEC 错误和数据帧数量错误分别点亮 LED5、LED6，并拉低对应的 `PECERR`、`CNTERR` 引脚 |
| 故障注入 | 通过 UART 注入 NACK、PEC 错误或 100 ms 的时钟拉伸，验证主机的超时处理。指令格式见手册第 10 节 |

**普通读取返回的数据长度由该地址的读取次数决定。** 例如，成功写入某个 Cmd 地址后，第 1–8 次使用 Read Byte，第 9–16 次使用 Read Word，第 17 次开始使用 Block Read。不同地址独立计数。完整的循环规则和 Process Call 对计数的影响见手册第 6、7 节。

## 首次上板检查

1. **断电后调整跳帽。** 核对 FPGA 配置所用的 I/O 标准、底板 `VCCIO` 和主机上拉电压。`VCCIO` 和三组 LED 限流电阻跳帽必须统一选择 1.8 V 或 3.3 V。按板上丝印确认实际档位。
2. 为 V1.1 底板接入 12 V 直流电源。FPGA 配置完成后，确认 LED7 每秒闪烁一次，LED5 和 LED6 熄灭。**心跳异常时停止使用，联系 FPGA 工程师。**
3. 核对主机地址、PEC 和扩展命令配置后再通信。

**例：** 将 `PMBus Config` 中的 PEC、ExtCmd 和全部 AddrMsk 位设为 `0`。主机向 7 位地址 `0x5A` 发送 Send Byte，写入 `0xA5`，随后执行 Receive Byte，预期读回 `0xA5`。本例会覆盖 Byte 存储区的 Byte#0。

## FPGA 工程

工程使用 Vivado 2025.2.1，目标器件为 `xc7z020clg400-2`，顶层模块为 `top`，输入时钟为 50 MHz。设计仅使用 Zynq 的 PL 部分，无需运行 PS 端软件。

| 路径 | 内容 |
|---|---|
| [rtl/](pmbus-slave-model.srcs/rtl/) | [top.sv](pmbus-slave-model.srcs/rtl/top.sv) 连接总线采样、协议核心、执行模型、存储区、告警和故障注入模块 |
| [constraint/](pmbus-slave-model.srcs/constraint/) | [引脚与电平](pmbus-slave-model.srcs/constraint/pin/pin.xdc)、[时序约束](pmbus-slave-model.srcs/constraint/timing/timing.xdc)和[检查豁免](pmbus-slave-model.srcs/constraint/waiver/waiver.xdc) |
| [verification/](pmbus-slave-model.srcs/verification/) | 公共 PMBus 主机模型和仿真用例，尚未完成人工审查 |
| [scripts/](pmbus-slave-model.scripts/) | 批量构建和工作区清理脚本。清理脚本会删除保留名单以外的文件，使用前请检查名单 |

### 生成和加载比特流

仓库中的 `pin.xdc` 使用 `LVCMOS18`。若目标板使用 3.3 V 总线，先核对对应 I/O Bank 的供电和引脚约束，按实际硬件调整约束并重新生成比特流。

在可调用 `vivado` 的 PowerShell 中，从仓库根目录运行以下命令。

```powershell
./pmbus-slave-model.scripts/build/build.ps1
```

[构建脚本](pmbus-slave-model.scripts/build/build.tcl)会重置 `synth_1` 和 `impl_1`，依次执行综合、实现和比特流生成。成功后，终端的 `Bitstream:` 行会显示 `pmbus-slave-model.runs/impl_1/` 下的 `.bit` 文件路径。检查时序和 DRC 报告后，通过 Vivado Hardware Manager 连接 JTAG，选择目标器件并用 **Program Device** 加载该文件。

## 底板与生产文件

[AC7Z020 底板](hardware/ac7z020-base-board/)的设计源文件与生产文件分开存放。修改设计时从[工程文件](hardware/ac7z020-base-board/ac7z020-base-board.eprj3)进入，保持原有目录结构。

| 用途 | 文件 |
|---|---|
| 核对连接与布局 | [原理图](hardware/ac7z020-base-board/sch/Schematic/) · [PCB](hardware/ac7z020-base-board/pcb/PCB.epcb2) · [面板](hardware/ac7z020-base-board/panel/Panel.epan2) |
| 制作和装配 V1.1 底板 | [Gerber V1.1](hardware/ac7z020-base-board/gerber/gerber-v1.1.zip) · [BOM V1.1](hardware/ac7z020-base-board/bom/bom-v1.1.xlsx) |

制板前核对底板版本、核心板连接器引脚和 FPGA 引脚约束。`gerber/` 中还保留了 V1.0 归档，制作 V1.1 底板时请使用表中同版本的文件。

## 开源协议

本项目采用 **GNU 通用公共许可证第 3 版或后续版本（GPL-3.0-or-later）**。使用、修改和再分发本项目时，请遵守 [LICENSE](LICENSE) 中的许可条款。
