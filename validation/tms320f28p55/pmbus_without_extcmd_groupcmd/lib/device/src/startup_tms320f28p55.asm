    .sect ".startup"
    .retain
    .ref _c_int00

    LB          disable_watchdog_and_jump

    .sect ".text"
disable_watchdog_and_jump:
    SETC        OBJMODE
    EALLOW
    MOVZ        DP, #7029h >> 6
    MOV         @7029h, #0068h
    EDIS
    LB          _c_int00

    .end
