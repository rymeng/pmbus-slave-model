#include "device_ti_ramfunc.h"

void device_ti_ramfunc_init(void)
{
    // Copy .TI.ramfunc sections from flash to RAM
    memcpy(
        &ti_ramfunc_rma_start_address_symbol,
        &ti_ramfunc_lma_start_address_symbol,
        (size_t)(&ti_ramfun_lma_size_symbol)
    );

    return;
}
