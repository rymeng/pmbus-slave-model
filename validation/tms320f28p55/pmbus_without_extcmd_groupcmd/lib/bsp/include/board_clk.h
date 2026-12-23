#ifndef BOARD_CLK_H
#define BOARD_CLK_H

#ifdef __cplusplus
extern "C" {
#endif /* __cplusplus */

#include "flash.h"
#include "sysctl.h"

#define XTAL_VALUE    (20000000UL)

extern volatile uint32_t sysclk_rate_hz;
extern volatile uint32_t lspclk_rate_hz;

extern void board_clk_init(void);
extern void recalc_global_clock_rates(void);

#ifdef __cplusplus
}
#endif /* __cplusplus */

#endif /* BOARD_CLK_H */
