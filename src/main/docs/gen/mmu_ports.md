**Control Registers (Ports EB–FF, E0–EF)**

| Offset | Name | Access | Reset | Description |
| --- | --- | --- | --- | --- |
| `0xEB` | <a id="SUPER_SLOT"></a>**SUPER_SLOT** | rw | 0xFF | Supervisor slot select (all pages → slot 3) |
| `0xEC` | <a id="SUPER_BANK_0"></a>**SUPER_BANK_0** | rw | 0x00 | Bank register for current slot, page 0 |
| `0xED` | <a id="SUPER_BANK_1"></a>**SUPER_BANK_1** | rw | 0x00 | Bank register for current slot, page 1 |
| `0xEE` | <a id="SUPER_BANK_2"></a>**SUPER_BANK_2** | rw | 0x00 | Bank register for current slot, page 2 |
| `0xEF` | <a id="SUPER_BANK_3"></a>**SUPER_BANK_3** | rw | 0x00 | Bank register for current slot, page 3 |
| `0xF0` | <a id="GLOBAL_CTRL"></a>**GLOBAL_CTRL** | rw | 0x13 | Mode control (supervisor=1, native=1, lock=1) |
| `0xF1` | <a id="MMIO_PAGE"></a>**MMIO_PAGE** | rw | 0x00 | 7-bit MMIO page |
| `0xF2` | <a id="SYSCALL"></a>**SYSCALL** | wo | — | Supervisor entry (write-only) |
| `0xF3` | <a id="CLOCK_CTRL"></a>**CLOCK_CTRL** | rw | 0x02 | CPU clock divider (Supervisor only), divide by 4 |
| `0xFB` | <a id="USER_SLOT"></a>**USER_SLOT** | rw | 0x00 | User slot select (all pages → slot 0) |
| `0xFC` | <a id="USER_BANK_0"></a>**USER_BANK_0** | rw | 0x00 | Bank register for current slot, page 0 |
| `0xFD` | <a id="USER_BANK_1"></a>**USER_BANK_1** | rw | 0x00 | Bank register for current slot, page 1 |
| `0xFE` | <a id="USER_BANK_2"></a>**USER_BANK_2** | rw | 0x00 | Bank register for current slot, page 2 |
| `0xFF` | <a id="USER_BANK_3"></a>**USER_BANK_3** | rw | 0x00 | Bank register for current slot, page 3 |
