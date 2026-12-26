# GPU Memory

The processor has three memory levels: ROM (program memory), cache (4 channels), and external memory via Wishbone.

## Memory Map

The 24-bit address space is `{PAGE[7:0], WORD[14:0], 1'b0}` — 256 pages of 64 KB each. ROM is a separate BRAM (`core_rom`), not part of the Wishbone address space.

{{auto:memory_map}}


## ROM

ROM stores the program. Synchronous, 1-cycle latency: the fetch output register latches `mem[fetch_addr]` on the next `posedge` while `fetch_en` is high — this is the instruction register (IR). The access port (`acc_we`/`acc_re`) shares the same BRAM: a read latches into `acc_rdata` on the next clock (valid one cycle later), a write stores on the next clock; `acc_we` has priority over `acc_re`.

## Cache

The cache is 4-channel, one word per pixel engine channel, plus a one-word posted write buffer shared by the channels. Each entry stores TAG (15 bits), DATA (16 bits), PAGE (8 bits), VALID, FULL, a 4-bit dirty mask per nibble, and the pending page change. Writes never read memory first. See the GPU cache section.

## Wishbone

The cache is a Wishbone master. It drives `wb_cyc`, `wb_stb`, `wb_we`, `wb_adr`, `wb_dat_o`, `wb_sel` (byte enables of a write) and waits for `wb_ack`. The state machine is `ST_IDLE / ST_FILL / ST_WRITEBACK`: a read miss performs `ST_FILL`, a `FLUSH` of a dirty channel performs `ST_WRITEBACK`, and any other dirty eviction goes to the write buffer, which drains on its own.

## On the Aleste LX (MiSTer)

On the Aleste LX the GPU shares the SDRAM with the CPU and video through `memory_arbiter` and `sdram_wishbone`.

{{auto:memory_map_mister}}

### SLOTS 3

{{auto:memory_map_slot3}}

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

{{auto:sdram_internal_banks}}

MiSTer (8 MB chip, 4096 rows × 256 columns × 4 banks) can't hold 16 MB. The arbiter folds the four slots into windows: slot 0 → 2 MB at 000000, slot 1 → 1 MB at 200000, slot 3 → 1 MB at 300000, and slot 2 (tape) → 4 MB at 400000. Beyond that, addresses repeat. It still uses the original row/column order (row from the low bits), without open-page mode.

### Practical notes

- For the fastest copies, put the source and the destination in different 64 KB pages whose addr[17:16] differ, so they use different internal banks.
- A full-screen copy within one 64 KB page alternates rows in the same bank. Each turnaround then costs a precharge and an activate. This is part of what limits S6 and S10.
- The usable SDRAM bandwidth with the current controller is about 27 MB/s.
