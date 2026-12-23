#include "device_interrupt.h"

void device_interrupt_subsystem_init(void)
{
    DINT;
    Interrupt_initModule();
    Interrupt_initVectorTable();

    return;
}
