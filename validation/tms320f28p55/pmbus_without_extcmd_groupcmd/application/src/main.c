#include "main.h"

__interrupt void pmbusa_isr(void);
__interrupt void xint1_isr(void);
__interrupt void xint2_isr(void);

static const uint32_t group_command_order_table[6UL][GROUP_COMMAND_MSG_NUM] = {
    {PMBUS_SLAVE_ADDR, M24C02_CHIPA_ADDR, M24C02_CHIPB_ADDR},
    {PMBUS_SLAVE_ADDR, M24C02_CHIPB_ADDR, M24C02_CHIPA_ADDR},
    {M24C02_CHIPA_ADDR, PMBUS_SLAVE_ADDR, M24C02_CHIPB_ADDR},
    {M24C02_CHIPB_ADDR, PMBUS_SLAVE_ADDR, M24C02_CHIPA_ADDR},
    {M24C02_CHIPA_ADDR, M24C02_CHIPB_ADDR, PMBUS_SLAVE_ADDR},
    {M24C02_CHIPB_ADDR, M24C02_CHIPA_ADDR, PMBUS_SLAVE_ADDR},
};

static volatile uint32_t tx_buf[TX_BUF_SIZE] = {0UL};
static volatile uint32_t tx_len = 0UL;
static volatile uint32_t tx_pos = 0UL;
static volatile uint32_t rx_buf[RX_BUF_SIZE] = {0UL};
static volatile uint32_t rx_pos = 0UL;

static volatile bool end_of_message = false;

static volatile bool alert_event = false;

static volatile bool group_command_enabled = false;
static volatile bool group_command_next_msg_req = false;

static volatile bool nack = false;
static volatile bool scl_low_timeout = false;
static volatile bool scl_high_timeout = false;
static volatile bool rx_pec_valid = false;
static volatile bool pec_err = false;
static volatile bool data_cnt_err = false;

void main(void)
{
    device_ti_ramfunc_init();
    device_interrupt_subsystem_init();
    board_clk_init();
    board_print_sci_init();

    /* Configure PMBUSA IO */
    GPIO_setPinConfig(GPIO_15_PMBUSA_SCL);
    GPIO_setPadConfig(15UL, GPIO_PIN_TYPE_PULLUP);
    GPIO_setQualificationMode(15UL, GPIO_QUAL_ASYNC);
    GPIO_setAnalogMode(15UL, GPIO_ANALOG_DISABLED);

    GPIO_setPinConfig(GPIO_14_PMBUSA_SDA);
    GPIO_setPadConfig(14UL, GPIO_PIN_TYPE_PULLUP);
    GPIO_setQualificationMode(14UL, GPIO_QUAL_ASYNC);
    GPIO_setAnalogMode(14UL, GPIO_ANALOG_DISABLED);

    GPIO_setPinConfig(GPIO_37_PMBUSA_ALERT);
    GPIO_setQualificationMode(37UL, GPIO_QUAL_ASYNC);
    GPIO_setAnalogMode(37UL, GPIO_ANALOG_DISABLED);

    GPIO_setPinConfig(GPIO_35_PMBUSA_CTL);
    GPIO_setQualificationMode(35UL, GPIO_QUAL_ASYNC);
    GPIO_setAnalogMode(35UL, GPIO_ANALOG_DISABLED);

    /* Configure fault report IO */
    GPIO_setPinConfig(GPIO_18_GPIO18);
    GPIO_setPadConfig(PEC_ERR_PIN, GPIO_PIN_TYPE_PULLUP);
    GPIO_setQualificationMode(PEC_ERR_PIN, GPIO_QUAL_ASYNC);
    GPIO_setAnalogMode(PEC_ERR_PIN, GPIO_ANALOG_DISABLED);
    GPIO_setDirectionMode(PEC_ERR_PIN, GPIO_DIR_MODE_IN);

    GPIO_setPinConfig(GPIO_19_GPIO19);
    GPIO_setPadConfig(DATA_CNT_ERR_PIN, GPIO_PIN_TYPE_PULLUP);
    GPIO_setQualificationMode(DATA_CNT_ERR_PIN, GPIO_QUAL_ASYNC);
    GPIO_setAnalogMode(DATA_CNT_ERR_PIN, GPIO_ANALOG_DISABLED);
    GPIO_setDirectionMode(DATA_CNT_ERR_PIN, GPIO_DIR_MODE_IN);

    /* Configure fault report XINT */
    EALLOW;
    HWREGH(INPUTXBAR_BASE + XBAR_O_INPUT4SELECT) = PEC_ERR_PIN;
    HWREGH(INPUTXBAR_BASE + XBAR_O_INPUT5SELECT) = DATA_CNT_ERR_PIN;
    EDIS;
    HWREGH(XINT_BASE + XINT_O_1CR) &= ~XINT_1CR_POLARITY_M;
    HWREGH(XINT_BASE + XINT_O_1CR) |= XINT_1CR_ENABLE;
    HWREGH(XINT_BASE + XINT_O_2CR) &= ~XINT_2CR_POLARITY_M;
    HWREGH(XINT_BASE + XINT_O_2CR) |= XINT_2CR_ENABLE;

    /* Interrupt */
    Interrupt_register(INT_PMBUSA, &pmbusa_isr);
    Interrupt_register(INT_XINT1, &xint1_isr);
    Interrupt_register(INT_XINT2, &xint2_isr);
    Interrupt_enable(INT_PMBUSA);
    Interrupt_enable(INT_XINT1);
    Interrupt_enable(INT_XINT2);

    /* Enable PMBUSA */
    SysCtl_enablePeripheral(SYSCTL_PERIPH_CLK_PMBUSA);
    asm(" RPT #5 || NOP");

    /* Calculate PMBUSA FSM clock divider */
    uint32_t pmbusa_clk_div = sysclk_rate_hz / 10000000UL;
    if (pmbusa_clk_div > 0UL) {
        pmbusa_clk_div -= 1UL;
    }
    if (pmbusa_clk_div > 0x1FUL) {
        pmbusa_clk_div = 0x1FUL;
    }

    /* Reset PMBUSA */
    EALLOW;
    HWREG(PMBUSA_BASE + PMBUS_O_PMBCTRL) |= PMBUS_PMBCTRL_RESET;

    /* Set PMBUSA FSM clock divider */
    HWREG(PMBUSA_BASE + PMBUS_O_PMBCTRL) &= ~PMBUS_PMBCTRL_CLKDIV_M;
    HWREG(PMBUSA_BASE + PMBUS_O_PMBCTRL) |= (pmbusa_clk_div << PMBUS_PMBCTRL_CLKDIV_S);

    /* Enable master mode */
    HWREG(PMBUSA_BASE + PMBUS_O_PMBCTRL) &= ~PMBUS_PMBCTRL_TARGET_EN;
    HWREG(PMBUSA_BASE + PMBUS_O_PMBCTRL) |= PMBUS_PMBCTRL_CONTROLLER_EN;

    /* Release PMBUSA */
    HWREG(PMBUSA_BASE + PMBUS_O_PMBCTRL) &= ~PMBUS_PMBCTRL_RESET;
    EDIS;

    /* Clear PMBUSA status */
    (void)HWREG(PMBUSA_BASE + PMBUS_O_PMBSTS);

    /* Enable PMBUSA interrupt sources */
    EALLOW;
    HWREG(PMBUSA_BASE + PMBUS_O_PMBINTM) &= ~PMBUS_PMBINTM_BUS_LOW_TIMEOUT;
    HWREG(PMBUSA_BASE + PMBUS_O_PMBINTM) &= ~PMBUS_PMBINTM_CLK_HIGH_DETECT;
    HWREG(PMBUSA_BASE + PMBUS_O_PMBINTM) &= ~PMBUS_PMBINTM_DATA_READY;
    HWREG(PMBUSA_BASE + PMBUS_O_PMBINTM) &= ~PMBUS_PMBINTM_DATA_REQUEST;
    HWREG(PMBUSA_BASE + PMBUS_O_PMBINTM) &= ~PMBUS_PMBINTM_EOM;
    HWREG(PMBUSA_BASE + PMBUS_O_PMBINTM) &= ~PMBUS_PMBINTM_ALERT;
    EDIS;
    EINT;

    uint32_t xfer_round = 0UL;
    uint32_t test_round = 0UL;
    uint32_t failure_cnt = 0UL;

    printf("TestRound,XferRound,XferType,Command,Result,FailType,FailTotalCnt\r\n");

    while (1U) {
        uint32_t pmbusa_txbuf = 0UL;

        ++test_round;
        printf("%08lu,", test_round);

        /* Refresh transfer round */
        ++xfer_round;
        printf("%08lu,", xfer_round);

        /* Generate master-write transfer type */
        enum write_xfer_type write_xfer = (enum write_xfer_type)(rand() % WRITE_XFER_TYPE_NUM);
        switch (write_xfer) {
            case SEND_BYTE: {
                printf("Send Byte,");
                break;
            }

            case WRITE_BYTE: {
                printf("Write Byte,");
                break;
            }

            case WRITE_WORD: {
                printf("Write Word,");
                break;
            }

            case BLOCK_WRITE: {
                printf("Block Write,");
                break;
            }

            case PROCESS_CALL: {
                printf("Process Call,");
                break;
            }

            case BLOCK_PROCESS_CALL: {
                printf("Block Process Call,");
                break;
            }

            case GROUP_COMMAND_SEND_BYTE: {
                printf("Group Command (Send Byte),");
                break;
            }

            case GROUP_COMMAND_WRITE_BYTE: {
                printf("Group Command (Write Byte),");
                break;
            }

            case GROUP_COMMAND_WRITE_WORD: {
                printf("Group Command (Write Word),");
                break;
            }

            case GROUP_COMMAND_BLOCK_WRITE: {
                printf("Group Command (Block Write),");
                break;
            }

            default: {
                break;
            }
        }

        /* Generate command */
        uint32_t command = rand() & 0xFFUL;
        if (write_xfer == SEND_BYTE || write_xfer == GROUP_COMMAND_SEND_BYTE) {
            printf(",");
        } else {
            printf("0x%02lX,", command);
        }

        /* Generate data length */
        uint32_t write_xfer_data_len = 0UL;
        switch (write_xfer) {
            case SEND_BYTE: {
                write_xfer_data_len = 1UL;
                break;
            }

            case GROUP_COMMAND_SEND_BYTE: {
                write_xfer_data_len = 1UL;
                break;
            }

            case WRITE_BYTE: {
                write_xfer_data_len = 1UL;
                break;
            }

            case GROUP_COMMAND_WRITE_BYTE: {
                write_xfer_data_len = 1UL;
                break;
            }

            case WRITE_WORD: {
                write_xfer_data_len = 2UL;
                break;
            }

            case GROUP_COMMAND_WRITE_WORD: {
                write_xfer_data_len = 2UL;
                break;
            }

            case PROCESS_CALL: {
                write_xfer_data_len = 2UL;
                break;
            }

            case BLOCK_WRITE: {
                write_xfer_data_len = 3UL + (rand() % 253U);
                break;
            }

            case GROUP_COMMAND_BLOCK_WRITE: {
                write_xfer_data_len = 3UL + (rand() % 253U);
                break;
            }

            case BLOCK_PROCESS_CALL: {
                write_xfer_data_len = 3UL + (rand() % 253U);
                break;
            }

            default: {
                break;
            }
        }

        /* Clear TX buffer & RX buffer bytes position */
        tx_pos = 0UL;
        rx_pos = 0UL;

        /* Clear events */
        end_of_message = false;
        nack = false;
        scl_low_timeout = false;
        scl_high_timeout = false;
        pec_err = false;
        data_cnt_err = false;

        bool write_xfer_passed = false;

        switch (write_xfer) {
            case SEND_BYTE: {
                /* Load TX-buffer */
                tx_buf[0UL] = rand() & 0xFFUL;
                tx_len = 1UL;

                /* Load PMBUSA PMBTXBUF firstly */
                HWREG(PMBUSA_BASE + PMBUS_O_PMBTXBUF) = tx_buf[0UL];
                tx_pos += 1UL;

                /* Start master-write transfer */
                HWREG(PMBUSA_BASE + PMBUS_O_PMBCCR) = PMBUS_PMBCCR_PEC_ENA
                    | (0x1UL << PMBUS_PMBCCR_BYTE_COUNT_S)
                    | (PMBUS_SLAVE_ADDR << PMBUS_PMBCCR_TARGET_ADDR_S);

                /* Wait for EOM or fault */
                while (1U) {
                    /* EOM */
                    if (end_of_message) {
                        break;
                    }

                    /* Master-report fault detected */
                    if (nack || scl_low_timeout || scl_high_timeout) {
                        break;
                    }

                    /* Slave-report fault reported */
                    if (pec_err || data_cnt_err) {
                        break;
                    }
                }

                /* Determine */
                write_xfer_passed = end_of_message
                    && !nack && !scl_low_timeout && !scl_high_timeout && !pec_err && !data_cnt_err;

                if (write_xfer_passed) {
                    printf("PASS,");
                    printf("OK,");
                    printf("%08lu\r\n", failure_cnt);
                } else {
                    printf("FAIL,");

                    /* Refresh failure counter */
                    ++failure_cnt;

                    /* Report fail type */
                    if (nack) {
                        printf("NACK,");
                    } else if (pec_err) {
                        printf("PEC Error,");
                    } else if (data_cnt_err) {
                        printf("Data Cnt Error,");
                    } else if (scl_low_timeout) {
                        printf("SCL Low Timeout,");
                    } else if (scl_high_timeout) {
                        printf("SCL High Timeout,");
                    } else {
                        printf("Data Mismatch,");
                    }
                    printf("%08lu\r\n", failure_cnt);
                }
                break;
            }

            case WRITE_BYTE: {
                /* Load TX-buffer */
                tx_buf[0UL] = command;
                tx_buf[1UL] = rand() & 0xFFUL;
                tx_len = 2UL;

                /* Load command and data in one register write */
                pmbusa_txbuf = (tx_buf[0UL] & 0xFFUL) | ((tx_buf[1UL] & 0xFFUL) << 8UL);
                HWREG(PMBUSA_BASE + PMBUS_O_PMBTXBUF) = pmbusa_txbuf;
                tx_pos += 2UL;

                /* Start master-write transfer */
                HWREG(PMBUSA_BASE + PMBUS_O_PMBCCR) = PMBUS_PMBCCR_PEC_ENA
                    | PMBUS_PMBCCR_CMD_ENA
                    | (1UL << PMBUS_PMBCCR_BYTE_COUNT_S)
                    | (PMBUS_SLAVE_ADDR << PMBUS_PMBCCR_TARGET_ADDR_S);

                /* Wait for EOM or fault */
                while (1U) {
                    /* EOM */
                    if (end_of_message) {
                        break;
                    }

                    /* Master-report fault detected */
                    if (nack || scl_low_timeout || scl_high_timeout) {
                        break;
                    }

                    /* Slave-report fault reported */
                    if (pec_err || data_cnt_err) {
                        break;
                    }
                }

                /* Determine */
                write_xfer_passed = end_of_message
                    && !nack && !scl_low_timeout && !scl_high_timeout && !pec_err && !data_cnt_err;

                if (!write_xfer_passed) {
                    printf("FAIL,");

                    /* Refresh failure counter */
                    ++failure_cnt;

                    /* Report fail type */
                    if (nack) {
                        printf("NACK,");
                    } else if (pec_err) {
                        printf("PEC Error,");
                    } else if (data_cnt_err) {
                        printf("Data Cnt Error,");
                    } else if (scl_low_timeout) {
                        printf("SCL Low Timeout,");
                    } else if (scl_high_timeout) {
                        printf("SCL High Timeout,");
                    } else {
                        printf("Data Mismatch,");
                    }
                    printf("%08lu\r\n", failure_cnt);
                } else {
                    printf("PASS,");
                    printf("OK,");
                    printf("%08lu\r\n", failure_cnt);
                }
                break;
            }

            case WRITE_WORD: {
                /* Load TX-buffer */
                tx_buf[0UL] = command;
                tx_buf[1UL] = rand() & 0xFFUL;
                tx_buf[2UL] = rand() & 0xFFUL;
                tx_len = 3UL;

                /* Load command and data in one register write */
                pmbusa_txbuf = (tx_buf[0UL] & 0xFFUL)
                    | ((tx_buf[1UL] & 0xFFUL) << 8UL)
                    | ((tx_buf[2UL] & 0xFFUL) << 16UL);
                HWREG(PMBUSA_BASE + PMBUS_O_PMBTXBUF) = pmbusa_txbuf;
                tx_pos += 3UL;

                /* Start master-write transfer */
                HWREG(PMBUSA_BASE + PMBUS_O_PMBCCR) = PMBUS_PMBCCR_PEC_ENA
                    | PMBUS_PMBCCR_CMD_ENA
                    | (2UL << PMBUS_PMBCCR_BYTE_COUNT_S)
                    | (PMBUS_SLAVE_ADDR << PMBUS_PMBCCR_TARGET_ADDR_S);

                /* Wait for EOM or fault */
                while (1U) {
                    /* EOM */
                    if (end_of_message) {
                        break;
                    }

                    /* Master-report fault detected */
                    if (nack || scl_low_timeout || scl_high_timeout) {
                        break;
                    }

                    /* Slave-report fault reported */
                    if (pec_err || data_cnt_err) {
                        break;
                    }
                }

                /* Determine */
                write_xfer_passed =
                    end_of_message
                    && !nack && !scl_low_timeout && !scl_high_timeout
                    && !pec_err && !data_cnt_err;

                if (!write_xfer_passed) {
                    printf("FAIL,");

                    /* Refresh failure counter */
                    ++failure_cnt;

                    /* Report fail type */
                    if (nack) {
                        printf("NACK,");
                    } else if (pec_err) {
                        printf("PEC Error,");
                    } else if (data_cnt_err) {
                        printf("Data Cnt Error,");
                    } else if (scl_low_timeout) {
                        printf("SCL Low Timeout,");
                    } else if (scl_high_timeout) {
                        printf("SCL High Timeout,");
                    } else {
                        printf("Data Mismatch,");
                    }
                    printf("%08lu\r\n", failure_cnt);
                } else {
                    printf("PASS,");
                    printf("OK,");
                    printf("%08lu\r\n", failure_cnt);
                }
                break;
            }

            case BLOCK_WRITE: {
                /* Load TX-buffer */
                tx_buf[0UL] = command;
                for (uint32_t j = 0UL; j < write_xfer_data_len; ++j) {
                    tx_buf[1UL + j] = rand() & 0xFFUL;
                }
                tx_len = write_xfer_data_len + 1UL;

                /* Load PMBUSA PMBTXBUF firstly */
                pmbusa_txbuf = 0UL;
                for (uint32_t i = 0UL; i < 4UL; ++i) {
                    pmbusa_txbuf |= (tx_buf[tx_pos] & 0xFFUL) << (i << 3UL);
                    ++tx_pos;
                }
                HWREG(PMBUSA_BASE + PMBUS_O_PMBTXBUF) = pmbusa_txbuf;

                /* Start master-write transfer */
                HWREG(PMBUSA_BASE + PMBUS_O_PMBCCR) = PMBUS_PMBCCR_PEC_ENA
                    | PMBUS_PMBCCR_CMD_ENA
                    | (write_xfer_data_len << PMBUS_PMBCCR_BYTE_COUNT_S)
                    | (PMBUS_SLAVE_ADDR << PMBUS_PMBCCR_TARGET_ADDR_S);

                /* Wait for EOM or fault */
                while (1U) {
                    /* EOM */
                    if (end_of_message) {
                        break;
                    }

                    /* Master-report fault detected */
                    if (nack || scl_low_timeout || scl_high_timeout) {
                        break;
                    }

                    /* Slave-report fault reported */
                    if (pec_err || data_cnt_err) {
                        break;
                    }
                }

                /* Determine */
                write_xfer_passed = end_of_message
                    && !nack && !scl_low_timeout && !scl_high_timeout && !pec_err && !data_cnt_err;

                if (!write_xfer_passed) {
                    printf("FAIL,");

                    /* Refresh failure counter */
                    ++failure_cnt;

                    /* Report fail type */
                    if (nack) {
                        printf("NACK,");
                    } else if (pec_err) {
                        printf("PEC Error,");
                    } else if (data_cnt_err) {
                        printf("Data Cnt Error,");
                    } else if (scl_low_timeout) {
                        printf("SCL Low Timeout,");
                    } else if (scl_high_timeout) {
                        printf("SCL High Timeout,");
                    } else {
                        printf("Data Mismatch,");
                    }
                    printf("%08lu\r\n", failure_cnt);
                } else {
                    printf("PASS,");
                    printf("OK,");
                    printf("%08lu\r\n", failure_cnt);
                }
                break;
            }

            case PROCESS_CALL: {
                /* Load TX-buffer */
                tx_buf[0UL] = command;
                tx_buf[1UL] = rand() & 0xFFUL;
                tx_buf[2UL] = rand() & 0xFFUL;
                tx_len = 3UL;

                /* Load PMBUSA PMBTXBUF firstly */
                pmbusa_txbuf = (tx_buf[0UL] & 0xFFUL)
                    | ((tx_buf[1UL] & 0xFFUL) << 8UL)
                    | ((tx_buf[2UL] & 0xFFUL) << 16UL);
                HWREG(PMBUSA_BASE + PMBUS_O_PMBTXBUF) = pmbusa_txbuf;
                tx_pos += 3UL;

                /* Start master-write transfer */
                HWREG(PMBUSA_BASE + PMBUS_O_PMBCCR) = PMBUS_PMBCCR_PRC_CALL
                    | PMBUS_PMBCCR_PEC_ENA
                    | PMBUS_PMBCCR_CMD_ENA
                    | (0x2UL << PMBUS_PMBCCR_BYTE_COUNT_S)
                    | (PMBUS_SLAVE_ADDR << PMBUS_PMBCCR_TARGET_ADDR_S);

                /* Wait for EOM or fault */
                while (1U) {
                    /* EOM */
                    if (end_of_message) {
                        break;
                    }

                    /* Master-report fault detected */
                    if (nack || scl_low_timeout || scl_high_timeout) {
                        break;
                    }

                    /* Slave-report fault reported */
                    if (pec_err || data_cnt_err) {
                        break;
                    }
                }

                /* Determine */
                write_xfer_passed = end_of_message && rx_pec_valid
                    && !nack && !scl_low_timeout && !scl_high_timeout && !pec_err && !data_cnt_err;

                if (rx_pos != 2UL) {
                    write_xfer_passed = false;
                }

                if ((rx_buf[0UL] != tx_buf[1UL]) || (rx_buf[1UL] != tx_buf[2UL])) {
                    write_xfer_passed = false;
                }

                if (write_xfer_passed) {
                    printf("PASS,");
                    printf("OK,");
                    printf("%08lu\r\n", failure_cnt);
                } else {
                    printf("FAIL,");

                    /* Refresh failure counter */
                    ++failure_cnt;

                    /* Report fail type */
                    if (nack) {
                        printf("NACK,");
                    } else if (pec_err) {
                        printf("PEC Error,");
                    } else if (data_cnt_err) {
                        printf("Data Cnt Error,");
                    } else if (scl_low_timeout) {
                        printf("SCL Low Timeout,");
                    } else if (scl_high_timeout) {
                        printf("SCL High Timeout,");
                    } else if (end_of_message && !rx_pec_valid) {
                        printf("PEC Error,");
                    } else {
                        printf("Data Mismatch,");
                    }
                    printf("%08lu\r\n", failure_cnt);
                }
                break;
            }

            case BLOCK_PROCESS_CALL: {
                /* Load TX-buffer */
                tx_buf[0UL] = command;
                for (uint32_t j = 0UL; j < write_xfer_data_len; ++j) {
                    tx_buf[1UL + j] = rand() & 0xFFUL;
                }
                tx_len = write_xfer_data_len + 1UL;

                /* Load PMBUSA PMBTXBUF firstly */
                pmbusa_txbuf = 0UL;
                for (uint32_t i = 0UL; i < 4UL; ++i) {
                    pmbusa_txbuf |= (tx_buf[tx_pos] & 0xFFUL) << (i << 3UL);
                    ++tx_pos;
                }
                HWREG(PMBUSA_BASE + PMBUS_O_PMBTXBUF) = pmbusa_txbuf;

                /* Start master-write transfer */
                HWREG(PMBUSA_BASE + PMBUS_O_PMBCCR) = PMBUS_PMBCCR_PRC_CALL
                    | PMBUS_PMBCCR_PEC_ENA
                    | PMBUS_PMBCCR_CMD_ENA
                    | (write_xfer_data_len << PMBUS_PMBCCR_BYTE_COUNT_S)
                    | (PMBUS_SLAVE_ADDR << PMBUS_PMBCCR_TARGET_ADDR_S);

                /* Wait for EOM or fault */
                while (1U) {
                    /* EOM */
                    if (end_of_message) {
                        break;
                    }

                    /* Master-report fault detected */
                    if (nack || scl_low_timeout || scl_high_timeout) {
                        break;
                    }

                    /* Slave-report fault reported */
                    if (pec_err || data_cnt_err) {
                        break;
                    }
                }

                /* Determine */
                write_xfer_passed = end_of_message && rx_pec_valid
                    && !nack && !scl_low_timeout && !scl_high_timeout && !pec_err && !data_cnt_err;

                if (rx_pos != write_xfer_data_len + 1UL) {
                    write_xfer_passed = false;
                }

                if (rx_buf[0UL] != write_xfer_data_len) {
                    write_xfer_passed = false;
                }

                for (uint32_t j = 0UL; j < write_xfer_data_len; ++j) {
                    if (rx_buf[1UL + j] != tx_buf[1UL + j]) {
                        write_xfer_passed = false;
                    }
                }

                if (write_xfer_passed) {
                    printf("PASS,");
                    printf("OK,");
                    printf("%08lu\r\n", failure_cnt);
                } else {
                    printf("FAIL,");

                    /* Refresh failure counter */
                    ++failure_cnt;

                    /* Report fail type */
                    if (nack) {
                        printf("NACK,");
                    } else if (pec_err) {
                        printf("PEC Error,");
                    } else if (data_cnt_err) {
                        printf("Data Cnt Error,");
                    } else if (scl_low_timeout) {
                        printf("SCL Low Timeout,");
                    } else if (scl_high_timeout) {
                        printf("SCL High Timeout,");
                    } else if (end_of_message && !rx_pec_valid) {
                        printf("PEC Error,");
                    } else {
                        printf("Data Mismatch,");
                    }
                    printf("%08lu\r\n", failure_cnt);
                }
                break;
            }

            case GROUP_COMMAND_SEND_BYTE: {
                const uint32_t *msg_order = group_command_order_table[rand() % 6U];
                uint32_t msg_pmbccr[GROUP_COMMAND_MSG_NUM] = {0UL};
                uint32_t msg_pmbtxbuf[GROUP_COMMAND_MSG_NUM] = {0UL};
                uint32_t msg_tx_len[GROUP_COMMAND_MSG_NUM] = {0UL};

                for (uint32_t i = 0UL; i < GROUP_COMMAND_MSG_NUM; ++i) {
                    if (msg_order[i] == PMBUS_SLAVE_ADDR) {
                        tx_buf[0UL] = rand() & 0xFFUL;

                        msg_pmbccr[i] =
                            ((i < (GROUP_COMMAND_MSG_NUM - 1UL)) ? PMBUS_PMBCCR_GRP_CMD : 0UL)
                            | PMBUS_PMBCCR_PEC_ENA
                            | (1UL << PMBUS_PMBCCR_BYTE_COUNT_S)
                            | (PMBUS_SLAVE_ADDR << PMBUS_PMBCCR_TARGET_ADDR_S);
                        msg_pmbtxbuf[i] = tx_buf[0UL];
                        msg_tx_len[i] = 1UL;
                    } else {
                        enum write_xfer_type type = (enum write_xfer_type)(rand() % 3U);

                        switch (type) {
                            case SEND_BYTE: {
                                msg_pmbccr[i] = ((i < (GROUP_COMMAND_MSG_NUM - 1UL)) ? PMBUS_PMBCCR_GRP_CMD : 0UL)
                                    | PMBUS_PMBCCR_PEC_ENA
                                    | (1UL << PMBUS_PMBCCR_BYTE_COUNT_S)
                                    | (msg_order[i] << PMBUS_PMBCCR_TARGET_ADDR_S);
                                msg_pmbtxbuf[i] = rand() & 0xFFUL;
                                msg_tx_len[i] = 1UL;
                                break;
                            }

                            case WRITE_BYTE: {
                                msg_pmbccr[i] = ((i < (GROUP_COMMAND_MSG_NUM - 1UL)) ? PMBUS_PMBCCR_GRP_CMD : 0UL)
                                    | PMBUS_PMBCCR_PEC_ENA
                                    | PMBUS_PMBCCR_CMD_ENA
                                    | (1UL << PMBUS_PMBCCR_BYTE_COUNT_S)
                                    | (msg_order[i] << PMBUS_PMBCCR_TARGET_ADDR_S);
                                msg_pmbtxbuf[i] = (rand() & 0xFFUL)
                                    | ((rand() & 0xFFUL) << 8UL);
                                msg_tx_len[i] = 2UL;
                                break;
                            }

                            case WRITE_WORD: {
                                msg_pmbccr[i] = ((i < (GROUP_COMMAND_MSG_NUM - 1UL)) ? PMBUS_PMBCCR_GRP_CMD : 0UL)
                                    | PMBUS_PMBCCR_PEC_ENA
                                    | PMBUS_PMBCCR_CMD_ENA
                                    | (2UL << PMBUS_PMBCCR_BYTE_COUNT_S)
                                    | (msg_order[i] << PMBUS_PMBCCR_TARGET_ADDR_S);
                                msg_pmbtxbuf[i] = (rand() & 0xFFUL)
                                    | ((rand() & 0xFFUL) << 8UL)
                                    | ((rand() & 0xFFUL) << 16UL);
                                msg_tx_len[i] = 3UL;
                                break;
                            }

                            default: {
                                break;
                            }
                        }
                    }
                }

                uint32_t msg_idx = 0UL;
                for (msg_idx = 0UL; msg_idx < GROUP_COMMAND_MSG_NUM; ++msg_idx) {
                    group_command_next_msg_req = false;

                    if (msg_idx < (GROUP_COMMAND_MSG_NUM - 1UL)) {
                        group_command_enabled = true;
                    } else {
                        group_command_enabled = false;
                    }

                    tx_len = msg_tx_len[msg_idx];
                    tx_pos = 0UL;
                    if (tx_len > 4UL) {
                        tx_pos += 4UL;
                    } else {
                        tx_pos += tx_len;
                    }

                    HWREG(PMBUSA_BASE + PMBUS_O_PMBCCR) = msg_pmbccr[msg_idx];
                    HWREG(PMBUSA_BASE + PMBUS_O_PMBTXBUF) = msg_pmbtxbuf[msg_idx];

                    while (1U) {
                        if (end_of_message || group_command_next_msg_req) {
                            break;
                        }

                        if (nack || scl_low_timeout || scl_high_timeout) {
                            break;
                        }

                        if (pec_err || data_cnt_err) {
                            break;
                        }
                    }

                    if (end_of_message || nack || scl_low_timeout || scl_high_timeout || pec_err || data_cnt_err) {
                        group_command_enabled = false;
                        break;
                    }
                }

                write_xfer_passed = (msg_idx == (GROUP_COMMAND_MSG_NUM - 1UL))
                    && end_of_message && (tx_pos == tx_len)
                    && !nack && !scl_low_timeout && !scl_high_timeout && !pec_err && !data_cnt_err;

                if (write_xfer_passed) {
                    printf("PASS,");
                    printf("OK,");
                } else {
                    printf("FAIL,");
                    ++failure_cnt;
                    if (nack) {
                        printf("NACK,");
                    } else if (pec_err) {
                        printf("PEC Error,");
                    } else if (data_cnt_err) {
                        printf("Data Cnt Error,");
                    } else if (scl_low_timeout) {
                        printf("SCL Low Timeout,");
                    } else if (scl_high_timeout) {
                        printf("SCL High Timeout,");
                    } else {
                        printf("Group Command Incomplete,");
                    }
                }
                printf("%08lu\r\n", failure_cnt);

                if (msg_idx < GROUP_COMMAND_MSG_NUM && msg_order[msg_idx] != PMBUS_SLAVE_ADDR) {
                    board_nop_delay(EEPROM_DELAY_CYCLES);
                }

                break;
            }

            case GROUP_COMMAND_WRITE_BYTE: {
                const uint32_t *msg_order = group_command_order_table[rand() % 6U];
                uint32_t msg_pmbccr[GROUP_COMMAND_MSG_NUM] = {0UL};
                uint32_t msg_pmbtxbuf[GROUP_COMMAND_MSG_NUM] = {0UL};
                uint32_t msg_tx_len[GROUP_COMMAND_MSG_NUM] = {0UL};

                for (uint32_t i = 0UL; i < GROUP_COMMAND_MSG_NUM; ++i) {
                    if (msg_order[i] == PMBUS_SLAVE_ADDR) {
                        tx_buf[0UL] = command;
                        tx_buf[1UL] = rand() & 0xFFUL;

                        msg_pmbccr[i] =
                            ((i < (GROUP_COMMAND_MSG_NUM - 1UL)) ? PMBUS_PMBCCR_GRP_CMD : 0UL)
                            | PMBUS_PMBCCR_PEC_ENA
                            | PMBUS_PMBCCR_CMD_ENA
                            | (1UL << PMBUS_PMBCCR_BYTE_COUNT_S)
                            | (PMBUS_SLAVE_ADDR << PMBUS_PMBCCR_TARGET_ADDR_S);
                        msg_pmbtxbuf[i] = tx_buf[0UL]
                            | (tx_buf[1UL] << 8UL);
                        msg_tx_len[i] = 2UL;
                    } else {
                        enum write_xfer_type type = (enum write_xfer_type)(rand() % 3U);

                        switch (type) {
                            case SEND_BYTE: {
                                msg_pmbccr[i] = ((i < (GROUP_COMMAND_MSG_NUM - 1UL)) ? PMBUS_PMBCCR_GRP_CMD : 0UL)
                                    | PMBUS_PMBCCR_PEC_ENA
                                    | (1UL << PMBUS_PMBCCR_BYTE_COUNT_S)
                                    | (msg_order[i] << PMBUS_PMBCCR_TARGET_ADDR_S);
                                msg_pmbtxbuf[i] = rand() & 0xFFUL;
                                msg_tx_len[i] = 1UL;
                                break;
                            }

                            case WRITE_BYTE: {
                                msg_pmbccr[i] = ((i < (GROUP_COMMAND_MSG_NUM - 1UL)) ? PMBUS_PMBCCR_GRP_CMD : 0UL)
                                    | PMBUS_PMBCCR_PEC_ENA
                                    | PMBUS_PMBCCR_CMD_ENA
                                    | (1UL << PMBUS_PMBCCR_BYTE_COUNT_S)
                                    | (msg_order[i] << PMBUS_PMBCCR_TARGET_ADDR_S);
                                msg_pmbtxbuf[i] = (rand() & 0xFFUL)
                                    | ((rand() & 0xFFUL) << 8UL);
                                msg_tx_len[i] = 2UL;
                                break;
                            }

                            case WRITE_WORD: {
                                msg_pmbccr[i] = ((i < (GROUP_COMMAND_MSG_NUM - 1UL)) ? PMBUS_PMBCCR_GRP_CMD : 0UL)
                                    | PMBUS_PMBCCR_PEC_ENA
                                    | PMBUS_PMBCCR_CMD_ENA
                                    | (2UL << PMBUS_PMBCCR_BYTE_COUNT_S)
                                    | (msg_order[i] << PMBUS_PMBCCR_TARGET_ADDR_S);
                                msg_pmbtxbuf[i] = (rand() & 0xFFUL)
                                    | ((rand() & 0xFFUL) << 8UL)
                                    | ((rand() & 0xFFUL) << 16UL);
                                msg_tx_len[i] = 3UL;
                                break;
                            }

                            default: {
                                break;
                            }
                        }
                    }
                }

                uint32_t msg_idx = 0UL;
                for (msg_idx = 0UL; msg_idx < GROUP_COMMAND_MSG_NUM; ++msg_idx) {
                    group_command_next_msg_req = false;

                    if (msg_idx < (GROUP_COMMAND_MSG_NUM - 1UL)) {
                        group_command_enabled = true;
                    } else {
                        group_command_enabled = false;
                    }

                    tx_len = msg_tx_len[msg_idx];
                    tx_pos = 0UL;
                    if (tx_len > 4UL) {
                        tx_pos += 4UL;
                    } else {
                        tx_pos += tx_len;
                    }

                    HWREG(PMBUSA_BASE + PMBUS_O_PMBCCR) = msg_pmbccr[msg_idx];
                    HWREG(PMBUSA_BASE + PMBUS_O_PMBTXBUF) = msg_pmbtxbuf[msg_idx];

                    while (1U) {
                        if (end_of_message || group_command_next_msg_req) {
                            break;
                        }

                        if (nack || scl_low_timeout || scl_high_timeout) {
                            break;
                        }

                        if (pec_err || data_cnt_err) {
                            break;
                        }
                    }

                    if (end_of_message || nack || scl_low_timeout || scl_high_timeout || pec_err || data_cnt_err) {
                        group_command_enabled = false;
                        break;
                    }
                }

                write_xfer_passed = (msg_idx == (GROUP_COMMAND_MSG_NUM - 1UL))
                    && end_of_message && (tx_pos == tx_len)
                    && !nack && !scl_low_timeout && !scl_high_timeout && !pec_err && !data_cnt_err;

                if (write_xfer_passed) {
                    printf("PASS,");
                    printf("OK,");
                } else {
                    printf("FAIL,");
                    ++failure_cnt;
                    if (nack) {
                        printf("NACK,");
                    } else if (pec_err) {
                        printf("PEC Error,");
                    } else if (data_cnt_err) {
                        printf("Data Cnt Error,");
                    } else if (scl_low_timeout) {
                        printf("SCL Low Timeout,");
                    } else if (scl_high_timeout) {
                        printf("SCL High Timeout,");
                    } else {
                        printf("Group Command Incomplete,");
                    }
                }
                printf("%08lu\r\n", failure_cnt);

                if (msg_idx < GROUP_COMMAND_MSG_NUM && msg_order[msg_idx] != PMBUS_SLAVE_ADDR) {
                    board_nop_delay(EEPROM_DELAY_CYCLES);
                }

                break;
            }

            case GROUP_COMMAND_WRITE_WORD: {
                const uint32_t *msg_order = group_command_order_table[rand() % 6U];
                uint32_t msg_pmbccr[GROUP_COMMAND_MSG_NUM] = {0UL};
                uint32_t msg_pmbtxbuf[GROUP_COMMAND_MSG_NUM] = {0UL};
                uint32_t msg_tx_len[GROUP_COMMAND_MSG_NUM] = {0UL};

                for (uint32_t i = 0UL; i < GROUP_COMMAND_MSG_NUM; ++i) {
                    if (msg_order[i] == PMBUS_SLAVE_ADDR) {
                        tx_buf[0UL] = command;
                        tx_buf[1UL] = rand() & 0xFFUL;
                        tx_buf[2UL] = rand() & 0xFFUL;

                        msg_pmbccr[i] =
                            ((i < (GROUP_COMMAND_MSG_NUM - 1UL)) ? PMBUS_PMBCCR_GRP_CMD : 0UL)
                            | PMBUS_PMBCCR_PEC_ENA
                            | PMBUS_PMBCCR_CMD_ENA
                            | (2UL << PMBUS_PMBCCR_BYTE_COUNT_S)
                            | (PMBUS_SLAVE_ADDR << PMBUS_PMBCCR_TARGET_ADDR_S);
                        msg_pmbtxbuf[i] = tx_buf[0UL]
                            | (tx_buf[1UL] << 8UL)
                            | (tx_buf[2UL] << 16UL);
                        msg_tx_len[i] = 3UL;
                    } else {
                        enum write_xfer_type type = (enum write_xfer_type)(rand() % 3U);

                        switch (type) {
                            case SEND_BYTE: {
                                msg_pmbccr[i] = ((i < (GROUP_COMMAND_MSG_NUM - 1UL)) ? PMBUS_PMBCCR_GRP_CMD : 0UL)
                                    | PMBUS_PMBCCR_PEC_ENA
                                    | (1UL << PMBUS_PMBCCR_BYTE_COUNT_S)
                                    | (msg_order[i] << PMBUS_PMBCCR_TARGET_ADDR_S);
                                msg_pmbtxbuf[i] = rand() & 0xFFUL;
                                msg_tx_len[i] = 1UL;
                                break;
                            }

                            case WRITE_BYTE: {
                                msg_pmbccr[i] = ((i < (GROUP_COMMAND_MSG_NUM - 1UL)) ? PMBUS_PMBCCR_GRP_CMD : 0UL)
                                    | PMBUS_PMBCCR_PEC_ENA
                                    | PMBUS_PMBCCR_CMD_ENA
                                    | (1UL << PMBUS_PMBCCR_BYTE_COUNT_S)
                                    | (msg_order[i] << PMBUS_PMBCCR_TARGET_ADDR_S);
                                msg_pmbtxbuf[i] = (rand() & 0xFFUL)
                                    | ((rand() & 0xFFUL) << 8UL);
                                msg_tx_len[i] = 2UL;
                                break;
                            }

                            case WRITE_WORD: {
                                msg_pmbccr[i] = ((i < (GROUP_COMMAND_MSG_NUM - 1UL)) ? PMBUS_PMBCCR_GRP_CMD : 0UL)
                                    | PMBUS_PMBCCR_PEC_ENA
                                    | PMBUS_PMBCCR_CMD_ENA
                                    | (2UL << PMBUS_PMBCCR_BYTE_COUNT_S)
                                    | (msg_order[i] << PMBUS_PMBCCR_TARGET_ADDR_S);
                                msg_pmbtxbuf[i] = (rand() & 0xFFUL)
                                    | ((rand() & 0xFFUL) << 8UL)
                                    | ((rand() & 0xFFUL) << 16UL);
                                msg_tx_len[i] = 3UL;
                                break;
                            }

                            default: {
                                break;
                            }
                        }
                    }
                }

                uint32_t msg_idx = 0UL;
                for (msg_idx = 0UL; msg_idx < GROUP_COMMAND_MSG_NUM; ++msg_idx) {
                    group_command_next_msg_req = false;

                    if (msg_idx < (GROUP_COMMAND_MSG_NUM - 1UL)) {
                        group_command_enabled = true;
                    } else {
                        group_command_enabled = false;
                    }

                    tx_len = msg_tx_len[msg_idx];
                    tx_pos = 0UL;
                    if (tx_len > 4UL) {
                        tx_pos += 4UL;
                    } else {
                        tx_pos += tx_len;
                    }

                    HWREG(PMBUSA_BASE + PMBUS_O_PMBCCR) = msg_pmbccr[msg_idx];
                    HWREG(PMBUSA_BASE + PMBUS_O_PMBTXBUF) = msg_pmbtxbuf[msg_idx];

                    while (1U) {
                        if (end_of_message || group_command_next_msg_req) {
                            break;
                        }

                        if (nack || scl_low_timeout || scl_high_timeout) {
                            break;
                        }

                        if (pec_err || data_cnt_err) {
                            break;
                        }
                    }

                    if (end_of_message || nack || scl_low_timeout || scl_high_timeout || pec_err || data_cnt_err) {
                        group_command_enabled = false;
                        break;
                    }
                }

                write_xfer_passed = (msg_idx == (GROUP_COMMAND_MSG_NUM - 1UL))
                    && end_of_message && (tx_pos == tx_len)
                    && !nack && !scl_low_timeout && !scl_high_timeout && !pec_err && !data_cnt_err;

                if (write_xfer_passed) {
                    printf("PASS,");
                    printf("OK,");
                } else {
                    printf("FAIL,");
                    ++failure_cnt;
                    if (nack) {
                        printf("NACK,");
                    } else if (pec_err) {
                        printf("PEC Error,");
                    } else if (data_cnt_err) {
                        printf("Data Cnt Error,");
                    } else if (scl_low_timeout) {
                        printf("SCL Low Timeout,");
                    } else if (scl_high_timeout) {
                        printf("SCL High Timeout,");
                    } else {
                        printf("Group Command Incomplete,");
                    }
                }
                printf("%08lu\r\n", failure_cnt);

                if (msg_idx < GROUP_COMMAND_MSG_NUM && msg_order[msg_idx] != PMBUS_SLAVE_ADDR) {
                    board_nop_delay(EEPROM_DELAY_CYCLES);
                }

                break;
            }

            case GROUP_COMMAND_BLOCK_WRITE: {
                const uint32_t *msg_order = group_command_order_table[rand() % 6U];
                uint32_t msg_pmbccr[GROUP_COMMAND_MSG_NUM] = {0UL};
                uint32_t msg_pmbtxbuf[GROUP_COMMAND_MSG_NUM] = {0UL};
                uint32_t msg_tx_len[GROUP_COMMAND_MSG_NUM] = {0UL};

                for (uint32_t i = 0UL; i < GROUP_COMMAND_MSG_NUM; ++i) {
                    if (msg_order[i] == PMBUS_SLAVE_ADDR) {
                        tx_buf[0UL] = command;
                        for (uint32_t j = 0UL; j < write_xfer_data_len; ++j) {
                            tx_buf[1UL + j] = rand() & 0xFFUL;
                        }

                        msg_pmbccr[i] =
                            ((i < (GROUP_COMMAND_MSG_NUM - 1UL)) ? PMBUS_PMBCCR_GRP_CMD : 0UL)
                            | PMBUS_PMBCCR_PEC_ENA
                            | PMBUS_PMBCCR_CMD_ENA
                            | (write_xfer_data_len << PMBUS_PMBCCR_BYTE_COUNT_S)
                            | (PMBUS_SLAVE_ADDR << PMBUS_PMBCCR_TARGET_ADDR_S);
                        msg_pmbtxbuf[i] = 0UL;
                        for (uint32_t j = 0UL; j < 4UL; ++j) {
                            msg_pmbtxbuf[i] |= tx_buf[j] << (j << 3UL);
                        }
                        msg_tx_len[i] = write_xfer_data_len + 1UL;
                    } else {
                        enum write_xfer_type type = (enum write_xfer_type)(rand() % 3U);

                        switch (type) {
                            case SEND_BYTE: {
                                msg_pmbccr[i] = ((i < (GROUP_COMMAND_MSG_NUM - 1UL)) ? PMBUS_PMBCCR_GRP_CMD : 0UL)
                                    | PMBUS_PMBCCR_PEC_ENA
                                    | (1UL << PMBUS_PMBCCR_BYTE_COUNT_S)
                                    | (msg_order[i] << PMBUS_PMBCCR_TARGET_ADDR_S);
                                msg_pmbtxbuf[i] = rand() & 0xFFUL;
                                msg_tx_len[i] = 1UL;
                                break;
                            }

                            case WRITE_BYTE: {
                                msg_pmbccr[i] = ((i < (GROUP_COMMAND_MSG_NUM - 1UL)) ? PMBUS_PMBCCR_GRP_CMD : 0UL)
                                    | PMBUS_PMBCCR_PEC_ENA
                                    | PMBUS_PMBCCR_CMD_ENA
                                    | (1UL << PMBUS_PMBCCR_BYTE_COUNT_S)
                                    | (msg_order[i] << PMBUS_PMBCCR_TARGET_ADDR_S);
                                msg_pmbtxbuf[i] = (rand() & 0xFFUL)
                                    | ((rand() & 0xFFUL) << 8UL);
                                msg_tx_len[i] = 2UL;
                                break;
                            }

                            case WRITE_WORD: {
                                msg_pmbccr[i] = ((i < (GROUP_COMMAND_MSG_NUM - 1UL)) ? PMBUS_PMBCCR_GRP_CMD : 0UL)
                                    | PMBUS_PMBCCR_PEC_ENA
                                    | PMBUS_PMBCCR_CMD_ENA
                                    | (2UL << PMBUS_PMBCCR_BYTE_COUNT_S)
                                    | (msg_order[i] << PMBUS_PMBCCR_TARGET_ADDR_S);
                                msg_pmbtxbuf[i] = (rand() & 0xFFUL)
                                    | ((rand() & 0xFFUL) << 8UL)
                                    | ((rand() & 0xFFUL) << 16UL);
                                msg_tx_len[i] = 3UL;
                                break;
                            }

                            default: {
                                break;
                            }
                        }
                    }
                }

                uint32_t msg_idx = 0UL;
                for (msg_idx = 0UL; msg_idx < GROUP_COMMAND_MSG_NUM; ++msg_idx) {
                    group_command_next_msg_req = false;

                    if (msg_idx < (GROUP_COMMAND_MSG_NUM - 1UL)) {
                        group_command_enabled = true;
                    } else {
                        group_command_enabled = false;
                    }

                    tx_len = msg_tx_len[msg_idx];
                    tx_pos = 0UL;
                    if (tx_len > 4UL) {
                        tx_pos += 4UL;
                    } else {
                        tx_pos += tx_len;
                    }

                    HWREG(PMBUSA_BASE + PMBUS_O_PMBCCR) = msg_pmbccr[msg_idx];
                    HWREG(PMBUSA_BASE + PMBUS_O_PMBTXBUF) = msg_pmbtxbuf[msg_idx];

                    while (1U) {
                        if (end_of_message || group_command_next_msg_req) {
                            break;
                        }

                        if (nack || scl_low_timeout || scl_high_timeout) {
                            break;
                        }

                        if (pec_err || data_cnt_err) {
                            break;
                        }
                    }

                    if (end_of_message || nack || scl_low_timeout || scl_high_timeout || pec_err || data_cnt_err) {
                        group_command_enabled = false;
                        break;
                    }
                }

                write_xfer_passed = (msg_idx == (GROUP_COMMAND_MSG_NUM - 1UL))
                    && end_of_message && (tx_pos == tx_len)
                    && !nack && !scl_low_timeout && !scl_high_timeout && !pec_err && !data_cnt_err;

                if (write_xfer_passed) {
                    printf("PASS,");
                    printf("OK,");
                } else {
                    printf("FAIL,");
                    ++failure_cnt;
                    if (nack) {
                        printf("NACK,");
                    } else if (pec_err) {
                        printf("PEC Error,");
                    } else if (data_cnt_err) {
                        printf("Data Cnt Error,");
                    } else if (scl_low_timeout) {
                        printf("SCL Low Timeout,");
                    } else if (scl_high_timeout) {
                        printf("SCL High Timeout,");
                    } else {
                        printf("Group Command Incomplete,");
                    }
                }
                printf("%08lu\r\n", failure_cnt);

                if (msg_idx < GROUP_COMMAND_MSG_NUM && msg_order[msg_idx] != PMBUS_SLAVE_ADDR) {
                    board_nop_delay(EEPROM_DELAY_CYCLES);
                }

                break;
            }

            default: {
                break;
            }
        }

        if (alert_event) {
            alert_event = false;

            /* Refresh transfer round */
            ++xfer_round;
            printf("%08lu,", test_round);
            printf("%08lu,", xfer_round);
            printf("Alert Response,");
            printf(",");

            /* Clear RX buffer parameters */
            rx_pos = 0UL;

            /* Clear events */
            end_of_message = false;
            nack = false;
            scl_low_timeout = false;
            scl_high_timeout = false;
            pec_err = false;
            data_cnt_err = false;

            /* Start master-read transfer */
            HWREG(PMBUSA_BASE + PMBUS_O_PMBCCR) = (0x1UL << PMBUS_PMBCCR_BYTE_COUNT_S)
                | (PMBUS_ALERT_RESPONSE_ADDR << PMBUS_PMBCCR_TARGET_ADDR_S)
                | PMBUS_PMBCCR_RW;

            /* Wait for EOM or fault */
            while (1U) {
                /* EOM */
                if (end_of_message) {
                    break;
                }

                /* Master-report fault detected */
                if (nack || scl_low_timeout || scl_high_timeout) {
                    break;
                }

                /* Slave-report fault reported */
                if (pec_err || data_cnt_err) {
                    break;
                }
            }

            /* Determine */
            bool alert_response_passed = end_of_message && (rx_pos == 1UL)
                && !nack && !scl_low_timeout && !scl_high_timeout && !pec_err && !data_cnt_err;

            if (rx_buf[0UL] != (PMBUS_SLAVE_ADDR << 1UL)) {
                alert_response_passed = false;
            }

            if (alert_response_passed) {
                printf("PASS,");
                printf("OK,");
                printf("%08lu\r\n", failure_cnt);
            } else {
                printf("FAIL,");

                /* Refresh failure counter */
                ++failure_cnt;

                /* Report fail type */
                if (nack) {
                    printf("NACK,");
                } else if (pec_err) {
                    printf("PEC Error,");
                } else if (data_cnt_err) {
                    printf("Data Cnt Error,");
                } else if (scl_low_timeout) {
                    printf("SCL Low Timeout,");
                } else if (scl_high_timeout) {
                    printf("SCL High Timeout,");
                } else {
                    printf("Data Mismatch,");
                }
                printf("%08lu\r\n", failure_cnt);
            }
        }

        if (write_xfer == SEND_BYTE || write_xfer == GROUP_COMMAND_SEND_BYTE) {
            if (write_xfer_passed) {
                /* Refresh transfer round */
                ++xfer_round;
                printf("%08lu,", test_round);
                printf("%08lu,", xfer_round);
                printf("ReceiveByte,");
                printf(",");

                /* Clear RX buffer parameters */
                rx_pos = 0UL;

                /* Clear events */
                end_of_message = false;
                nack = false;
                scl_low_timeout = false;
                scl_high_timeout = false;
                pec_err = false;
                data_cnt_err = false;

                /* Start master-read transfer */
                HWREG(PMBUSA_BASE + PMBUS_O_PMBCCR) = PMBUS_PMBCCR_PEC_ENA
                    | (0x1UL << PMBUS_PMBCCR_BYTE_COUNT_S)
                    | (PMBUS_SLAVE_ADDR << PMBUS_PMBCCR_TARGET_ADDR_S)
                    | PMBUS_PMBCCR_RW;

                /* Wait for EOM or fault */
                while (1U) {
                    /* EOM */
                    if (end_of_message) {
                        break;
                    }

                    /* Master-report fault detected */
                    if (nack || scl_low_timeout || scl_high_timeout) {
                        break;
                    }

                    /* Slave-report fault reported */
                    if (pec_err || data_cnt_err) {
                        break;
                    }
                }

                /* Determine */
                bool receive_byte_passed = end_of_message && rx_pec_valid && (rx_pos == 1UL)
                    && !nack && !scl_low_timeout && !scl_high_timeout && !pec_err && !data_cnt_err;

                if (rx_buf[0UL] != tx_buf[0UL]) {
                    receive_byte_passed = false;
                }

                if (receive_byte_passed) {
                    printf("PASS,");
                    printf("OK,");
                    printf("%08lu\r\n", failure_cnt);
                } else {
                    printf("FAIL,");

                    /* Refresh failure counter */
                    ++failure_cnt;

                    /* Report fail type */
                    if (nack) {
                        printf("NACK,");
                    } else if (pec_err) {
                        printf("PEC Error,");
                    } else if (data_cnt_err) {
                        printf("Data Cnt Error,");
                    } else if (scl_low_timeout) {
                        printf("SCL Low Timeout,");
                    } else if (scl_high_timeout) {
                        printf("SCL High Timeout,");
                    } else if (end_of_message && !rx_pec_valid) {
                        printf("PEC Error,");
                    } else {
                        printf("Data Mismatch,");
                    }
                    printf("%08lu\r\n", failure_cnt);
                }

                if (alert_event) {
                    alert_event = false;

                    /* Refresh transfer round */
                    ++xfer_round;
                    printf("%08lu,", test_round);
                    printf("%08lu,", xfer_round);
                    printf("Alert Response,");
                    printf(",");

                    /* Clear RX buffer parameters */
                    rx_pos = 0UL;

                    /* Clear events */
                    end_of_message = false;
                    nack = false;
                    scl_low_timeout = false;
                    scl_high_timeout = false;
                    pec_err = false;
                    data_cnt_err = false;

                    /* Start master-read transfer */
                    HWREG(PMBUSA_BASE + PMBUS_O_PMBCCR) = (0x1UL << PMBUS_PMBCCR_BYTE_COUNT_S)
                        | (PMBUS_ALERT_RESPONSE_ADDR << PMBUS_PMBCCR_TARGET_ADDR_S)
                        | PMBUS_PMBCCR_RW;

                    /* Wait for EOM or fault */
                    while (1U) {
                        /* EOM */
                        if (end_of_message) {
                            break;
                        }

                        /* Master-report fault detected */
                        if (nack || scl_low_timeout || scl_high_timeout) {
                            break;
                        }

                        /* Slave-report fault reported */
                        if (pec_err || data_cnt_err) {
                            break;
                        }
                    }

                    /* Determine */
                    bool alert_response_passed = end_of_message && (rx_pos == 1UL)
                        && !nack && !scl_low_timeout && !scl_high_timeout && !pec_err && !data_cnt_err;

                    if (rx_buf[0UL] != (PMBUS_SLAVE_ADDR << 1UL)) {
                        alert_response_passed = false;
                    }

                    if (alert_response_passed) {
                        printf("PASS,");
                        printf("OK,");
                        printf("%08lu\r\n", failure_cnt);
                    } else {
                        printf("FAIL,");

                        /* Refresh failure counter */
                        ++failure_cnt;

                        /* Report fail type */
                        if (nack) {
                            printf("NACK,");
                        } else if (pec_err) {
                            printf("PEC Error,");
                        } else if (data_cnt_err) {
                            printf("Data Cnt Error,");
                        } else if (scl_low_timeout) {
                            printf("SCL Low Timeout,");
                        } else if (scl_high_timeout) {
                            printf("SCL High Timeout,");
                        } else {
                            printf("Data Mismatch,");
                        }
                        printf("%08lu\r\n", failure_cnt);
                    }
                }
            }
        } else {
            if (write_xfer_passed) {
                for (uint32_t read_xfer_cnt = 1UL; read_xfer_cnt <= 269UL; ++read_xfer_cnt) {
                    /* Refresh transfer round */
                    ++xfer_round;
                    printf("%08lu,", test_round);
                    printf("%08lu,", xfer_round);

                    /* Generate current master-read transfer excepted data length */
                    /* Generate current master-read transfer excepted total bytes length */
                    uint32_t expected_data_len = 0UL;
                    uint32_t expected_bytes_len = 0UL;
                    if (read_xfer_cnt <= 8UL) {
                        expected_data_len = 1UL;
                        expected_bytes_len = 1UL;
                        printf("ReadByte,");
                    } else if (read_xfer_cnt <= 16UL) {
                        expected_data_len = 2UL;
                        expected_bytes_len = 2UL;
                        printf("ReadWord,");
                    } else {
                        expected_data_len = read_xfer_cnt - 14UL;
                        expected_bytes_len = expected_data_len + 1UL;
                        printf("BlockRead,");
                    }
                    printf("0x%02lX,", command);

                    /* Clear RX buffer parameters */
                    rx_pos = 0UL;

                    /* Clear events */
                    end_of_message = false;
                    nack = false;
                    scl_low_timeout = false;
                    scl_high_timeout = false;
                    pec_err = false;
                    data_cnt_err = false;

                    /* Load PMBUSA PMBTXBUF firstly */
                    pmbusa_txbuf = command;
                    HWREG(PMBUSA_BASE + PMBUS_O_PMBTXBUF) = pmbusa_txbuf;

                    /* Start master-read transfer */
                    HWREG(PMBUSA_BASE + PMBUS_O_PMBCCR) = PMBUS_PMBCCR_PEC_ENA
                        | PMBUS_PMBCCR_CMD_ENA
                        | (expected_data_len << PMBUS_PMBCCR_BYTE_COUNT_S)
                        | (PMBUS_SLAVE_ADDR << PMBUS_PMBCCR_TARGET_ADDR_S)
                        | PMBUS_PMBCCR_RW;

                    while (1U) {
                        /* EOM */
                        if (end_of_message) {
                            break;
                        }

                        /* Master-report fault detected */
                        if (nack || scl_low_timeout || scl_high_timeout) {
                            break;
                        }

                        /* Slave-report fault reported */
                        if (pec_err || data_cnt_err) {
                            break;
                        }
                    }

                    /* Determine */
                    bool read_xfer_passed = end_of_message && rx_pec_valid && (rx_pos == expected_bytes_len)
                        && !nack && !scl_low_timeout && !scl_high_timeout
                        && !pec_err && !data_cnt_err;

                    uint32_t cmp_data_len = 0UL;
                    if (write_xfer_data_len < expected_data_len) {
                        cmp_data_len = write_xfer_data_len;
                    } else {
                        cmp_data_len = expected_data_len;
                    }

                    if (read_xfer_cnt <= 16UL) {
                        for (uint32_t j = 0UL; j < cmp_data_len; ++j) {
                            if (rx_buf[j] != tx_buf[1UL + j]) {
                                read_xfer_passed = false;
                            }
                        }
                    } else {
                        if (rx_buf[0UL] != expected_data_len) {
                            read_xfer_passed = false;
                        }
                        for (uint32_t j = 0UL; j < cmp_data_len; ++j) {
                            if (rx_buf[1UL + j] != tx_buf[1UL + j]) {
                                read_xfer_passed = false;
                            }
                        }
                    }

                    if (read_xfer_passed) {
                        printf("PASS,");
                        printf("OK,");
                        printf("%08lu\r\n", failure_cnt);
                    } else {
                        printf("FAIL,");

                        /* Refresh failure counter */
                        ++failure_cnt;

                        /* Report fail type */
                        if (nack) {
                            printf("NACK,");
                        } else if (pec_err) {
                            printf("PEC Error,");
                        } else if (data_cnt_err) {
                            printf("Data Cnt Error,");
                        } else if (scl_low_timeout) {
                            printf("SCL Low Timeout,");
                        } else if (scl_high_timeout) {
                            printf("SCL High Timeout,");
                        } else if (end_of_message && !rx_pec_valid) {
                            printf("PEC Error,");
                        } else {
                            printf("Data Mismatch,");
                        }
                        printf("%08lu\r\n", failure_cnt);
                    }

                    if (alert_event) {
                        alert_event = false;

                        /* Refresh transfer round */
                        ++xfer_round;
                        printf("%08lu,", test_round);
                        printf("%08lu,", xfer_round);
                        printf("Alert Response,");
                        printf(",");

                        /* Clear RX buffer parameters */
                        rx_pos = 0UL;

                        /* Clear events */
                        end_of_message = false;
                        nack = false;
                        scl_low_timeout = false;
                        scl_high_timeout = false;
                        pec_err = false;
                        data_cnt_err = false;

                        /* Start master-read transfer */
                        HWREG(PMBUSA_BASE + PMBUS_O_PMBCCR) = (0x1UL << PMBUS_PMBCCR_BYTE_COUNT_S)
                            | (PMBUS_ALERT_RESPONSE_ADDR << PMBUS_PMBCCR_TARGET_ADDR_S)
                            | PMBUS_PMBCCR_RW;

                        /* Wait for EOM or fault */
                        while (1U) {
                            /* EOM */
                            if (end_of_message) {
                                break;
                            }

                            /* Master-report fault detected */
                            if (nack || scl_low_timeout || scl_high_timeout) {
                                break;
                            }

                            /* Slave-report fault reported */
                            if (pec_err || data_cnt_err) {
                                break;
                            }
                        }

                        /* Determine */
                        bool alert_response_passed = end_of_message && (rx_pos == 1UL)
                            && !nack && !scl_low_timeout && !scl_high_timeout && !pec_err && !data_cnt_err;

                        if (rx_buf[0UL] != (PMBUS_SLAVE_ADDR << 1UL)) {
                            alert_response_passed = false;
                        }

                        if (alert_response_passed) {
                            printf("PASS,");
                            printf("OK,");
                            printf("%08lu\r\n", failure_cnt);
                        } else {
                            printf("FAIL,");

                            /* Refresh failure counter */
                            ++failure_cnt;

                            /* Report fail type */
                            if (nack) {
                                printf("NACK,");
                            } else if (pec_err) {
                                printf("PEC Error,");
                            } else if (data_cnt_err) {
                                printf("Data Cnt Error,");
                            } else if (scl_low_timeout) {
                                printf("SCL Low Timeout,");
                            } else if (scl_high_timeout) {
                                printf("SCL High Timeout,");
                            } else {
                                printf("Data Mismatch,");
                            }
                            printf("%08lu\r\n", failure_cnt);
                        }
                    }
                }
            }
        }
    }
}

__interrupt void pmbusa_isr(void)
{
    uint32_t pmbusa_status = HWREG(PMBUSA_BASE + PMBUS_O_PMBSTS);

    if (pmbusa_status & PMBUS_PMBSTS_DATA_REQUEST) {
        if (tx_pos < tx_len) {
            uint32_t tx_cnt = tx_len - tx_pos;
            if (tx_cnt > 4UL) {
                tx_cnt = 4UL;
            }
            uint32_t txbuf = 0UL;
            for (uint32_t i = 0UL; i < tx_cnt; ++i) {
                txbuf |= (tx_buf[tx_pos] & 0xFFUL) << (i << 3UL);
                ++tx_pos;
            }
            HWREG(PMBUSA_BASE + PMBUS_O_PMBTXBUF) = txbuf;
        } else if (group_command_enabled) {
            group_command_next_msg_req = true;
        } else {
            HWREG(PMBUSA_BASE + PMBUS_O_PMBACK) = 0UL;
        }
    }

    uint32_t rx_cnt = pmbusa_status & PMBUS_PMBSTS_RD_BYTE_COUNT_M;
    if (rx_cnt != 0UL) {
        uint32_t rxbuf = HWREG(PMBUSA_BASE + PMBUS_O_PMBRXBUF);
        for (uint32_t i = 0UL; i < rx_cnt; ++i) {
            if (rx_pos < RX_BUF_SIZE) {
                rx_buf[rx_pos] = rxbuf & 0xFFUL;
                ++rx_pos;
            }
            rxbuf >>= 8UL;
        }
    }

    if (pmbusa_status & PMBUS_PMBSTS_NACK) {
        nack = true;
    }

    if (pmbusa_status & PMBUS_PMBSTS_CLK_LOW_TIMEOUT) {
        scl_low_timeout = true;
    }
    if (pmbusa_status & PMBUS_PMBSTS_CLK_HIGH_DETECTED) {
        scl_high_timeout = true;
    }

    if (pmbusa_status & PMBUS_PMBSTS_ALERT_EDGE) {
        alert_event = true;
    }

    if (pmbusa_status & PMBUS_PMBSTS_EOM) {
        if (pmbusa_status & PMBUS_PMBSTS_PEC_VALID) {
            rx_pec_valid = true;
        } else {
            rx_pec_valid = false;
        }
        end_of_message = true;
    }

    HWREGH(PIECTRL_BASE + PIE_O_ACK) = PIE_ACK_ACK7;
}

__interrupt void xint1_isr(void)
{
    pec_err = true;
    HWREGH(PIECTRL_BASE + PIE_O_ACK) = PIE_ACK_ACK1;
}

__interrupt void xint2_isr(void)
{
    data_cnt_err = true;
    HWREGH(PIECTRL_BASE + PIE_O_ACK) = PIE_ACK_ACK1;
}
