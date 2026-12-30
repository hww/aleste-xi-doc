# Pixel Engine

The pixel engine (`ch_addr_gen`, instance `u_pe`) holds a pixel index (20 bits: 15 integer, 4 fractional, 1 page-overflow) and a step (20 bits). The index defines the word (integer part) and position (fractional part); bit 19 is the page-overflow flag. The format (`MODE`) defines how many pixels per word.

## Formats

Five packed formats are supported: 1, 2, 4, 8, and 16 bpp. Codes 5..7 are reserved (read like 16 bpp, writes ignored). The format defines `k` (shift) and `mask` (position mask). Each format has its own pixels-per-word count. 1 bpp and 2 bpp are read-only in the RTL (`wr_en=0` in `get_fmt_info`).

**Table 1 — CHANNEL FORMAT (fmt, 3 bits)**

| Value | Name | Description |
| --- | --- | --- |
| 0 | <a id="16_bpp"></a>**16 bpp** | 1 pixel per word (k=0) |
| 1 | <a id="8_bpp"></a>**8 bpp** | 2 pixels per word (k=1); pos 0 = low byte (even address) |
| 2 | <a id="4_bpp"></a>**4 bpp** | 4 pixels per word (k=2); pos 0 = bits 7..4, pos 1 = bits 3..0 |
| 3 | <a id="2_bpp"></a>**2 bpp** | 8 pixels per word (k=3); SOURCE ONLY, writes forbidden |
| 4 | <a id="1_bpp"></a>**1 bpp** | 16 pixels per word (k=4); SOURCE ONLY, writes forbidden |
| 5 | <a id="RESERVED"></a>**RESERVED** | Reserved, writes forbidden |
| 6 | <a id="RESERVED"></a>**RESERVED** | Reserved, writes forbidden |
| 7 | <a id="RESERVED"></a>**RESERVED** | Reserved, writes forbidden |


*Fig. 13. Pixel format modes.*

## Index and Step

The index (`reg_idx`) is 20 bits. Bits `[18:4]` are the word, bits `[3:0]` are the position, bit `[19]` is the page-overflow flag. The step (`reg_step`) is 20 bits, added to the index after each completed access. The index is loaded through a shared 23-bit signed shifter that applies `>>> k` before storing; this is why `IDX`/`IDXH`/`STEP` are written as full pixel counts. Increment occurs on `access_done_i` (which is `blend_ack` from the blender), not on any separate cache-done signal.

## Pixel Path

The pixel path goes through several stages, from index to destination register.

**Table 2 — Pixel Path Stages**

| Stage | Signal | Description |
| --- | --- | --- |
| 1 | <a id="idx_stored"></a>**idx_stored** | 20-bit index (15 word, 4 position, 1 page overflow) |
| 2 | <a id="word_out"></a>**word_out** | 15-bit word (integer part) |
| 3 | <a id="gc_rdata"></a>**gc_rdata** | 16-bit data from cache |
| 4 | <a id="pb_pixel_out"></a>**pb_pixel_out** | 16-bit pixel from blender (read); on a write the blender sends pixel + bit mask to the cache |
| 5 | <a id="wdata"></a>**wdata** | Written to destination register |


## Timing

The timing diagram below shows a single pixel read operation.

![Pixel Read Timing](gen/pixel_read_timing.svg)

*Figure 1 — Pixel Read Timing*

<sub>Notes:<br>1) On read, pixel_blender unpacks combinatorially from frac_i and passes ack_o = cache_ack_o.<br>2) When cache_ack_o=1, x_busy drops, regfile latches R2 and pixel_engine advances IDX on posedge.</sub>

The blender (`ch_blender`) converts between the pixel and the 16-bit word. It has no state machine and does no read-modify-write:

- **Read:** the cache word is unpacked combinationally, `pixel = (word >> shift) & pix_mask`, and `ack_o` is the cache's ack.
- **Write:** a pixel write is a single cache access. The blender shifts the pixel into place (`rmw_dat_o = (pixel << shift) & mask`) and sends the mask of the bits it replaces (`rmw_msk_o = pix_mask << shift`). The cache merges the pixel into its word (see the GPU cache section); a write never reads memory first.
- **Write-protected formats** (1 bpp, 2 bpp and the reserved codes) are acknowledged after one cycle without touching the cache.
- `dat_o` carries read data only. It must not depend on the pixel being written, otherwise ALU → blender → operand mux would form a combinational loop.

![pixel_blender: combinational read; a write is one masked cache access](gen/timing_pixel_blender.svg)

*Figure 2 — pixel_blender: combinational read; a write is one masked cache access*

<sub>Notes:<br>1) Unpacks/packs pixels directly from raw frac_i using fmt_pkg masks (sh = ~frac_i & s_mask).<br>2) Write: rmw_dat_o = (pixel << sh) & mask, rmw_msk_o = pix_mask << sh; the cache merges the pixel into its word. ack_o = ack_i.<br>3) Write-protected formats (1bpp, 2bpp, reserved) are acknowledged after one cycle without a cache access.<br>4) dat_o carries read data only, so it never depends on the pixel being written (no ALU -> blender -> operand loop).</sub>

*Fig. 14. Pixel blender timing.*