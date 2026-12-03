**Memory Map (24-bit physical address = {PAGE[7:0], WORD[14:0], 1'b0})**

| Range | Name | Size | Access | Purpose |
| --- | --- | --- | --- | --- |
| `0xC00000`–`0xC0FFFF` | <a id="BANKS_0x00_-_0x03"></a>**BANKS 0x00 - 0x03** | 64 KiB | rw | LX.ROM (BIOS image, loaded by the OSD) |
| `0xC10000`–`0xC3FFFF` | <a id="BANKS_0x04_-_0x0F"></a>**BANKS 0x04 - 0x0F** | 192 KiB | rw | Free RAM (192 KB) |
| `0xC40000`–`0xC47FFF` | <a id="BANKS_0x10_-_0x11"></a>**BANKS 0x10 - 0x11** | 32 KiB | rw | Text and 16k1b video memory. The track buffer of fat_load sits briefly in bank 11h. |
| `0xC48000`–`0xC7FFFF` | <a id="BANKS_0x12_-_0x1F"></a>**BANKS 0x12 - 0x1F** | 224 KiB | rw | Free RAM (224 KB) |
| `0xC80000`–`0xC8BFFF` | <a id="BANKS_0x20_-_0x22"></a>**BANKS 0x20 - 0x22** | 48 KiB | rw | LX-DOS (LXDOS.SYS), with its stack at C000h |
| `0xC8C000`–`0xC8FFFF` | <a id="BANK_0x23"></a>**BANK 0x23** | 16 KiB | rw | Free RAM (16 KB) |
| `0xC90000`–`0xC9BFFF` | <a id="BANKS_0x24_-_0x26"></a>**BANKS 0x24 - 0x26** | 48 KiB | rw | The running .COM program (TPA 0000–BEFF) |
| `0xC9C000`–`0xFEFFFF` | <a id="BANKS_0x27_-_0xFB"></a>**BANKS 0x27 - 0xFB** | 3408 KiB | rw | Free RAM (3408 KB) |
| `0xFF0000`–`0xFF07FF` | <a id="BANKS_0xFC_-_0xFD"></a>**BANKS 0xFC - 0xFD** | 2 KiB | rw | MMIO: PIC, palette, CRTC, GPU, DMA, MS2, keyboard, FDC… |
| `0xFF0800`–`0xFFFFFF` | <a id="BANKS_0xFC_-_0xFF"></a>**BANKS 0xFC - 0xFF** | 62 KiB | rw | Free RAM (62 KB, upper part of page 0xFF above MMIO) |

**Notes:**

- The MMIO range is decoded on the bus and never reaches the SDRAM. In legacy mode, I/O also goes to FF0000 + port. Everything else in slot 3 is free RAM, for example for GPU surfaces, MS2 samples or a future RAM disk.
