# libp3d: 2D / Pseudo-3D Graphics Engine Library Architecture: Design Revision 7 + Implementation Status Revision 8

> **Part of the LX display documentation set.** Start at the [documentation map](index.md). This document is the **application-level graphics library** (libp3d): the Table Bank, the scene data structures, the GPU call ABI and the asset pipeline. The system layers below it are specified in [display-input-architecture.md](display-input-architecture.md) (architecture), [screen-manager.md](screen-manager.md) and [gpu-display-drivers.md](gpu-display-drivers.md).
>
> Related documents outside this set: [GPU Memory](../gpu/04_memory.md), [MMU API](../bios/02-driver-architecture.md), [BIOS Specification](../bios/02-driver-architecture.md).

## 1. Purpose, Scope and Central Idea

The library provides the **API and data structures** for building 2D and pseudo-3D games on a Z80 (conductor) + Software GPU (shaders) architecture. Resolution, bpp and clock frequencies belong to the runtime environment (Appendix A); the library defines:

- **Functionality**: what the engine can do;
- **Data structures**: the Table Bank and everything inside it;
- **Methods**: `publish`, calls, dispatching, degradation;
- **API**: how the Z80 invokes shaders, passes arguments and reads statuses;
- **Asset format**: how graphics reach the GPU without unpacking.

**Out of scope (deferred):** detailed memory map, GPU ISA, ID naming conventions in Z80 code, unified `FRAME` entry point.

### 1.1. Central idea: the Table Bank

The unit of data for the GPU is a **Table Bank**: a self-describing 64 KB bank that holds everything the GPU needs to draw a scene: a directory, the scene tables (viewports, layers, sprites, tile maps), text buffers, fonts, shader programs and, optionally, the pixel data itself. A Table Bank is a complete block. There can be several of them (a level, a HUD, a menu), and switching the active bank switches the whole scene.

Rules:

1. **The number, kinds and positions of tables are not fixed.** A directory at the start of the bank lists them.
2. **Every table whose elements need external data carries its own data bank pointer** (sprite tables, tile maps, fonts). Elements store 16-bit offsets inside that bank.
3. **The font pointer lives in the descriptor of the text buffer, not in the buffer.** The text buffer is pure data.
4. **Everything the Z80 writes at runtime lives in the first 16 KB (control page)**, so one Z80 page mapping covers all of it.
5. **The Z80 never handles 24-bit addresses.** It works with a bank number (8 bits), a table index (8 bits) and an element index (16 bits).
6. **Draw order is call order.** There is no GPU-side sorting.

### 1.2. Dependency map

```text
GpuArgs (call block, 24 B, fixed address)
 |-- table ----> Directory entry (TableDesc)
 |-- viewport -> Viewport (clipping + camera)

BankHeader (32 B) -> Directory: TableDesc[] (16 B each)
 |-- VIEWPORTS  -> Viewport[]
 |-- LAYERS     -> Layer[] --- map -----> TILEMAP / BITMAP table
 |                         |-- shift_tbl -> SHIFTS table
 |-- SPRITES    -> Sprite[] -- frame ---> FrameDesc[] (FRAMES table, via aux)
 |                    (data_bank = bank holding the pixels)
 |-- TILEMAP    -> tile words (u16); data_bank = bank holding tile pixels
 |-- TEXT       -> Character[]; aux -> FONT table (glyph bitmaps in its bank)
 |-- REMAP / BLEND / PALETTE -> look-up tables
 |-- SHADERS    -> shader pack to load into GPU program memory
```

---

## 2. Execution Model

### 2.1. Roles

- **Z80 (conductor):** updates the control page, writes the argument block, invokes shaders by ID, and either waits for completion or works in the frame window until the GPU is ready.
- **GPU (executor):** takes the call, applies the Viewport context once, runs the shader and writes to the framebuffer (or to RAM).

### 2.2. Frame loop

```text
loop:
  1. publish    Z80 writes game state into the control page tables
  2. submit     Z80 writes GpuArgs (only when BUSY=0) and calls a shader by ID;
                typically 5-10 calls per frame
  3. window     Z80 works in private RAM: logic N+1, audio, background tasks
  4. wait_done  GPU finishes (DONE)
  5. swap       Z80 requests a buffer swap (takes effect on V-Blank)
```

**Frame time:** `T = T_publish + max(T_gpu, T_logic) + V-Blank wait`. Between calls the GPU idles for the time the Z80 needs to rewrite `GpuArgs` (a few hundred Z80 cycles). This is acceptable for 5-10 calls per frame and is the price of the simple conductor model.

### 2.3. Table ownership

| Phase | Control page (tables) | Z80 private RAM | Framebuffer |
| :-- | :-- | :-- | :-- |
| `publish` | Z80 writes | Z80 writes | free / waiting for V-Blank |
| `render` | **GPU reads** | Z80 writes | GPU writes (back buffer) |
| after `DONE` | free | Z80 writes | swap requested |

The Z80 must not modify a bank the GPU is currently using. `GpuArgs` is written only when `BUSY=0`. Static areas (frames, fonts, pixels, shader packs) are never written by the Z80 during rendering.

### 2.4. Swap is a request, not a wait

The Z80 writes the `SWAP` register without blocking. The flip happens at the nearest V-Blank. If rendering misses V-Blank, a **frame hold** occurs (the previous frame stays on screen) and the frame period becomes a multiple of V-Blank.

---

## 3. Memory and the Table Bank

### 3.1. Banks

The GPU operates on 64 KB banks. Adjacent banks reside in separate SDRAM banks assigned to different bus masters, so reading from one bank while writing to its neighbour does not conflict. One bank is dedicated to the video tables. The operating system uses it; an application with a custom rendering pipeline may allocate its own table bank. **SBANK 1** is recommended, because **SBANK 2** and **SBANK 3** are reserved for the visible and hidden framebuffers.

> **Note (display set).** Where the display buffers live is decided by the display driver and reported to other components as a Surface; applications and tools do not choose these banks ([gpu-display-drivers.md](gpu-display-drivers.md), section 5.2; [open-issues.md](open-issues.md), A8).

![Video Table Buffer](gen/p3d_buffers.svg)

*Figure 1 — Video Table Buffer*

Guidelines:

- Put the pixel data banks away from the framebuffer banks (different SDRAM banks), so reads and writes proceed in parallel.
- The table bank is read-mostly for the GPU and write-mostly for the Z80 only in its control page.

### 3.2. Table Bank layout

```text
+0x0000  BankHeader                32 B
+0x0010  TableDesc[]               16 B each (first descriptor at 0x0010)
  ...    Control page (0x0000-0x3FFF = exactly one 16 KB Z80 page):
         Viewports, Layers, Sprite tables, Text buffers, Shift tables
+0x4000  Static area (three Z80 pages):
         Frame tables, tile maps, fonts, LUTs, shader packs, pixel data
```

The builder places every table the Z80 modifies at runtime inside the control page and verifies that it fits. Typical control page use: header and directory under 1 KB, 4 viewports (64 B), 8 layers (256 B), 200 sprites (2 KB), a 40x30 text buffer (2.4 KB), a few 240-entry shift tables (480 B each). This leaves most of the 16 KB free.

### 3.3. BankHeader (32 bytes, offset 0x0000)

```c
struct BankHeader {        // 32 bytes, offset 0x0000
    u16 signature;         // format signature
    u8  version;
    u8  bank_id;           // physical bank this image was built for (consistency check)
    u8  dir_count;         // number of TableDesc entries
    u8  flags;             // b0: contains a shader pack
    u16 dir_offset;        // directory offset (default 0x0020)
    u8  remap_tbl;         // directory index of the active REMAP table (0xFF = none)
    u8  blend_tbl;         // directory index of the active BLEND table (0xFF = none)
    u8  shaders_tbl;       // directory index of the default SHADERS table (0xFF = none)
    u8  _r[21];            // pad to 32 bytes (word 0x0010 = start of Directory)
};
```

See `p3d_abi.h` for the canonical definition.

### 3.4. TableDesc: one directory entry (16 bytes)

TableDesc (16 bytes) is a self-describing descriptor ("passport") for a single table inside the Table Bank directory. Because table locations and counts are not hardcoded, the GPU uses a 1-byte directory index from GpuArgs to look up the corresponding TableDesc and read its type (kind), memory location (src_bank, src_offset), element count (count), separate pixel data bank (dst_bank, dst_offset), companion table link (aux, e.g., font for a text buffer), and format parameters (w, h, param0, param1). This allows the Z80 to reference resources using compact 1-byte indexes instead of 24-bit addresses.

```c
struct TableDesc {         // 16 bytes
    u16 kind;              // P3dTableKind (see [`p3d_table_kind`](gen/p3d_table_kind.md))
    u16 flags;             // TBL_TEXT: P3D_TEXT_FLAG_TRANSPARENT_BG
    u16 count;             // number of elements
    u16 src_bank;          // bank holding the table array itself
    u16 src_offset;        // byte offset of the array inside src_bank
    u16 dst_bank;          // bank holding element data (pixels, glyphs, ...)
    u16 dst_offset;        // byte offset inside dst_bank
    u16 w;                 // width (pixels, tiles or columns)
    u16 h;                 // height (pixels, tiles or rows)
    u16 aux;               // TBL_TEXT: index of TBL_FONT; TBL_PARTICLES: byte offset of FrameDesc
    u16 param0;            // TBL_TILEMAP: P3D_TM_TILE_SIZE_PACK; TBL_TEXT: pal_base; TBL_FONT: first_char
    u16 param1;            // TBL_TILEMAP: tile index mask
    u16 _reserved[4];
};
```

Bank numbers are absolute (the memory map is static and built by the tool, so no relocation is needed). Normally `src_bank` equals the table bank itself. Large arrays (a big level map) may live in another bank.

**Table 1 — TableDesc.kind (P3dTableKind)**

| Value | Name | Description |
| --- | --- | --- |
| 1 | <a id="TBL_VIEWPORTS"></a>**TBL_VIEWPORTS** | Viewport array |
| 2 | <a id="TBL_LAYERS"></a>**TBL_LAYERS** | Layer array |
| 3 | <a id="TBL_SPRITES"></a>**TBL_SPRITES** | Sprite array |
| 4 | <a id="TBL_FRAMES"></a>**TBL_FRAMES** | FrameDesc array |
| 5 | <a id="TBL_TILEMAP"></a>**TBL_TILEMAP** | Tilemap (row-major u16 words) |
| 6 | <a id="TBL_BITMAP"></a>**TBL_BITMAP** | Bitmap / texture |
| 7 | <a id="TBL_SHIFTS"></a>**TBL_SHIFTS** | Shift table (i16 per line) |
| 8 | <a id="TBL_TEXT"></a>**TBL_TEXT** | Text buffer (Character[]) |
| 9 | <a id="TBL_FONT"></a>**TBL_FONT** | Font (1 bpp glyph bitmaps) |
| 10 | <a id="TBL_REMAP"></a>**TBL_REMAP** | Remap LUT (256 B) |
| 11 | <a id="TBL_BLEND"></a>**TBL_BLEND** | 2D blend LUT (one whole bank) |
| 12 | <a id="TBL_PALETTE"></a>**TBL_PALETTE** | Palette preset |
| 13 | <a id="TBL_SHADERS"></a>**TBL_SHADERS** | Shader pack (design-level) |
| 14 | <a id="TBL_PARTICLES"></a>**TBL_PARTICLES** | Particle array |
| 128 | <a id="TBL_USER_BASE"></a>**TBL_USER_BASE** | Design-level: user-defined table kinds start here |


| Kind | ID | Element | `src_bank` / `src_offset` point at | `dst_bank` | `aux` | Other fields |
| :-- | :-: | :-- | :-- | :-- | :-- | :-- |
| VIEWPORTS | 1 | `Viewport` (16 B) | Viewport array | not used | not used |  |
| LAYERS | 2 | `Layer` (32 B) | Layer array | not used | not used |  |
| SPRITES | 3 | `Sprite` (10 B) | Sprite array | **pixel bank of all its sprites** | FRAMES table |  |
| FRAMES | 4 | `FrameDesc` (8 B) | frame array | not used | not used | offsets are relative to the data bank of the SPRITES table using it |
| TILEMAP | 5 | tile word `u16` | map array (row-major) | **pixel bank of its tiles** | not used | `w`,`h` = map size in tiles; `param0` = `P3D_TM_TILE_SIZE_PACK` (log2 tile width in low nibble, log2 tile height in high nibble); `param1` = tile mask (section 4); flags: b0 = 4 bpp, b1 = `HAS_PRIO` (set by builder if any tile has `P3D_TILE_FLAG_PRIO=1`) |
| BITMAP | 6 | pixel `u8` | pixel array | not used | not used | `w`,`h` = size (powers of two for wrapping) |
| SHIFTS | 7 | `i16` | shift array | not used | not used | `count` = lines; flag b0 = axis (0 rows, 1 columns) |
| TEXT | 8 | `Character` (2 B) | cell array | not used | **FONT table** | `w`,`h` = columns, rows; `param0` = palette base; `flags` bit 0 = `P3D_TEXT_FLAG_TRANSPARENT_BG` |
| FONT | 9 | 1 bpp glyph bitmap | glyph array | not used | not used | `count` = glyphs, `w`,`h` = glyph size, `param0` = first character code |
| REMAP | 10 | 256 B LUT | LUT array | not used | not used |  |
| BLEND | 11 | 2D LUT (one whole bank) | LUT bank | not used | not used | 256x256 bytes = exactly 64 KB |
| PALETTE | 12 | RGB triplet | palette preset | not used | not used | for `fade` and palette cycling |
| SHADERS | 13 | shader pack | pack image | not used | not used | see section 7 (design-level) |
| PARTICLES | 14 | Particle (4 B) | particle array | not used | not used | lightweight coordinate pairs (`i16 x`, `i16 y`); optional extension |
| user | 128+ |  |  |  |  | `TBL_USER_BASE = 128`: free for applications |

---

## 4. Tile Addressing

The hot path of a tile layer reads one tile word per cell and must turn it into a pixel address. The design goal is the cheapest possible computation on the GPU.

### 4.1. Options considered

| Option | Address computation | Cost per tile | Limits |
| :-- | :-- | :-- | :-- |
| A. Index in the low bits | `base + ((w & 0x3FF) << k)` | AND + shift + add | 1024 tiles, flags above the index |
| B. Index in the low bits + lookup table | `table[w & 0x3FF]` | AND + extra memory read | any tile placement, but the table costs memory and a read |
| **C. Pre-scaled offset in the word (chosen)** | `w & mask` | **one AND** | tile size is a power of two, at least 16 bytes |

### 4.2. Rule (option C)

A tile occupies `2^k` bytes (`k` = log2 of tile width x height x bytes per pixel). **The tile word is the byte offset of the tile inside the data bank with its low `k` bits used as flags.**

```text
   15                         k  k-1                 0
  +-----------------------------+---------------------+
  |  tile offset (high bits)    |  flags (low k bits) |
  +-----------------------------+---------------------+

  pixel offset in data bank = word & TableDesc.param1
  flags                     = word & ~TableDesc.param1
```

![Tilemap Cell Word (u16)](gen/p3d_map_tile.svg)

*Figure 2 — Tilemap Cell Word (u16)*

Bits 0-3 are the same for every tile size:

| Bit | Name | Meaning |
| :-: | :-- | :-- |
| 0 | `FLIP_X` | design-level: mirror horizontally; **not implemented** in current `sh_tilemap.asm` |
| 1 | `FLIP_Y` | design-level: mirror vertically; **not implemented** in current `sh_tilemap.asm` |
| 2 | `PRIO` | `P3D_TILE_FLAG_PRIO = 0x0004`; drawn in the `P3D_LAYER_FLAG_TM_PASS_HIGH = 1` pass |
| 3 | `OPAQUE` | `P3D_TILE_FLAG_OPAQUE = 0x0008`; tile has no transparent pixels: copy as a block (data property, set by the tool) |
| 4 .. k-1 | extension | available when `k > 4`; reserved (per-tile palette is not used) |

| Tile | Bytes | `k` | Mask (`param1`) | Tiles per bank | Extension bits |
| :-- | :-: | :-: | :-: | :-: | :-: |
| 4x4, 8 bpp | 16 | 4 | `0xFFF0` | 4096 | 0 |
| 8x8, 4 bpp | 32 | 5 | `0xFFE0` | 2048 | 1 |
| 8x8, 8 bpp | 64 | 6 | `0xFFC0` | 1024 | 2 |
| 16x16, 4 bpp | 128 | 7 | `0xFF80` | 512 | 3 |
| 16x16, 8 bpp | 256 | 8 | `0xFF00` | 256 | 4 |
| 32x32, 8 bpp | 1024 | 10 | `0xFC00` | 64 | 6 |

`k` is decoded from `TableDesc.param0` (`P3D_TM_TILE_SIZE_PACK`: low nibble = log2 tile width, high nibble = log2 tile height); the mask is stored in `TableDesc.param1`.

### 4.3. Algorithm

```text
; once per layer call (context setup)
mask    = TILEMAP.param1
rd_page = TILEMAP.dst_bank         ; the channel's read page = the tile pixel bank

; per map cell (hot loop)
w   = map[i]                       ; one 16-bit read
off = w & mask                     ; tile pixel address inside rd_page
if off == 0:           skip        ; empty tile, pixels are not read
if (w & PRIO) != pass: skip        ; priority pass filter
fl  = w & 0x000F                   ; PRIO, OPAQUE (FLIP_X/FLIP_Y design-level)
src = rd_page : off                ; no shift, no multiply, no table
```

Consequences:

- **The slot at offset 0 of every tile data bank is a reserved empty tile.** The tool guarantees it. Tile word `0` and any word with only flags set draw nothing.
- The map is generated with absolute offsets, so the tileset can sit anywhere inside its bank and several tilesets can share one bank.
- A bank holds `2^(16-k)` tiles. Larger tilesets use several TILEMAP tables (one per bank).
- A flag is cheaper than a shader variant. `OPAQUE` is a per-tile data property, so a mixed layer takes the block-copy path for solid tiles without a separate shader.
- **Priority pass skipping (`HAS_PRIO`):** If neither `Layer.flags` (`P3D_LAYER_FLAG_TM_PASS_HIGH` capability) nor `TILEMAP.flags` indicates priority tiles in the map, the second pass (`param = 1`) is skipped completely without scanning the map.
- **Tile animation is data-driven:** No animation counters are stored in the tile word. For localized animations with independent speeds or phases, the Z80 updates the 2-byte tile word(s) directly in the TILEMAP. For global animations affecting all identical tiles simultaneously (e.g., water), the Z80 copies the next frame's pixel block into the target tileset slot using `COPY`.

---

## 5. Scene Data Structures

All structures are little-endian, packed and 16-bit aligned. Structure sizes follow the powers of two (8, 16, 32 bytes), so element addresses are computed with shifts: `base + (i << 3)`, `<< 4`, `<< 5`.

### 5.1. GpuArgs & Packet Header (ROM Window `0x0FE0..0x0FEB`, word addresses)

The GPU bootloader uses a **3-word packet header**:

```c
struct GpuPacketHeader {
    u16 load_words;        // number of 16-bit words to copy into ROM (0 = jump only)
    u16 load_addr;         // target 32-bit word address in ROM
    u16 entry_addr;        // execution start address after loading (0xFFFF = load only & HALT)
};
```

For shader invocations, the argument block is loaded atomically into the reserved ROM window at **`0x0FE0`** (`load_words = 12`, `load_addr = 0x0FE0`, `entry_addr = 0x0020 + shader_id`) and read directly by `prologue_args` from internal ROM without external SDRAM latency. The current ABI defines **24 bytes = 12 words**:

```c
struct GpuClientArgs {     // 16 bytes = 8 words, ROM 0x0FE0..0x0FE7
    u8  table;             // directory index of the table to process
    u8  viewport;          // index inside the VIEWPORTS table
    u16 first;             // first element
    u16 count;             // number of elements (0 = all remaining)
    u16 param;             // high byte = data table index (map); low byte = viewport index (when called from sh_layers)
    u8  flags;             // same mask as Layer.flags (p3d_layer_flags); shift_tbl lives in Layer.shift_tbl
    u8  _r0;
    u16 _r1;
    u16 fb_pitch;          // line pitch / framebuffer width in pixels (0 = 320)
    u16 fb_fmt;            // P3dFbFormat: 0 = 8 bpp, 1 = 16 bpp, 2..4 = 4/2/1 bpp
};

struct SysArgs {           // 8 bytes = 4 words, ROM 0x0FE8..0x0FEB, filled by Screen Manager
    u8  fb_page;           // first bank of the back buffer
    u8  table_page;        // table bank
    u8  screen;            // screen identifier
    u8  flags;             // design-level: not used in current firmware
    i16 org_x;             // area offset X
    i16 org_y;             // area offset Y
};

struct GpuArgs {           // 24 bytes = 12 words, ROM 0x0FE0..0x0FEB
    u8  table;
    u8  viewport;
    u16 first;
    u16 count;
    u16 param;
    u8  flags;
    u8  _r0;
    u16 _r1;
    u16 fb_pitch;
    u16 fb_fmt;
    u8  fb_page;
    u8  table_page;
    u8  screen;
    u8  sys_flags;
    i16 org_x;
    i16 org_y;
};
```

The 16-byte `GpuArgs` from Revision 7 is superseded by the 24-byte layout above.

> **Planned change.** The architecture document extends the system block with the Surface format and pitch and drops the region origin ([display-input-architecture.md](display-input-architecture.md), section 10). It differs from the layout above in several points; see [open-issues.md](open-issues.md), A1. `load_words` was 8 in an earlier text of this section; it is 12 for the 24-byte block (B6).

### 5.2. Viewport (16 bytes)

Clipping and camera of a rendering context. The GPU sets the context once per call and then renders a batch of content into it, without re-reading the camera for every primitive.

```c
struct Viewport {          // 16 bytes
    i16 min_x, max_x;      // clipping bounds
    i16 min_y, max_y;
    i16 cam_x, cam_y;      // camera, integer pixels (world -> viewport)
    u8  cam_fx, cam_fy;    // fraction, reserved for GPU-side parallax extensions
    u8  flags;             // design-level: not used in current firmware (fw/viewport.asm)
    u8  bg_color;
};
```

- Each viewport has its own camera. Several viewports give split-screen, portals or a HUD (zero camera). A text window is also a viewport.
- The Z80 keeps the sub-pixel camera (16.16) in private RAM and publishes the integer part. The GPU never uses the fraction, so published tables carry integer positions.
- Clipping is enforced at the hardware channel level by boundary comparators (`min_x`, `max_x`, `min_y`, `max_y`), preventing out-of-bounds pixels from touching adjacent memory.

See `p3d_abi.h` for the canonical definition.

### 5.3. Layer (32 bytes)

A background, tile map, bitmap or floor layer.

```c
struct Layer {             // 32 bytes
    u8  flags;             // P3D_LAYER_FLAG_* | P3D_LAYER_FLAG_TM_* (see [`p3d_layer_flags`](gen/p3d_layer_flags.md))
    u8  shader;            // low byte of the vector address: SH_TILEMAP & 0xFF = 0x30 (no -0x20); full address = 0x00 | shader
    u8  vp;                // Viewport index
    u8  map;               // directory index of the TILEMAP / BITMAP table
    u8  shift_tbl;         // directory index of a SHIFTS table or P3D_SHIFT_TBL_NONE (0xFF)
    u8  remap;             // remap LUT index in the active REMAP table (0 = identity)
    u8  blend;             // blend LUT selector (0 = none)
    u8  pal_base;          // palette base for 4 bpp tiles (unused in 8 bpp)
    u16 par_x, par_y;      // parallax multiplier 8.8 (used by Z80 library / extensions)
    i16 scroll_x, scroll_y;// precomputed scroll, integer pixels (written by the Z80)
    u8  kparam[16];        // shader parameters (e.g. FLOOR: horizon, scale, angle, position)
};
```

The tile data bank, tile size and mask are not in the layer: they belong to the TILEMAP table (`dst_bank`, `param0`, `param1`), so a layer cannot disagree with its map.

![Layer.flags / GpuClientArgs.flags (u8)](gen/p3d_layer_flags.svg)

*Figure 3 — Layer.flags / GpuClientArgs.flags (u8)*

<sub>Note. GpuClientArgs.flags uses the same mask. shift_tbl lives in Layer.shift_tbl; direct calls to sh_bitmap/sh_floor/sh_tilemap_scroll do not initialize it.</sub>

`GpuClientArgs.flags` uses the same mask. `shift_tbl` lives in `Layer.shift_tbl`; direct calls to `sh_bitmap`/`sh_floor`/`sh_tilemap_scroll` do not initialize it.

### 5.4. Sprite (10 bytes)

```c
struct Sprite {            // 10 bytes
    i16 x, y;              // anchor/pivot position in Viewport space
    u16 frame_addr;        // word address of FrameDesc in the sprite bank
    u16 shader;            // full 16-bit vector address SH_SPRITES_* (0x0037..0x003A)
    u16 arg;               // P3D_SPR_ARG_FLIP_X | P3D_SPR_ARG_FLIP_Y | (color/pal & P3D_SPR_ARG_PAL_MASK)
};
```

- `shader = 0` (or `SH_NOP`) means inactive.
- `x`, `y` represent the logical anchor point (e.g., feet of a character), not the top-left corner of the trimmed bounding box.
- `P3D_SPR_ARG_FLIP_X` and `P3D_SPR_ARG_FLIP_Y` are decoded **once per sprite in the common prologue** before the jump to the shader; they mirror the anchor offset (`w - 1 - ax` / `h - 1 - ay`) and set the channel increments.
- Size, stride, anchor (`ax`, `ay`) and pixel offset come from the `FrameDesc` (up to 256x256). A large sprite is one sprite.
- Scaling is a separate shader with its parameter in `arg`.
- Metasprites and animation are handled by the Z80 library (section 6.5).

![Sprite.arg / Particle.arg (u16)](gen/p3d_sprite_arg.svg)

*Figure 4 — Sprite.arg / Particle.arg (u16)*

<sub>Note. Particle.arg uses the same bit layout plus P3D_PARTICLE_ARG_INACTIVE = 0xFFFF to skip an inactive particle.</sub>

`Particle.arg` uses the same bit layout plus `P3D_PARTICLE_ARG_INACTIVE = 0xFFFF` to skip an inactive particle.

### 5.5. FrameDesc (8 bytes, in a FRAMES table)

```c
struct FrameDesc {         // 8 bytes
    u16 offset;            // first pixel, byte offset inside the data bank of the sprite table
    u16 stride;            // bytes per source row (atlas width)
    u16 w;                 // trimmed width (u16; up to 256)
    u16 h;                 // trimmed height (u16; up to 256)
    i16 ax;                // anchor X offset inside the trimmed frame
    i16 ay;                // anchor Y offset inside the trimmed frame
};
```

Frame index `0` means no frame; the shader skips it. A sprite sheet larger than one bank is split into several sprite tables, each with its own data bank and frame table.

---

## 6. Assets

### 6.1. Pipeline

**PIX is a disk storage format.** It is too complex for the runtime. A PC build tool (the **bank builder**) converts PIX files into flat **bank images** that are loaded into RAM as they are. The Z80 never unpacks PIX (unpacking costs 20-50 cycles per byte).

The bank builder:

1. packs sprite sheets, tilesets, maps, bitmaps, fonts, LUTs and shader packs into banks;
2. trims transparent margins around sprite frames and writes `w`, `h`, `ax`, `ay` into `FrameDesc`;

> **Editorial note.** The source file ends here, in section 6.1 (item 2 of the bank builder list). Section 6.2 onward and the parts referenced above (section 6.5, section 7, Appendix A) were not in the file used for this reorganization. Restore them from the original ([open-issues.md](open-issues.md), C1).