# 2D / Pseudo-3D Graphics Engine Library Architecture: Z80 + Software GPU (Revision 7)

> More info about memory layout is explained in [GPU Memory](../../gpu/docs/04_memory.md)
> More info about memory layout is explained in [MMU API](../../main/docs/08-mmu-api.md)
> More info about memory layout is explained in [BIOS Specification](../../main/docs/15-bios-spec.md)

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
GpuArgs (call block, 16 B, fixed address)
 |-- table ----> Directory entry (TableDesc)
 |-- viewport -> Viewport (clipping + camera)

BankHeader (16 B) -> Directory: TableDesc[] (16 B each)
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

![Video Table Buffer](gen/p3d_buffers.svg)

Guidelines:

- Put the pixel data banks away from the framebuffer banks (different SDRAM banks), so reads and writes proceed in parallel.
- The table bank is read-mostly for the GPU and write-mostly for the Z80 only in its control page.

### 3.2. Table Bank layout

```text
+0x0000  BankHeader                16 B
+0x0010  GpuArgs                   16 B   (fixed address)
+0x0020  Directory: TableDesc[]    16 B each
  ...    Control page (0x0000-0x3FFF = exactly one 16 KB Z80 page):
         Viewports, Layers, Sprite tables, Text buffers, Shift tables
+0x4000  Static area (three Z80 pages):
         Frame tables, tile maps, fonts, LUTs, shader packs, pixel data
```

The builder places every table the Z80 modifies at runtime inside the control page and verifies that it fits. Typical control page use: header and directory under 1 KB, 4 viewports (64 B), 8 layers (256 B), 200 sprites (1.6 KB), a 40x30 text buffer (2.4 KB), a few 240-entry shift tables (480 B each). This leaves most of the 16 KB free.

### 3.3. BankHeader (16 bytes)

```c
struct BankHeader {        // 16 bytes, offset 0x0000
    u16 signature;         // format signature
    u8  version;
    u8  bank_id;           // physical bank this image was built for (consistency check)
    u8  dir_count;         // number of TableDesc entries
    u8  flags;             // b0: contains a shader pack
    u16 dir_offset;        // directory offset (default 0x0020)
    u8  remap_tbl;         // directory index of the active REMAP table (0xFF = none)
    u8  blend_tbl;         // directory index of the active BLEND table (0xFF = none)
    u8  shaders_tbl;       // directory index of the default SHADERS table (0xFF = none)
    u8  _r[5];
};
```

### 3.4. TableDesc: one directory entry (16 bytes)

TableDesc (16 bytes) is a self-describing descriptor ("passport") for a single table inside the Table Bank directory. Because table locations and counts are not hardcoded, the GPU uses a 1-byte directory index from GpuArgs to look up the corresponding TableDesc and read its type (kind), memory location (bank, offset), element count (count), separate pixel data bank (data_bank), companion table link (aux, e.g., font for a text buffer), and format parameters (w, h, p). This allows the Z80 to reference resources using compact 1-byte indexes instead of 24-bit addresses.

```c
struct TableDesc {         // 16 bytes
    u8  kind;              // TableKind
    u8  flags;             // kind-specific (see below)
    u16 count;             // number of elements
    u16 offset;            // start of the table inside bank `bank`
    u8  bank;              // bank holding the table array itself
    u8  data_bank;         // bank holding the element data (pixels, glyphs, ...)
    u8  aux;               // directory index of a companion table (0xFF = none)
    u8  k0;                // kind-specific byte
    u16 w, h;              // kind-specific dimensions
    u16 p;                 // kind-specific parameter
};
```

Bank numbers are absolute (the memory map is static and built by the tool, so no relocation is needed). Normally `bank` equals the table bank itself. Large arrays (a big level map) may live in another bank.

| Kind | ID | Element | `bank` / `offset` point at | `data_bank` | `aux` | Other fields |
| :-- | :-: | :-- | :-- | :-- | :-- | :-- |
| VIEWPORTS | 1 | `Viewport` (16 B) | Viewport array | not used | not used |  |
| LAYERS | 2 | `Layer` (32 B) | Layer array | not used | not used |  |
| SPRITES | 3 | `Sprite` (8 B) | Sprite array | **pixel bank of all its sprites** | FRAMES table |  |
| FRAMES | 4 | `FrameDesc` (8 B) | frame array | not used | not used | offsets are relative to the data bank of the SPRITES table using it |
| TILEMAP | 5 | tile word `u16` | map array (row-major) | **pixel bank of its tiles** | not used | `w`,`h` = map size in tiles; `k0` = log2 tile width (low nibble), log2 tile height (high nibble); `p` = **tile mask** (section 4); flags: b0 = 4 bpp, b1 = `HAS_PRIO` (set by builder if any tile has `PRIO=1`) |
| BITMAP | 6 | pixel `u8` | pixel array | not used | not used | `w`,`h` = size (powers of two for wrapping) |
| SHIFTS | 7 | `i16` | shift array | not used | not used | `count` = lines; flag b0 = axis (0 rows, 1 columns) |
| TEXT | 8 | `Character` (2 B) | cell array | not used | **FONT table** | `w`,`h` = columns, rows; `p` = palette base; flag b0 = transparent background |
| FONT | 9 | 1 bpp glyph bitmap | glyph array | not used | not used | `count` = glyphs, `w`,`h` = glyph size, `p` = first character code |
| REMAP | 10 | 256 B LUT | LUT array | not used | not used |  |
| BLEND | 11 | 2D LUT (one whole bank) | LUT bank | not used | not used | 256x256 bytes = exactly 64 KB |
| PALETTE | 12 | RGB triplet | palette preset | not used | not used | for `fade` and palette cycling |
| SHADERS | 13 | shader pack | pack image | not used | not used | see section 7 |
| PARTICLES | 14 | Particle (4 B) | particle array | not used | not used | lightweight coordinate pairs (`i16 x`, `i16 y`); optional extension |
| user | 128+ |  |  |  |  | free for applications |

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

  pixel offset in data bank = word & mask        (mask = 0xFFFF << k, stored in TableDesc.p)
  flags                     = word & ~mask
```

Bits 0-3 are the same for every tile size:

| Bit | Name | Meaning |
| :-: | :-- | :-- |
| 0 | `FLIP_X` | mirror horizontally (channel increment) |
| 1 | `FLIP_Y` | mirror vertically (channel increment) |
| 2 | `PRIO` | drawn in the `PRIO = 1` pass |
| 3 | `OPAQUE` | tile has no transparent pixels: copy as a block (data property, set by the tool) |
| 4 .. k-1 | extension | available when `k > 4`; reserved (per-tile palette is not used) |

| Tile | Bytes | `k` | Mask | Tiles per bank | Extension bits |
| :-- | :-: | :-: | :-: | :-: | :-: |
| 4x4, 8 bpp | 16 | 4 | `0xFFF0` | 4096 | 0 |
| 8x8, 4 bpp | 32 | 5 | `0xFFE0` | 2048 | 1 |
| 8x8, 8 bpp | 64 | 6 | `0xFFC0` | 1024 | 2 |
| 16x16, 4 bpp | 128 | 7 | `0xFF80` | 512 | 3 |
| 16x16, 8 bpp | 256 | 8 | `0xFF00` | 256 | 4 |
| 32x32, 8 bpp | 1024 | 10 | `0xFC00` | 64 | 6 |

### 4.3. Algorithm

```text
; once per layer call (context setup)
mask    = TILEMAP.p
rd_page = TILEMAP.data_bank        ; the channel's read page = the tile pixel bank

; per map cell (hot loop)
w   = map[i]                       ; one 16-bit read
off = w & mask                     ; tile pixel address inside rd_page
if off == 0:           skip        ; empty tile, pixels are not read
if (w & PRIO) != pass: skip        ; priority pass filter
fl  = w & 0x000F                   ; FLIP_X, FLIP_Y, PRIO, OPAQUE
src = rd_page : off                ; no shift, no multiply, no table
```

Consequences:

- **The slot at offset 0 of every tile data bank is a reserved empty tile.** The tool guarantees it. Tile word `0` and any word with only flags set draw nothing.
- The map is generated with absolute offsets, so the tileset can sit anywhere inside its bank and several tilesets can share one bank.
- A bank holds `2^(16-k)` tiles. Larger tilesets use several TILEMAP tables (one per bank).
- A flag is cheaper than a shader variant. `OPAQUE` is a per-tile data property, so a mixed layer takes the block-copy path for solid tiles without a separate shader.
- **Priority pass skipping (`HAS_PRIO`):** If neither `Layer.flags` (HAS_PRIO) nor `TILEMAP.flags` indicates priority tiles in the map, the second pass (`param = 1`) is skipped completely without scanning the map.
- **Tile animation is data-driven:** No animation counters are stored in the tile word. For localized animations with independent speeds or phases, the Z80 updates the 2-byte tile word(s) directly in the TILEMAP. For global animations affecting all identical tiles simultaneously (e.g., water), the Z80 copies the next frame's pixel block into the target tileset slot using `COPY`.

---

## 5. Scene Data Structures

All structures are little-endian, packed and 16-bit aligned. Structure sizes follow the powers of two (8, 16, 32 bytes), so element addresses are computed with shifts: `base + (i << 3)`, `<< 4`, `<< 5`.

### 5.1. GpuArgs & Packet Header (ROM Window `0x0FE0`)

The GPU bootloader uses a **3-word packet header**:

```c
struct GpuPacketHeader {
    u16 load_words;        // number of 16-bit words to copy into ROM (0 = jump only)
    u16 load_addr;         // target 32-bit word address in ROM
    u16 entry_addr;        // execution start address after loading (0xFFFF = load only & HALT)
};
```

For shader invocations, `GpuArgs` (16 bytes = 8 words) is loaded atomically into the reserved ROM window at **`0x0FE0`** (`load_words = 8`, `load_addr = 0x0FE0`, `entry_addr = 0x0020 + shader_id`) and read directly by `prologue_args` from internal ROM without external SDRAM latency:

```c
struct GpuArgs {           // 16 bytes (loaded at ROM 0x0FE0)
    u8  table;             // directory index of the table to process
    u8  viewport;          // index inside the VIEWPORTS table
    u16 first;             // first element
    u16 count;             // number of elements (0 = all remaining)
    u16 param;             // shader parameter (e.g. [Y:8 | X:8] for TEXT, pass for TILEMAP)
    u8  flags;             // b0: clear_before, b1: wait
    u8  fb_page;           // active back-buffer 64 KB page (e.g. 0xC5)
    u16 table_page;        // active Table Bank 64 KB page (e.g. 0xC6)
    u16 _r[2];
};
```


### 5.2. Viewport (16 bytes)

Clipping and camera of a rendering context. The GPU sets the context once per call and then renders a batch of content into it, without re-reading the camera for every primitive.

```c
struct Viewport {          // 16 bytes
    i16 min_x, max_x;      // clipping bounds
    i16 min_y, max_y;
    i16 cam_x, cam_y;      // camera, integer pixels (world -> viewport)
    u8  cam_fx, cam_fy;    // fraction, reserved for GPU-side parallax extensions
    u8  flags;             // b0: Active, b1: ClearBG
    u8  bg_color;
};
```

- Each viewport has its own camera. Several viewports give split-screen, portals or a HUD (zero camera). A text window is also a viewport.
- The Z80 keeps the sub-pixel camera (16.16) in private RAM and publishes the integer part. The GPU never uses the fraction, so published tables carry integer positions.
- Clipping is enforced at the hardware channel level by boundary comparators (`min_x`, `max_x`, `min_y`, `max_y`), preventing out-of-bounds pixels from touching adjacent memory.

### 5.3. Layer (32 bytes)

A background, tile map, bitmap or floor layer.

```c
struct Layer {             // 32 bytes
    u8  flags;             // b0 Active, b1 Opaque (no transparent pixels: lower objects may be skipped),
                           // b2 WrapX, b3 WrapY, b4 Blend, b5 Droppable, b6 HalfRes, b7 HAS_PRIO
    u8  shader;            // shader ID (0 = inactive)
    u8  vp;                // Viewport index
    u8  map;               // directory index of the TILEMAP / BITMAP table
    u8  shift_tbl;         // directory index of a SHIFTS table (0xFF = none)
    u8  remap;             // remap LUT index in the active REMAP table (0 = identity)
    u8  blend;             // blend LUT selector (0 = none)
    u8  pal_base;          // palette base for 4 bpp tiles (unused in 8 bpp)
    u16 par_x, par_y;      // parallax multiplier 8.8 (used by Z80 library / extensions)
    i16 scroll_x, scroll_y;// precomputed scroll, integer pixels (written by the Z80)
    u8  kparam[16];        // shader parameters (e.g. FLOOR: horizon, scale, angle, position)
};
```

The tile data bank, tile size and mask are not in the layer: they belong to the TILEMAP table, so a layer cannot disagree with its map.

### 5.4. Sprite (8 bytes)

```c
struct Sprite {            // 8 bytes
    i16 x, y;              // anchor/pivot position in Viewport space
    u16 frame;             // index into the FRAMES table of the sprite table
    u8  shader;            // b0-5: shader ID (0 = inactive), b6: FLIP_X, b7: FLIP_Y
    u8  arg;               // shader argument: remap / blend LUT index
};
```

- `SHADER_ID = 0` replaces the old Active flag.
- `x`, `y` represent the logical anchor point (e.g., feet of a character), not the top-left corner of the trimmed bounding box.
- `FLIP_X` and `FLIP_Y` are decoded **once per sprite in the common prologue** before the jump to the shader; they mirror the anchor offset (`w - 1 - ax` / `h - 1 - ay`) and set the channel increments.
- Size, stride, anchor (`ax`, `ay`) and pixel offset come from the `FrameDesc` (up to 256x256). A large sprite is one sprite.
- Scaling is a separate shader with its parameter in `arg`.
- Metasprites and animation are handled by the Z80 library (section 6.5).

### 5.5. FrameDesc (8 bytes, in a FRAMES table)

```c
struct FrameDesc {         // 8 bytes
    u16 offset;            // first pixel, byte offset inside the data bank of the sprite table
    u16 stride;            // bytes per source row (atlas width)
    u8  w;                 // trimmed width, 0 = 256
    u8  h;                 // trimmed height, 0 = 256
    u8  ax;                // anchor X offset inside the trimmed frame
    u8  ay;                // anchor Y offset inside the trimmed frame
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
3. aligns every tile to its size, reserves the empty tile at offset 0 of tile data banks, and sets `HAS_PRIO` on TILEMAP / Layer if any tile has `PRIO=1`;
4. places everything the Z80 writes at runtime inside the control page and checks that it fits;
5. assigns bank numbers and fills the directory, `FrameDesc` tables and tile maps (with absolute offsets);
6. verifies ranges (a frame must not leave its bank, a map must not reference a missing tile);
7. generates a header for Z80 code with the directory indexes and frame indexes (naming is deferred).

### 6.2. Pixel format

- 8 bits per pixel (4 bpp optional, two pixels per byte), index `0` is transparent;
- rows are contiguous, **no headers and no compression inside pixel data** (no RLE: memory is cheap, GPU and CPU time are not);
- the choice between colorkey and block copy is made by the shader (and by the `OPAQUE` tile bit), not by testing every pixel in every case.

### 6.3. Data layouts

| Asset | Where it lives | Layout |
| :-- | :-- | :-- |
| Sprite sheet | data bank of a SPRITES table | flat atlas; trimmed frames are described by `FrameDesc` (`offset`, `stride`, `w`, `h`, `ax`, `ay`); frames of one character are consecutive |
| Tileset | data bank of a TILEMAP table | tiles are contiguous, each tile is `2^k` bytes and aligned to its size; slot 0 is empty |
| Tile map | table of a TILEMAP kind | row-major `u16` words (offset + flags, section 4) |
| Bitmap / texture | BITMAP table | `width * height`, sizes are powers of two so wrapping is a mask |
| Font | FONT table | 1 bpp glyph bitmaps, one byte per glyph row |
| Remap LUT | REMAP table | 256 bytes per LUT |
| 2D blend LUT | one whole bank | `[fg][bg]`, 256 x 256 = 64 KB |
| Shader pack | SHADERS table | section 7 |

### 6.4. Loading

Loading a bank is a block copy. The Z80 `LDIR` costs 21 cycles per byte: 64 KB is about 1.4 million cycles, roughly 86 ms at 16 MHz (five frames). The `COPY` shader moves the same amount at GPU speed. Banks are therefore loaded with `COPY` at level start, and the Z80 spends its time in the window preparing the next bank in a staging area.

### 6.5. Z80 private data (FrameInfo)

The GPU never reads these. They are generated by the bank builder and kept in Z80 private RAM or ROM:

- **ANIM**: `{base_index, count, speed}`; frames of an animation have consecutive indexes, so `current = base_index + step`; the Z80 writes `Sprite.frame` during `publish`;
- **META**: a list of parts `{dx, dy, frame, flip}`; the Z80 library expands it into ordinary sprite slots (each part costs a slot and pixels);
- the logical collision map.

(Note: frame trim/pivot offsets `ax`, `ay` live in `FrameDesc` on the GPU side, so the Z80 does not need to store or subtract them.)

---

## 7. Shaders and Dispatching

### 7.1. Shader packs

Shader programs are stored in the table bank (SHADERS table) and loaded into the 4 KB GPU program memory. A bank may contain several packs (for example one for platformer levels and one for a racing level); only the pack in use is loaded.

```c
struct ShaderPack {        // image inside a SHADERS table
    u16 signature;
    u8  count;             // number of entries
    u8  flags;
    u16 code_size;         // bytes of code, must fit the GPU program memory
    u16 _r;
    // ShaderEntry entry[count]; code follows
};

struct ShaderEntry {       // 4 bytes
    u8  id;                // shader ID
    u8  flags;
    u16 code_offset;       // entry point inside the code
};
```

Loading (`p3d_load_shaders`) requires `BUSY=0`. The loader copies the code and builds the jump table that maps an ID to an entry point. Calling an ID that is not loaded sets `GPU_ST_ERROR` with the code `BAD_SHADER` and the object is skipped.

### 7.2. ID and jump table

A shader is addressed by a **1-byte ID through a jump table**. The table costs a part of the program memory, but it keeps `Sprite` at 8 bytes and the Z80 independent of code addresses, which change with every rebuild of the pack. Direct addresses were rejected: they need 12 bits per object and bloat `Sprite` and `Layer`.

### 7.3. ID registry (draft, to be fixed with the GPU ISA)

| IDs | Class | Shaders |
| :-: | :-- | :-- |
| 0 | none | inactive object / skip |
| 1-15 | **calls** (invoked by the Z80) | `CLEAR`, `COPY`, `BUILD_BLEND_LUT`, `LAYERS` (walker over the Layer table), `SPRITES` (walker over a Sprite table), `TEXT`; extensions: `PARTICLES`, `CALC_PARALLAX`, `CALC_SHIFT_TABLE`, `CALC_CAMERA`, `BUILD_DRAW_LIST` |
| 16-31 | **layer shaders** (`Layer.shader`) | `TILEMAP`, `BITMAP`, `FLOOR` (Mode 7), user shaders |
| 32-63 | **sprite shaders** (`Sprite.shader` b0-5) | colorkey, opaque, remap, blend 50%, additive, scale, user shaders |

A call such as `SPRITES` walks the requested slice of a table, and for each element jumps to the shader named in the element. The walker is the same code for every game; the games differ in the set of object shaders they load.

### 7.4. Common kernel prologue

Before jumping to an object shader, the prologue runs once per object:

1. computes the screen bounding box using `x - ax` (or `x - (w - 1 - ax)` when `FLIP_X` is set) and `y - ay` (or `y - (h - 1 - ay)` when `FLIP_Y` is set), and culls the object if it lies completely outside the Viewport (per-pixel clipping is handled automatically by hardware channel comparators, so separate clipped/unclipped inner loops are not needed);
2. sets the channel increments for `FLIP_X` / `FLIP_Y`;
3. loads `arg` (remap / blend LUT);
4. points the channel read page to the data bank and the write page to the back buffer.

### 7.5. Draw order

**Draw order equals call order.** The GPU does not sort. Example frame:

```c
void frame(void)
{
    publish();
    gpu_call(SH_CLEAR,   &a_clear);     // only if no opaque layer covers the viewport
    gpu_call(SH_LAYERS,  &a_bg);        // layers[0..1)   background (opaque)
    gpu_call(SH_SPRITES, &a_spr_low);   // sprites[0..k)
    if (layer_bg.flags & HAS_PRIO) {
        gpu_call(SH_LAYERS, &a_front);  // foreground tiles: param = PRIO pass 1
    }
    gpu_call(SH_TEXT,    &a_hud);       // text window in its own Viewport
    p3d_present();                      // swap request after DONE
}
```

Tiles drawn in front of sprites use a second call over the same layer with `param = 1` (priority pass), executed only when `HAS_PRIO` is set. If an opaque layer covers the whole viewport, the lower layers and `CLEAR` are simply not called.

### 7.6. Core and extension sets

| Set | Shaders |
| :-- | :-- |
| Core | `CLEAR`, `COPY`, `BUILD_BLEND_LUT`, `LAYERS`, `SPRITES`, `TEXT`, `TILEMAP`, `BITMAP`, `FLOOR` |
| Extensions | `PARTICLES` (4 B per particle), `CALC_PARALLAX`, `CALC_SHIFT_TABLE`, `CALC_CAMERA`, `BUILD_DRAW_LIST` (compute shaders writing to RAM) |

The core set covers what almost every game needs. For three parallax layers the Z80 computes the scroll cheaply, so the compute shaders are optional and cost program memory.

---

## 8. Text Mode

The text mode follows the V9938 model: a **pattern table** (font) and a **name table** (text buffer). Text is drawn by the `TEXT` call into a Viewport, so a text window is a viewport with its own clipping.

### 8.1. Character cell

A cell is a 16-bit word that packs the character code with the foreground and background colors:

```c
typedef union {
    uint16_t raw;               // full 16-bit word (fast copy and clear)

    struct {
        uint8_t ch;             // low byte (bits 7..0): character code
        uint8_t attr;           // high byte (bits 15..8): ready attribute byte (fg << 4 | bg)
    };

    struct {
        uint8_t code;           // bits 7..0: character code
        uint8_t bg : 4;         // bits 11..8: background color (low nibble of the high byte)
        uint8_t fg : 4;         // bits 15..12: text color (high nibble of the high byte)
    };
} Character;
```

![Character Encoding (u16)](gen/p3d_character.svg)

Colors are 4-bit indexes added to the palette base of the TEXT table (`p`), so a text window can use any 16-color group of the 256-color palette.

### 8.2. Where the font pointer lives

The **font pointer is in the descriptor of the text buffer** (`TableDesc.aux` of the TEXT table points to a FONT table). The buffer itself contains only cells. Several buffers can share one font, and a font can be replaced without touching the text.

```text
TEXT table (TableDesc)
  offset/bank -> Character[cols * rows]   (control page, written by the Z80)
  w, h        -> columns, rows
  p           -> palette base
  aux         -> FONT table (TableDesc)
                   offset/bank -> glyph bitmaps, 1 bpp, h bytes per glyph
                   w, h        -> glyph size, count -> number of glyphs, p -> first character code
```

### 8.3. Drawing rules

- A cell is drawn at `viewport.min + (col * glyph_w, row * glyph_h)`; the text window is positioned by its Viewport.
- If the table flag *transparent background* is set, `bg = 0` is not drawn.
- The text layer has no hardware auto-scroll; the Z80 scrolls the buffer (copy of a few rows) or the layer is redrawn.
- **Cost:** a 40x30 buffer with 8x8 glyphs covers the entire 320x240 screen, which is a full pass. Use `first` and `count` of `GpuArgs` to draw only the rows that have text, and skip cells that are a space with a transparent background.

---

## 9. API

### 9.1. Layers of the API

| Layer | Purpose | Examples |
| :-- | :-- | :-- |
| **HAL** | thin access to GPU ports and registers; the only code that touches ports | `hal_gpu_status()`, `hal_gpu_error()`, `hal_gpu_start(id)`, `hal_gpu_swap()` |
| **Library** | scene, calls, banks, state | `p3d_init()`, `p3d_bank_select()`, `p3d_load_shaders()`, `gpu_call()`, `p3d_present()`, `publish()` |
| **Diagnostics** | state and performance counters | `p3d_get_status()`, `p3d_get_performance()` |

Hardware information (port addresses, bit positions) belongs to the HAL. The library above it uses only HAL functions.

### 9.2. Calling a shader

```c
// Conductor model: fill the argument block, then invoke by ID.
void gpu_call(u8 shader_id, const GpuArgs *args);
```

- `args` is copied into the `GpuArgs` block at the fixed address (16 bytes). Hot paths may write the fields directly into the block and call `gpu_call_fast(shader_id)`.
- If the GPU is busy, `gpu_call` does **not spin idly**: it runs the background scheduler (audio, background jobs) until `BUSY=0`, and only then writes the block and starts the shader.
- Shaders find tables through the active table bank (`p3d_bank_select`, SBANK 1 by default).

### 9.3. Status

The status is a **set of flags**, not a single enumerated state: `BUSY` and `OVERRUN` can be set at the same time, and `FREE` is just `!BUSY`. The earlier enumeration (FREE, BUSY, OVERRUN, ERROR) could not express that.

```c
// GPU hardware status (HAL).
#define GPU_ST_BUSY     0x01   // a shader is running
#define GPU_ST_DONE     0x02   // the last call has completed (cleared by the next call)
#define GPU_ST_OVERRUN  0x04   // sticky: frame budget exceeded; cleared by hal_gpu_clear()
#define GPU_ST_ERROR    0x08   // sticky: see the error code register

u8 hal_gpu_status(void);
u8 hal_gpu_error(void);       // GPU_ERR_NONE, BAD_SHADER, BAD_BANK, BAD_TABLE, BAD_RANGE
void hal_gpu_clear(void);
```

Library state lives in Z80 private RAM:

```c
#define P3D_SWAP_PENDING  0x01   // buffer swap requested, waiting for V-Blank
#define P3D_FRAME_HELD    0x02   // the previous frame was held on the last V-Blank
#define P3D_DEGRADED      0x04   // droppable objects were skipped in the last frame

struct P3DState {
    u8  flags;
    u8  table_bank;        // active table bank
    u16 frame;             // frame counter (published as game tick)
};

struct P3DPerf {           // filled by the library
    u32 gpu_cycles;        // last frame
    u32 gpu_pixels;
    u16 calls;             // calls in the last frame
    u16 publish_cycles;    // measured on the Z80
    u16 slack;             // free iterations of the window loop (profiler)
    u8  held_frames;       // number of held frames since start
};

const struct P3DState *p3d_get_status(void);
const struct P3DPerf  *p3d_get_performance(void);
```

`slack` close to zero means the Z80, not the GPU, is the bottleneck. A debug build prints these counters through a TEXT window from the first day.

### 9.4. State publication

```c
void publish(void);   // game state (SoA) -> control page tables
```

A short pure-copy routine. Animation updates, camera math, culling and slot allocation happen earlier, in the window phase. The Z80 keeps the sub-pixel camera in private RAM and writes integer positions into `Viewport` and `Layer.scroll`.

---

## 10. Degradation Policy

1. **Frame hold:** if rendering misses V-Blank, the previous frame stays on screen; the frame period is a whole number of V-Blanks.
2. **Droppable:** under overload, objects with the `DROPPABLE` flag are skipped first. The walker checks the cycle counter between objects.
3. **HalfRes:** `FLOOR` and other transforming shaders evaluate every second pixel.
4. Game logic uses the V-Blank counter (fixed time step); when frames are dropped the logic runs two steps per rendered frame.

---

## 11. Palette and Blending

- Index `0` is transparent; palettes are organized as ramps of 16 or 32 colors (dark to light inside a hue).
- `remap`: a 256-byte LUT (`out = lut[pixel]`) in the REMAP table: damage flash, team colors, tint, freeze, without overflow or conflict with transparency.
- Blending: a 1D LUT for darkening and a 2D LUT `[fg][bg]` for 50% and additive blending. The 2D LUT occupies **exactly one bank**. It is built by the tool or by `BUILD_BLEND_LUT`; with ramps it stays valid after a palette change.
- There is no per-scanline palette. The Z80 updates the global palette between frames (PALETTE presets for fades and cycling).

---

## 12. Techniques

| Technique | How it is built | What the Z80 does |
| :-- | :-- | :-- |
| Multi-layer parallax | `Layer.scroll` per layer, one camera | computes scroll from one camera and `par` |
| Row / column scroll | SHIFTS table referenced by `Layer.shift_tbl` | writes the shift values in the window |
| Waves, heat, teleport | SHIFTS table filled from a sine table | changes phase and amplitude |
| Mode 7 | `FLOOR` layer shader, parameters in `kparam` | changes angle and position |
| Split-screen, portals | several Viewports, one call group each | writes the cameras |
| Foreground over sprites | `PRIO` tile bit + `HAS_PRIO` check and second `LAYERS` call | nothing |
| Large sprite (boss) | one sprite of up to 256x256 from a frame | moves one sprite |
| Sprite animation | consecutive frame indexes | writes `Sprite.frame` |
| Tile animation (local) | distinct tile words per animated cell | overwrites 2-byte tile word(s) in TILEMAP |
| Tile animation (global) | shared tileset slot | copies next frame pixels into tileset slot via `COPY` |
| Metasprites | expanded by the Z80 library | places the parts in slots |
| Flash, team color | remap LUT (`Sprite.arg`) | changes the index |
| Shadow, smoke, additive | blend shaders | changes the shader ID |
| Particles (rain, sparks) | `PARTICLES` extension (4 B per particle) | updates `x`, `y` pairs |
| Text and HUD | TEXT table in its own Viewport | writes cells |
| Level change | another table bank | selects the bank |
| Fade | PALETTE presets or remap | sets parameters |

---

## 13. Horizon: Directions Opened by the Table Bank

These are not part of the base library. They show where the architecture can grow without changing the formats.

1. **Scene ping-pong.** With two table banks the Z80 writes the control page of the idle bank while the GPU renders from the other, and a call switches the active bank. This removes the ownership restriction without copying tables (the old DMA mode B returns for free). Worth using only when `publish` becomes measurable.
2. **Overlay banks.** A level bank, a HUD bank and a dialog bank are independent: a `bank` override in `GpuArgs` (reserved bytes are available) lets one frame draw from several banks.
3. **Tile extension bits as bank delta.** For tile sizes of 256 bytes and more, the extension bits can select one of up to 16 consecutive tile banks, which allows tile sets of a megabyte for a single map.
4. **Big maps.** A TILEMAP table may live in its own bank; the Z80 streams new columns and rows into it while the layer wraps.
5. **GPU-side extensions.** `CALC_PARALLAX`, `CALC_CAMERA`, `BUILD_DRAW_LIST`, GPU-integrated particle velocity (`vx`, `vy`), and a unified `FRAME` entry that walks the scene on the GPU (one call per frame instead of five to ten).
6. **Bank builder as a validator.** Because every reference is an index into a directory, the builder can prove that a bank is consistent before it is loaded.

---

## 14. Program Memory Layout (4 KB Internal ROM)

```text
GPU Program Memory (4096 × 32-bit words)

0x0000–0x001F   Bootloader (32 words)
                Hardware reset / CMD_START entry point. Reads 3-word header
                {load_words, load_addr, entry_addr}, copies payload to ROM,
                and jumps to entry_addr (or HALTs if entry_addr == 0xFFFF).

0x0020–0x003F   Shader Vector Table (32 entries × 1 word)
                Entry 0 (0x0020): epilogue_done (safe no-op / firmware load landing)
                Entries 1–31 (0x0021–0x003F): JMP targets for Core & User Shaders.

0x0040–0x0FDF   Core Library & User Shaders (~4000 instructions)
                Common prologue/epilogue, CLEAR, COPY, SPRITES, TEXT, TILEMAP, etc.

0x0FE0–0x0FFF   Argument Window (32 words)
                Volatile parameter block (GpuArgs) populated per call by the bootloader.
```
  
---

## 15. Open Issues

1. **Framebuffer versus bank size.** A bank is 64 KB (65,536 bytes) and SBANK 2 / SBANK 3 hold one framebuffer each. 320x240 at 8 bpp is 76,800 bytes and does not fit; 320x200 at 8 bpp (64,000), 320x240 at 4 bpp (38,400) and 256x256 at 8 bpp (65,536) do. Which resolution is the target, or does a framebuffer span two banks?
2. **4 bpp.** Does the 10 Mpix/s limit count pixels or bytes? Nibble access in shaders and its effect on `OVERRUN`.
3. **Status registers.** Exact bit positions and the error code values.
4. **GPU ISA and the 4 KB limit.** Size of the walkers and shaders, size of the jump table, which shaders fit together.
5. **SBANK semantics.** Are SBANK 1-3 fixed bank numbers or bank registers? How is the active table bank selected and switched?
6. **Font format.** 1 bpp glyph bitmaps assumed (the shader expands them with fg/bg). Wider glyphs (more than 8 pixels) need two bytes per row.
7. **MMU.** Mapping of the control page into a Z80 window and the cost of changing the mapping.
8. **ID naming in Z80 code** (generated header).
9. **Bus contention** is not modeled (wait states ignored, see Appendix A).

---

## 16. Changes Relative to Revision 6

- **Priority pass optimization (`HAS_PRIO`):** Kept the `PRIO` bit in the tile word and the two-pass workflow, adding `HAS_PRIO` to `Layer.flags` and TILEMAP `TableDesc.flags` (set by the builder) so the second pass is skipped when unused.
- **Anchor / pivot points (`ax`, `ay`) moved to `FrameDesc`:** Used the two spare bytes of `FrameDesc` for `ax`, `ay`, removing `ox`, `oy` from Z80 `FrameInfo`. The common prologue mirrors `ax`, `ay` automatically on `FLIP_X` / `FLIP_Y`.
- **Simplified kernel prologue:** Removed the clipped vs. unclipped inner-loop selection because hardware channel comparators clip out-of-bounds pixels automatically; the prologue now performs only coarse viewport culling.
- **Data-driven tile animation:** Rejected hardware animation fields in the tile word; tiles animate either by Z80 updating the 2-byte tile word in TILEMAP (per-tile speed/phase) or via `COPY` into a tileset slot (global animation).
- **Per-tile palette rejected:** Confirmed 16-bit tile words without per-tile palette fields (8 bpp needs none; 4 bpp uses layer-level `pal_base` / `remap`).
- **Sprite enhancements finalized:** Rejected `RELATIVE` sprite chaining (breaks `first`/`count` slicing and flip math); promoted lightweight `PARTICLES` (4 B per particle) to optional extensions.
- Added **Appendix B** summarizing the architectural trade-offs and design decisions.

---

## Appendix A. Hardware Assumptions (Reference Only)

- Z80 up to 16 MHz; 16 MB RAM mapped in 16 KB pages; the control page is one Z80 page.
- GPU: 24-bit addressing (bank number plus 16-bit offset), 4 channels with 64 KB pages, 4 KB program memory, adjacent banks in separate SDRAM banks.
- Display: 320x240 at 8 bpp or 320x200 at 4 bpp (see open issue 1).
- 10 Mpix/s peak write rate; complex effects with sampling and transparency are slower.
- Bus contention is not modeled (assumed faster than the devices); wait states are ignored.
- Typical workload: about 3 parallax layers, 20-200 sprites, one text window.

---

## Appendix B. Architectural Design Notes (Discussion Summary)

### B.1. PRIO Bit vs. Two Separate Layers (BG + FG)

- **Traversal cost is identical:** Two layers scan two maps once each; a single layer with `PRIO` scans one map twice (visiting the same total number of cells, ~0.4–1.5% of frame budget).
- **When to use `PRIO`:** Keeps a single source of truth (one map, half the memory, half the Z80 scroll writes) and guarantees zero overdraw (every pixel from that map is drawn strictly once). Adding `HAS_PRIO` avoids the second pass completely when no foreground tiles exist on the layer.
- **When to use separate layers (BG + FG):** Needed when foreground elements have a different scroll speed (parallax), use a different tileset, require 3+ depth planes, or must overlap opaque background tiles transparently within the same cell.

### B.2. Classic TILEMAP vs. Neo Geo Vertical Strips

- Neo Geo used vertical sprite strips because it lacked a framebuffer and rendered on the fly during beam scan.
- In Aleste LX (software GPU + framebuffer), classic `TILEMAP` is superior for backgrounds: empty tiles (`offset == 0`) skip an entire 8x8 or 16x16 block in one check without reading transparent pixels, and scrolling requires updating a single `Layer.scroll` rather than per-column coordinates. Large foreground objects are already covered by arbitrary sprites up to 256x256.

### B.3. 16-Bit Tile Word & Data-Driven Tile Animation

- **16-bit tile word retained:** Address calculation is a single `word & mask` instruction, leaving 4–8 flag bits while keeping maps compact and fast for Z80 updates. A 32-bit tile word doubles map size and Z80 write bandwidth unnecessarily.
- **Data-driven animation:** Instead of hardware frame-counter shifts in the tile word, the Z80 animates localized tiles by overwriting their 2-byte words in TILEMAP (supporting arbitrary per-tile speeds and phases) or animates shared tiles globally by `COPY`ing pixel data into the tileset slot.

### B.4. Tile Palette Bits (4 bpp vs. 8 bpp)

- **8 bpp mode:** Each pixel already holds a full 0..255 palette index; per-tile palette bits are unused (layer-wide recoloring is handled via `REMAP` LUT).
- **4 bpp mode:** An 8x8 4 bpp tile (32 B) leaves only 1 extension bit, which is insufficient for a 4-bit sub-palette index. Palette selection is therefore handled at the layer level via `Layer.pal_base` and `Layer.remap`.

### B.5. Hardware Channel Clipping & Arbitrary Dimensions

- Power-of-two coordinate tricks break down on non-power-of-two screen resolutions (such as 320x240 or 320x200).
- Because GPU channels feature hardware boundary comparators (`min_x`, `max_x`, `min_y`, `max_y`), out-of-bounds pixels are clipped automatically at the hardware level. Neither screen resolutions nor sprite dimensions/strides need to be constrained to powers of two (powers of two are only required for BITMAP wrapping and FLOOR).

### B.6. Sprite Pipeline Decisions

- **Anchor offsets (`ax`, `ay`) in `FrameDesc`:** Placing `ax`, `ay` inside `FrameDesc` keeps `Sprite.x`, `y` equal to logical world/anchor coordinates (e.g., character feet) even as trimmed frame proportions change across animation frames. The common kernel prologue mirrors `ax` (`w - 1 - ax`) on `FLIP_X` once per sprite, avoiding per-sprite branching on the Z80.
- **`RELATIVE` sprite chaining rejected:** Chaining sprites by relative offsets breaks `first`/`count` slice calls, causes skipped sprites to corrupt downstream positions, and still requires Z80 recalculation when a parent sprite flips horizontally.
- **Lightweight `PARTICLES` extension:** Added as an optional 4-byte-per-particle (`i16 x`, `i16 y`) call for sparks, rain, snow, and debris, avoiding the 16-byte (`Sprite` + `FrameDesc`) overhead per particle.
