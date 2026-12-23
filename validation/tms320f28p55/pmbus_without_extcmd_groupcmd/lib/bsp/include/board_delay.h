#ifndef BOARD_DELAY_H
#define BOARD_DELAY_H

#ifdef __cplusplus
extern "C" {
#endif /* __cplusplus */

#include <stdint.h>
#include "cpu.h"

extern void board_nop_delay(uint32_t count);

#ifdef __cplusplus
}
#endif /* __cplusplus */

#endif /* BOARD_DELAY_H */
