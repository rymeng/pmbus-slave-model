#include "board_clk.h"

volatile uint32_t sysclk_rate_hz = 0UL;
volatile uint32_t lspclk_rate_hz = 0UL;

void board_clk_init(void)
{
    /* Set flash wait states */
    Flash_initModule(FLASH0CTRL_BASE, FLASH0ECC_BASE, 3UL);

    /* Set SYSCLK */
    SysCtl_setClock(
        SYSCTL_OSCSRC_XTAL |
        SYSCTL_PLL_ENABLE |
        SYSCTL_IMULT(5) |
        SYSCTL_REFDIV(1) |
        SYSCTL_ODIV(1) |
        SYSCTL_SYSDIV(1)
    );

    /* Set LSPCLK */
    SysCtl_setLowSpeedClock(SYSCTL_LSPCLK_PRESCALE_1);

    /* Call recalc_global_clock_rates() */
    recalc_global_clock_rates();

    return;
}

void recalc_global_clock_rates(void)
{
    sysclk_rate_hz = SysCtl_getClock(XTAL_VALUE);
    lspclk_rate_hz = SysCtl_getLowSpeedClock(XTAL_VALUE);

    return;
}
