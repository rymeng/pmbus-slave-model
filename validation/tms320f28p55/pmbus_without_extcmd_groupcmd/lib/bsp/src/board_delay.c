#include "board_delay.h"

void board_nop_delay(uint32_t count)
{
    volatile uint32_t internal_counter = count;

    while (internal_counter--) {
        NOP;
        NOP;
        NOP;
        NOP;
        NOP;
        NOP;
        NOP;
        NOP;
    }

    return;
}
