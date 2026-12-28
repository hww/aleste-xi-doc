**Control Registers (Ports E0-FF, MMU v4b)**

| Offset | Name | Access | Reset | Description |
| --- | --- | --- | --- | --- |
| `0xE0` | <a id="RST_SRC_LO"></a>**RST_SRC_LO** | ro | 0x00 | Low byte of latched return address (RST_addr + 1) from last User RST 20h trap |
| `0xE1` | <a id="RST_SRC_HI"></a>**RST_SRC_HI** | ro | 0x00 | High byte of latched return address from last User RST 20h trap |
| `0xE2` | <a id="GATE_LO"></a>**GATE_LO** | rw | 0x00 | Low byte of allowed OUT (F2h),A syscall address (0x0000 = allow from anywhere) |
| `0xE3` | <a id="GATE_HI"></a>**GATE_HI** | rw | 0x00 | High byte of allowed OUT (F2h),A syscall address |
| `0xE7` | <a id="MMU_VERSION"></a>**MMU_VERSION** | ro | 0x04 | Hardware MMU revision identifier (0x04 = MMU v4a/v4b) |
| `0xE8` | <a id="SUPER_INT_OFF"></a>**SUPER_INT_OFF** | rw | 0x00 | R: supervisor INT_OFF depth counter. W: increment depth (+1, masks INT) |
| `0xE9` | <a id="SUPER_INT_ON"></a>**SUPER_INT_ON** | wo | — | W: decrement supervisor INT_OFF depth (-1; unmasks INT when both depths == 0) |
| `0xEA` | <a id="SUPER_MMIO_PAGE"></a>**SUPER_MMIO_PAGE** | rw | 0x00 | 7-bit MMIO_LO page (0..127) active in Supervisor mode |
| `0xEB` | <a id="SUPER_SLOT"></a>**SUPER_SLOT** | rw | 0xFF | Supervisor 2-bit physical slot selector per window (bits [1:0]=W0 .. [7:6]=W3) |
| `0xEC` | <a id="SUPER_BANK_0"></a>**SUPER_BANK_0** | rw | 0x00 | Supervisor 16 KB segment for Window 0 (0000-3FFFh) |
| `0xED` | <a id="SUPER_BANK_1"></a>**SUPER_BANK_1** | rw | 0x01 | Supervisor 16 KB segment for Window 1 (4000-7FFFh) |
| `0xEE` | <a id="SUPER_BANK_2"></a>**SUPER_BANK_2** | rw | 0x02 | Supervisor 16 KB segment for Window 2 (8000-BFFFh) |
| `0xEF` | <a id="SUPER_BANK_3"></a>**SUPER_BANK_3** | rw | 0x03 | Supervisor 16 KB segment for Window 3 (C000-FFFFh) |
| `0xF0` | <a id="GLOBAL_CTRL"></a>**GLOBAL_CTRL** | rw | 0x13 | Master control: b0=super(RO), b1=native, b2=trap_en, b3=int_masked(RO), b4=user_lock |
| `0xF1` | <a id="EXIT_STATUS"></a>**EXIT_STATUS** | rw | 0x01 | R: b0=super, b1=exit_armed, b2=prev_super, b3=depth_error. W: b3=0 arms exit; b3=1 clears error |
| `0xF2` | <a id="SYSCALL"></a>**SYSCALL** | wo | — | User -> Supervisor syscall entry trigger (must match GATE if GATE != 0) |
| `0xF3` | <a id="CLOCK_CTRL"></a>**CLOCK_CTRL** | rw | 0x02 | CPU clock divider (Supervisor only; 0x02 = divide by 4) |
| `0xF4` | <a id="TIMER_F4"></a>**TIMER_F4** | rw | 0x00 | System Timer Rev 6: R = RT_LO (latches snapshot), W = CMP_LO & open WINDOW (see timer_regmap) |
| `0xF5` | <a id="TIMER_F5"></a>**TIMER_F5** | rw | 0x00 | System Timer Rev 6: R = RT_HI, W = commit COMPARE & close WINDOW (see timer_regmap) |
| `0xF6` | <a id="TIMER_F6"></a>**TIMER_F6** | rw | 0x00 | System Timer Rev 6: R = status (ENABLE/ARMED/WINDOW/DUE/FIRED), W = ENABLE (see timer_regmap) |
| `0xF8` | <a id="USER_INT_OFF"></a>**USER_INT_OFF** | rw | 0x00 | R: user INT_OFF depth counter. W: increment user depth (+1; requires ports unlocked) |
| `0xF9` | <a id="USER_INT_ON"></a>**USER_INT_ON** | wo | — | W: decrement user depth (-1; requires ports unlocked) |
| `0xFA` | <a id="USER_MMIO_PAGE"></a>**USER_MMIO_PAGE** | rw | 0x00 | 7-bit MMIO_LO page (0..127) active in User mode |
| `0xFB` | <a id="USER_SLOT"></a>**USER_SLOT** | rw | 0xFF | User 2-bit physical slot selector per window (bits [1:0]=W0 .. [7:6]=W3) |
| `0xFC` | <a id="USER_BANK_0"></a>**USER_BANK_0** | rw | 0x00 | User 16 KB segment for Window 0 (0000-3FFFh) |
| `0xFD` | <a id="USER_BANK_1"></a>**USER_BANK_1** | rw | 0x01 | User 16 KB segment for Window 1 (4000-7FFFh) |
| `0xFE` | <a id="USER_BANK_2"></a>**USER_BANK_2** | rw | 0x02 | User 16 KB segment for Window 2 (8000-BFFFh) |
| `0xFF` | <a id="USER_BANK_3"></a>**USER_BANK_3** | rw | 0x03 | User 16 KB segment for Window 3 (C000-FFFFh) |
