**Memory Map (24-bit physical address = {PAGE[7:0], WORD[14:0], 1'b0})**

| Range | Name | Size | Access | Purpose |
| --- | --- | --- | --- | --- |
| `0xC00000`–`0xC0FFFF` | <a id="_a__BANKS_0x00_-_0x03"></a>**(a) BANKS 0x00 - 0x03** | 64 KiB | rw | LX.ROM (BIOS image, loaded by the OSD) |
| `0xC10000`–`0xC1FFFF` | <a id="_b__BANKS_0x04_-_0x07"></a>**(b) BANKS 0x04 - 0x07** | 64 KiB | rw | Free RAM (64 KB) |
| `0xC20000`–`0xC2FFFF` | <a id="_c__BANKS_0x08_-_0x0B"></a>**(c) BANKS 0x08 - 0x0B** | 64 KiB | rw | Free RAM (64 KB) |
| `0xC30000`–`0xC3FFFF` | <a id="_d__BANKS_0x0C_-_0x0F"></a>**(d) BANKS 0x0C - 0x0F** | 64 KiB | rw | Free RAM (64 KB) |
| `0xC40000`–`0xC47FFF` | <a id="_a__BANKS_0x10_-_0x11"></a>**(a) BANKS 0x10 - 0x11** | 32 KiB | rw | Text and 16k1b video memory. The track buffer of fat_load sits briefly in bank 11h. |
| `0xC48000`–`0xC4FFFF` | <a id="_a__BANKS_0x12_-_0x13"></a>**(a) BANKS 0x12 - 0x13** | 32 KiB | rw | Free RAM (32 KB) |
| `0xC50000`–`0xC5FFFF` | <a id="_b__BANKS_0x14_-_0x17"></a>**(b) BANKS 0x14 - 0x17** | 64 KiB | rw | LX Video Buffer 1 (Page 0xC5) |
| `0xC60000`–`0xC6FFFF` | <a id="_c__BANKS_0x18_-_0x1B"></a>**(c) BANKS 0x18 - 0x1B** | 64 KiB | rw | LX Video Buffer 2 (Page 0xC6) |
| `0xC70000`–`0xC7FFFF` | <a id="_d__BANKS_0x1C_-_0x1F"></a>**(d) BANKS 0x1C - 0x1F** | 64 KiB | rw | Free RAM (64 KB) |
| `0xC80000`–`0xC8BFFF` | <a id="_a__BANKS_0x20_-_0x22"></a>**(a) BANKS 0x20 - 0x22** | 48 KiB | rw | LX-DOS (LXDOS.SYS), with its stack at C000h |
| `0xC8C000`–`0xC8FFFF` | <a id="_a__BANK_0x23"></a>**(a) BANK 0x23** | 16 KiB | rw | Free RAM (16 KB) |
| `0xC90000`–`0xC9BFFF` | <a id="_b__BANKS_0x24_-_0x26"></a>**(b) BANKS 0x24 - 0x26** | 48 KiB | rw | The running .COM program (TPA 0000–BEFF) |
| `0xC9C000`–`0xC9FFFF` | <a id="_b__BANK_0x27"></a>**(b) BANK 0x27** | 16 KiB | rw | Free RAM (16 KB) |
| `0xCA0000`–`0xFEFFFF` | <a id="_a-d__BANKS_0x28_-_0xFB"></a>**(a-d) BANKS 0x28 - 0xFB** | 3392 KiB | rw | Free RAM (3392 KB, pages 0xCA..0xFE cycling through SDRAM banks 2, 3, 0, 1) |
| `0xFF0000`–`0xFF07FF` | <a id="BANKS_0xFC_-_0xFD"></a>**BANKS 0xFC - 0xFD** | 2 KiB | rw | MMIO: PIC, palette, CRTC, GPU, DMA, MS2, keyboard, FDC… |
| `0xFF0800`–`0xFFFFFF` | <a id="BANKS_0xFC_-_0xFF"></a>**BANKS 0xFC - 0xFF** | 62 KiB | rw | UNUSED |

**Notes:**

- Prefix (a)..(d) indicates the physical SDRAM internal bank: BA[1:0] = PAGE[1:0] = addr[17:16].
- The MMIO range is decoded on the bus and never reaches the SDRAM. In legacy mode, I/O also goes to FF0000 + port. Everything else in slot 3 is free RAM, for example for GPU surfaces, MS2 samples or a future RAM disk.
