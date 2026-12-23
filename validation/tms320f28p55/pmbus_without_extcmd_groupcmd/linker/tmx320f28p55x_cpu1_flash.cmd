MEMORY
{
    RAM_M0           : origin = 0x00000000, length = 0x00000400
    RAM_M1           : origin = 0x00000400, length = 0x00000400
    RAM_LS0          : origin = 0x00008000, length = 0x00000800
    RAM_LS1          : origin = 0x00008800, length = 0x00000800
    RAM_LS2          : origin = 0x00009000, length = 0x00000800
    RAM_LS3          : origin = 0x00009800, length = 0x00000800
    RAM_LS4          : origin = 0x0000A000, length = 0x00000800
    RAM_LS5          : origin = 0x0000A800, length = 0x00000800
    RAM_LS6          : origin = 0x0000B000, length = 0x00000800
    RAM_LS7          : origin = 0x0000B800, length = 0x00000800
    RAM_GS0          : origin = 0x0000C000, length = 0x00002000
    RAM_GS1          : origin = 0x0000E000, length = 0x00002000
    RAM_GS2          : origin = 0x00010000, length = 0x00002000
    RAM_GS3          : origin = 0x00012000, length = 0x00002000
    RAM_LS8          : origin = 0x00014000, length = 0x00002000
    RAM_LS9          : origin = 0x00016000, length = 0x00002000
    FLASH_STARTUP    : origin = 0x00080000, length = 0x00000100
    FLASH_BANK0      : origin = 0x00080100, length = 0x0001FF00
    FLASH_BANK1      : origin = 0x000A0000, length = 0x00020000
    FLASH_BANK2      : origin = 0x000C0000, length = 0x00020000
    FLASH_BANK3      : origin = 0x000E0000, length = 0x00020000
    FLASH_BANK4      : origin = 0x00100000, length = 0x00008000
    RESET            : origin = 0x003FFFC0, length = 0x00000002
}

SECTIONS
{
    .startup       : >  FLASH_STARTUP

    .cinit         : >  FLASH_BANK0, ALIGN(8)
    .const         : >  FLASH_BANK0, ALIGN(8)
    .text          : >> FLASH_BANK0 | FLASH_BANK1 | FLASH_BANK2 | FLASH_BANK3, ALIGN(8)

    .bss           : >> RAM_GS0 | RAM_GS1 | RAM_GS2 | RAM_GS3
    .data          : >> RAM_LS0 | RAM_LS1 | RAM_LS2 | RAM_LS3 | RAM_LS4 | RAM_LS5 | RAM_LS6
    .stack         : >  RAM_M0
    .sysmem        : >  RAM_M1

    .reset         : >  RESET, TYPE = DSECT

    .TI.ramfunc    : {} ALIGN(8),
                        LOAD = FLASH_BANK4,
                        RUN = RAM_LS7,
                        LOAD_START(ti_ramfunc_lma_start_address_symbol),
                        LOAD_SIZE(ti_ramfun_lma_size_symbol),
                        RUN_START(ti_ramfunc_rma_start_address_symbol),
                        RUN_SIZE(ti_ramfun_rma_size_symbol)
}
