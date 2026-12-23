#ifndef __MAIN_H__
#define __MAIN_H__

#ifdef __cplusplus
extern "C" {
#endif

#include <stdlib.h>

#include "board.h"

#include "gpio.h"
#include "interrupt.h"
#include "pmbus.h"
#include "xbar.h"

#define PMBUS_SLAVE_ADDR            (0x5AUL)
#define PMBUS_ALERT_RESPONSE_ADDR   (0x0CUL)
#define PEC_ERR_PIN                 (18UL)
#define DATA_CNT_ERR_PIN            (19UL)
#define TX_BUF_SIZE                 (260UL)
#define RX_BUF_SIZE                 (264UL)

enum write_xfer_type {
    SEND_BYTE,
    WRITE_BYTE,
    WRITE_WORD,
    BLOCK_WRITE,
    PROCESS_CALL,
    BLOCK_PROCESS_CALL,
    WRITE_XFER_TYPE_NUM,
};

#ifdef __cplusplus
}
#endif

#endif
