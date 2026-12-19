# @file    waiver.xdc
# @author  Rainer Yutai Meng
# @license GPL-3.0-or-later

create_waiver \
    -type        DRC \
    -id          ZPS7-1 \
    -description {This design uses only programmable logic and does not instantiate the Zynq processing system.}

create_waiver \
    -type        METHODOLOGY \
    -id          SYNTH-6 \
    -description {These single-cycle read paths meet setup and hold at 50 MHz. Recheck after routing.} \
    -objects     [get_cells {
        pmbus_exec_instance/cmd_mem_instance/cmd_mem_reg_1_0
        pmbus_exec_instance/cmd_mem_instance/cmd_mem_reg_1_1
        pmbus_exec_instance/cmd_mem_instance/cmd_mem_reg_1_2
        pmbus_exec_instance/cmd_mem_instance/cmd_mem_reg_1_3
        pmbus_exec_instance/cmd_mem_instance/cmd_mem_reg_1_4
        pmbus_exec_instance/cmd_mem_instance/cmd_mem_reg_1_5
        pmbus_exec_instance/cmd_mem_instance/cmd_mem_reg_1_6
        pmbus_exec_instance/cmd_mem_instance/cmd_mem_reg_1_7

        pmbus_exec_instance/cmd_txmsg_cnt_mem_instance/cmd_txmsg_cnt_mem_reg

        pmbus_exec_instance/extcmd_mem_instance/extcmd_mem_reg_1_0
        pmbus_exec_instance/extcmd_mem_instance/extcmd_mem_reg_1_1
        pmbus_exec_instance/extcmd_mem_instance/extcmd_mem_reg_1_2
        pmbus_exec_instance/extcmd_mem_instance/extcmd_mem_reg_1_3
        pmbus_exec_instance/extcmd_mem_instance/extcmd_mem_reg_1_4
        pmbus_exec_instance/extcmd_mem_instance/extcmd_mem_reg_1_5
        pmbus_exec_instance/extcmd_mem_instance/extcmd_mem_reg_1_6
        pmbus_exec_instance/extcmd_mem_instance/extcmd_mem_reg_1_7
        pmbus_exec_instance/extcmd_mem_instance/extcmd_mem_reg_3_0
        pmbus_exec_instance/extcmd_mem_instance/extcmd_mem_reg_3_1
        pmbus_exec_instance/extcmd_mem_instance/extcmd_mem_reg_3_2
        pmbus_exec_instance/extcmd_mem_instance/extcmd_mem_reg_3_3
        pmbus_exec_instance/extcmd_mem_instance/extcmd_mem_reg_3_4
        pmbus_exec_instance/extcmd_mem_instance/extcmd_mem_reg_3_5
        pmbus_exec_instance/extcmd_mem_instance/extcmd_mem_reg_3_6
        pmbus_exec_instance/extcmd_mem_instance/extcmd_mem_reg_3_7

        pmbus_exec_instance/extcmd_txmsg_cnt_mem_instance/extcmd_txmsg_cnt_mem_reg_1_0
        pmbus_exec_instance/extcmd_txmsg_cnt_mem_instance/extcmd_txmsg_cnt_mem_reg_1_1
        pmbus_exec_instance/extcmd_txmsg_cnt_mem_instance/extcmd_txmsg_cnt_mem_reg_1_2
        pmbus_exec_instance/extcmd_txmsg_cnt_mem_instance/extcmd_txmsg_cnt_mem_reg_1_3
    }]
