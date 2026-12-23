#ifndef DEVICE_TI_RAMFUNC_H
#define DEVICE_TI_RAMFUNC_H

#ifdef __cplusplus
extern "C" {
#endif /* __cplusplus */

#include <stdint.h>
#include <string.h>

extern uint32_t ti_ramfunc_lma_start_address_symbol;
extern uint32_t ti_ramfun_lma_size_symbol;
extern uint32_t ti_ramfunc_rma_start_address_symbol;
extern uint32_t ti_ramfun_rma_size_symbol;

extern void device_ti_ramfunc_init(void);

#ifdef __cplusplus
}
#endif /* __cplusplus */

#endif /* DEVICE_TI_RAMFUNC_H */
