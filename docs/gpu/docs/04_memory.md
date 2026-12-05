# GPU Memory

The processor has three memory levels: ROM (program memory), cache (4 channels), and external memory via Wishbone.

## Memory Map

The 24-bit address space is `{PAGE[7:0], WORD[14:0], 1'b0}` — 256 pages of 64 KB each. ROM is a separate BRAM (`core_rom`), not part of the Wishbone address space.

![Memory Map (24-bit physical address = {PAGE[7:0], WORD[14:0], 1'b0})](gen/memory_map.svg)

**Table 1 — Memory Map (24-bit physical address = {PAGE[7:0], WORD[14:0], 1'b0})**

| Range | Name | Size | Access | Purpose |
| --- | --- | --- | --- | --- |
| `0x000000`–`0x00FFFF` | <a id="PAGE_0x00"></a>**PAGE 0x00** | 64 KiB | rw | Page 0 (64 KB) |
| `0x010000`–`0xFEFFFF` | <a id="..."></a>**...** | 16256 KiB | rw | Pages 1..254 (each 64 KB) |
| `0xFF0000`–`0xFFFFFF` | <a id="PAGE_0xFF"></a>**PAGE 0xFF** | 64 KiB | rw | Page 255 (last 64 KB) |

**Notes:**

- In RTL addr24 = {page[7:0], word[14:0], 1'b0}. Address space is 16 MB, divided into 256 pages of 64 KB each.



## ROM

ROM stores the program. Synchronous, 1-cycle latency: the fetch output register latches `mem[fetch_addr]` on the next `posedge` while `fetch_en` is high — this is the instruction register (IR). The access port (`acc_we`/`acc_re`) shares the same BRAM: a read latches into `acc_rdata` on the next clock (valid one cycle later), a write stores on the next clock; `acc_we` has priority over `acc_re`.

## Cache

The cache is 4-channel, one word per pixel engine channel, plus a one-word posted write buffer shared by the channels. Each entry stores TAG (15 bits), DATA (16 bits), PAGE (8 bits), VALID, FULL, a 4-bit dirty mask per nibble, and the pending page change. Writes never read memory first. See the GPU cache section.

## Wishbone

The cache is a Wishbone master. It drives `wb_cyc`, `wb_stb`, `wb_we`, `wb_adr`, `wb_dat_o`, `wb_sel` (byte enables of a write) and waits for `wb_ack`. The state machine is `ST_IDLE / ST_FILL / ST_WRITEBACK`: a read miss performs `ST_FILL`, a `FLUSH` of a dirty channel performs `ST_WRITEBACK`, and any other dirty eviction goes to the write buffer, which drains on its own.

## On the Aleste LX (MiSTer)

On the Aleste LX the GPU shares the SDRAM with the CPU and video through `memory_arbiter` and `sdram_wishbone`.

![Memory Map (24-bit physical address = {PAGE[7:0], WORD[14:0], 1'b0})](gen/memory_map_mister.svg)

**Table 2 — Memory Map (24-bit physical address = {PAGE[7:0], WORD[14:0], 1'b0})**

| Range | Name | Size | Access | Purpose |
| --- | --- | --- | --- | --- |
| `0x000000`–`0x3FFFFF` | <a id="SLOT_0"></a>**SLOT 0** | 4 MiB | rw | Legacy (CPC/520EX) RAM. mmu_legacy maps the CPC RAM and its expansion banks here. |
| `0x400000`–`0x7FFFFF` | <a id="SLOT_1"></a>**SLOT 1** | 4 MiB | rw | Legacy ROMs. The loader puts AL512.BIN (the 520EX ROM) at 400000; the lower ROM is its page 0. |
| `0x800000`–`0xBFFFFF` | <a id="SLOT_2"></a>**SLOT 2** | 4 MiB | rw | Tape image. The OSD loads CDT/TZX files at 800000, up to 4 MB. |
| `0xC00000`–`0xFFFFFF` | <a id="SLOT_3"></a>**SLOT 3** | 4 MiB | rw | Native (LX) memory, see below. |

**Notes:**

- In RTL addr24 = {page[7:0], word[14:0], 1'b0}. Address space is 16 MB, divided into 256 pages of 64 KB each.


### SLOTS 3

![Memory Map (24-bit physical address = {PAGE[7:0], WORD[14:0], 1'b0})](gen/memory_map_slot3.svg)

**Table 3 — Memory Map (24-bit physical address = {PAGE[7:0], WORD[14:0], 1'b0})**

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


- **SDRAM controller** (`OPEN_PAGE=1`):
  - one open row per bank, with no auto-precharge;
  - a request to the open row of its bank goes straight to READ/WRITE; another row costs PRECHARGE + ACTIVE;
  - writes are acknowledged 2 cycles after their command, and `wb_sel` drives DQM;
  - refresh runs in idle gaps: up to 7 refreshes can be pending, and one is forced with 4 pending, so it never delays a video read past its deadline.
- **Address map** (`memory_arbiter`):
  - bank = the two low bits of the 64 KB page (`addr[17:16]`);
  - row = `{addr[23:18], addr[15:10]}`;
  - column = `addr[9:1]`.

  Consecutive words share a 1 KB row, and consecutive pages fall in different banks: C4 → bank 0, C5 → 1, C6 → 2, C7 → 3.
- **Rule for software:** keep textures, tiles and fonts out of the banks of the framebuffers being drawn (`page & 3`). Otherwise every read of a graphic closes the row of the screen being written. Moving GPUDEMO's graphics from pages 21h–26h to 27h/28h made the tile scene 10% faster and the parallax scene 6% faster.

### How an address lands on the SDRAM chip

MiSTer (32 MB chip, 16-bit words, 8192 rows × 512 columns × 4 internal banks). The memory arbiter builds the word address like this:

```c++
// NOTE: internal bank = low 2 bits of the 64 KB page
BA[1:0]   = addr[17:16]                    
ROW[12:0] = {1'b0, addr[23:18], addr[15:10]}
// NOTE: addr[0] selects the byte
COL[8:0]  = addr[9:1]                     
```

- A row is 1 KB. Sequential words stay in one open row (the controller uses OPEN_PAGE), so linear reads and writes are mostly row hits.
- Consecutive 64 KB pages fall into different internal banks (C4xxxx → 0, C5xxxx → 1, C6xxxx → 2, C7xxxx → 3). A copy between two such pages keeps both rows open, with no precharge or activate between the read and the write. That's the reason for this layout.
- ROW bit 12 is always 0, so only 16 MB of the 32 MB chip is used.
- Refresh is explicit: one auto-refresh every 7.2 µs, issued in idle gaps, and forced after 4 are pending. The original design relied on the video scan for refresh, but that didn't cover the ROM area.

![SDRAM Internal Banks Mapping (BA[1:0] = addr[17:16], 4 Banks x 4 MB)](gen/sdram_internal_banks.svg)

**Table 4 — SDRAM Internal Banks Mapping (BA[1:0] = addr[17:16], 4 Banks x 4 MB)**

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


MiSTer (8 MB chip, 4096 rows × 256 columns × 4 banks) can't hold 16 MB. The arbiter folds the four slots into windows: slot 0 → 2 MB at 000000, slot 1 → 1 MB at 200000, slot 3 → 1 MB at 300000, and slot 2 (tape) → 4 MB at 400000. Beyond that, addresses repeat. It still uses the original row/column order (row from the low bits), without open-page mode.

### Practical notes

- For the fastest copies, put the source and the destination in different 64 KB pages whose addr[17:16] differ, so they use different internal banks.
- A full-screen copy within one 64 KB page alternates rows in the same bank. Each turnaround then costs a precharge and an activate. This is part of what limits S6 and S10.
- The usable SDRAM bandwidth with the current controller is about 27 MB/s.
