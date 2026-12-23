#ifndef BOARD_PRINT_H
#define BOARD_PRINT_H

#ifdef __cplusplus
extern "C" {
#endif /* __cplusplus */

#include <file.h>
#include <limits.h>
#include <stdio.h>
#include "gpio.h"
#include "pin_map.h"
#include "sci.h"
#include "board_clk.h"

extern FILE *stdout_handle;

extern void board_print_sci_init(void);

#ifdef __cplusplus
}
#endif /* __cplusplus */

#endif /* BOARD_PRINT_H */
