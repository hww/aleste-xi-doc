**Memory Map (24-bit physical address = {PAGE[7:0], WORD[14:0], 1'b0})**

| Range | Name | Size | Access | Purpose |
| --- | --- | --- | --- | --- |
| `0x000000`–`0x3FFFFF` | <a id="SLOT_0"></a>**SLOT 0** | 4 MiB | rw | Legacy (CPC/520EX) RAM. mmu_legacy maps the CPC RAM and its expansion banks here. |
| `0x400000`–`0x7FFFFF` | <a id="SLOT_1"></a>**SLOT 1** | 4 MiB | rw | Legacy ROMs. The loader puts AL512.BIN (the 520EX ROM) at 400000; the lower ROM is its page 0. |
| `0x800000`–`0xBFFFFF` | <a id="SLOT_2"></a>**SLOT 2** | 4 MiB | rw | Tape image. The OSD loads CDT/TZX files at 800000, up to 4 MB. |
| `0xC00000`–`0xFFFFFF` | <a id="SLOT_3"></a>**SLOT 3** | 4 MiB | rw | Native (LX) memory, see below. |

<sub>Note. In RTL addr24 = {page[7:0], word[14:0], 1'b0}. Address space is 16 MB, divided into 256 pages of 64 KB each.</sub>
