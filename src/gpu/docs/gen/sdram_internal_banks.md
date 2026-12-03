**SDRAM Internal Banks Mapping (BA[1:0] = addr[17:16], 4 Banks x 4 MB)**

| Range | Name | Size | Access | Purpose |
| --- | --- | --- | --- | --- |
| `0x000000`–`0x00FFFF` | <a id="SDRAM_BANK_0__BA_0_"></a>**SDRAM BANK 0 (BA=0)** | 64 KiB | rw | Page 0x00 (64 KB) — Physical SDRAM Bank 0 |
| `0x010000`–`0x01FFFF` | <a id="SDRAM_BANK_1__BA_1_"></a>**SDRAM BANK 1 (BA=1)** | 64 KiB | rw | Page 0x01 (64 KB) — Physical SDRAM Bank 1 |
| `0x020000`–`0x02FFFF` | <a id="SDRAM_BANK_2__BA_2_"></a>**SDRAM BANK 2 (BA=2)** | 64 KiB | rw | Page 0x02 (64 KB) — Physical SDRAM Bank 2 |
| `0x030000`–`0x03FFFF` | <a id="SDRAM_BANK_3__BA_3_"></a>**SDRAM BANK 3 (BA=3)** | 64 KiB | rw | Page 0x03 (64 KB) — Physical SDRAM Bank 3 |
| `0x040000`–`0xFBFFFF` | <a id="..."></a>**...** | 15872 KiB | rw | Repeats every 256 KB (0x040000): BA = (addr >> 16) & 3 |
| `0xFC0000`–`0xFCFFFF` | <a id="SDRAM_BANK_0__BA_0_"></a>**SDRAM BANK 0 (BA=0)** | 64 KiB | rw | Page 0xFC (64 KB) — Physical SDRAM Bank 0 |
| `0xFD0000`–`0xFDFFFF` | <a id="SDRAM_BANK_1__BA_1_"></a>**SDRAM BANK 1 (BA=1)** | 64 KiB | rw | Page 0xFD (64 KB) — Physical SDRAM Bank 1 |
| `0xFE0000`–`0xFEFFFF` | <a id="SDRAM_BANK_2__BA_2_"></a>**SDRAM BANK 2 (BA=2)** | 64 KiB | rw | Page 0xFE (64 KB) — Physical SDRAM Bank 2 |
| `0xFF0000`–`0xFFFFFF` | <a id="SDRAM_BANK_3__BA_3_"></a>**SDRAM BANK 3 (BA=3)** | 64 KiB | rw | Page 0xFF (64 KB) — Physical SDRAM Bank 3 |

**Notes:**

- BA[1:0] = addr[17:16] (low 2 bits of the 64 KB page).
- ROW[12:0] = {1'b0, addr[23:18], addr[15:10]} (1 KB per open row).
- COL[8:0] = addr[9:1] (addr[0] selects byte).
- Consecutive 64 KB pages reside in different physical SDRAM banks, allowing simultaneous open rows without PRECHARGE/ACTIVE penalties.
