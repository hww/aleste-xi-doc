# LX Display and Input Architecture

| Version | Date | Changes |
| --- | --- | --- |
| 0.1 | 2026-12-17 | Draft: layers, modes, Surface, display, gfx2d, font, kbd, input |
| 0.2 | 2026-12-25 | Part of the documentation set. The display driver contract (section 5) and the Screen Manager changes (section 9) are now specified in the driver and Screen Manager documents; sections 5 and 9 keep the rules and point there |

> **Part of the LX display documentation set.** Map and reading order: [index.md](index.md). Open points and cross-document conflicts: [open-issues.md](open-issues.md).

> **Purpose.** This is the hand-off document for the implementation branches. It fixes the decisions, the layers, the ownership rules and the interfaces (at the level of names and contracts). Detailed specifications are written from it: [gpu-display-drivers.md](gpu-display-drivers.md), [screen-manager.md](screen-manager.md) and, to be written, `gfx2d`, the font service and `kbd`. Where a detailed specification disagrees with this document, this document fixes the decision and the specification follows it. Conventions follow the LX BIOS Driver Architecture Specification (`../bios/02-driver-architecture.md`): singleton and service drivers, CF/A errors, resident and overlay parts. Names of ports and registers are symbolic.

## 1. Decisions

| # | Decision | Specified in |
| --- | --- | --- |
| 1 | The driver `vbuf` is **renamed and reduced to a library `gfx2d`**. It is no longer a polymorphic driver. Its drawing functions stay; its double-buffering and mode functions move to `display`. | section 6 (here) |
| 2 | `display` is the **only owner** of the CRTC, video modes, display buffers, page flip, V-Blank and the hardware palette. Nobody else writes CRTC registers (`gfx8`, `vbuf`, `screen` stop doing it). | [gpu-display-drivers.md](gpu-display-drivers.md), section 5 |
| 3 | A **Surface** descriptor connects the layers: renderers draw into a Surface and know nothing about the CRTC. | section 3.1 (here) |
| 4 | Rendering has two paths: **`gfx2d`** (CPU and blitter, always available, small) and **GPU/P3D** (scenes, all modes). The GPU is the renderer for large buffers; `gfx2d` is the fallback and the console renderer. | sections 4 and 6 (here); [libp3d-architecture.md](libp3d-architecture.md) |
| 5 | A **font service** keeps fonts and answers where a glyph is and how big it is. | section 7 (here) |
| 6 | `kbd` keeps a **bit field of key states and a previous copy**. Events and ASCII are derived from it. Key codes follow USB HID. ASCII conversion is a pure function. | section 8 (here) |
| 7 | The **Screen Manager** owns the routing of input: stream and state access, hot keys, focus rules. | [screen-manager.md](screen-manager.md), sections 9.1 and 11.1 |
| 8 | `gfx8.c` and the `vbuf` drivers (`16k1b`, `64k8b`) are removed after migration. | section 11 (here) |

## 2. Layers and ownership

```text
applications: LX-DOS console, .COM programs, games
      |
Screen Manager   who is on screen: focus, palette, mode (as data), input routing, hot keys
      |
display          CRTC, modes, display buffers (Surface), flip, V-Blank, palette
      |
renderers over a Surface:   gfx2d (CPU + DMA)    |    P3D (GPU)
      |
services: font    drivers: kbd, dma, gpu, timer, int
```

Rules:

1. One resource has one owner: CRTC and palette (`display`), display buffers (`display`), GPU (`gpu` driver, used by the Screen Manager), key state (`kbd`).
2. Renderers receive a Surface. They never choose banks, pages or CRTC values.
3. The Screen Manager draws nothing and programs no hardware directly. It calls `display`, `gpu` and `kbd`.
4. Applications reach the display only through screens (and, for text programs, through the console).

## 3. Video modes

The system supports **three buffer classes (16, 32 and 64 KB)**, pixels of **1, 2, 4 and 8 bits**, and a horizontal resolution that halves from 640 down to the point where more than 8 bits per pixel would be needed. Height is 200. Bits per pixel follow from the buffer size: `bpp = buffer_bits / (width x 200)`.

| Mode | Buffer | Width x height | bpp | Bytes |
| --- | :-: | --- | :-: | --: |
| `M16_640` | 16 KB | 640 x 200 | 1 | 16,000 |
| `M16_320` | 16 KB | 320 x 200 | 2 | 16,000 |
| `M16_160` | 16 KB | 160 x 200 | 4 | 16,000 |
| `M16_80` | 16 KB | 80 x 200 | 8 | 16,000 |
| `M32_640` | 32 KB | 640 x 200 | 2 | 32,000 |
| `M32_320` | 32 KB | 320 x 200 | 4 | 32,000 |
| `M32_160` | 32 KB | 160 x 200 | 8 | 32,000 |
| `M64_640` | 64 KB | 640 x 200 | 4 | 64,000 |
| `M64_320` | 64 KB | 320 x 200 | 8 | 64,000 |

Other widths (for example 40 x 200 at 16 bpp) would need more than 8 bits per pixel and are not supported. The existing text mode is `M16_640` (CRTC mode 3) and the 256-color mode is `M64_320` (CRTC mode 10). The mode ids are an enum in `display.h` (`DISPLAY_MODE_*`). **No other module uses raw CRTC mode numbers.**

### 3.1. Surface

```c
typedef struct {
    uint32_t phys;       // physical address of pixel (0,0)
    uint16_t width;      // pixels
    uint16_t height;     // lines
    uint16_t pitch;      // bytes per line
    uint8_t  bpp;        // 1, 2, 4 or 8
    uint8_t  caps;       // SURF_CPU: fits a CPU window (16 KB class)
                         // SURF_DMA: can be a blitter target
                         // SURF_GPU: can be a GPU target
} surface_t;             // 10 bytes
```

`SURF_CPU` is set for the **16 KB class only**: such a buffer fits one CPU window, so a software renderer can address it directly. Larger buffers are reached by the blitter and by the GPU.

## 4. Capability levels and fallback

| Level | Contents | Available |
| :-: | --- | --- |
| **L0** | CRTC, a 16 KB mode (normally `M16_640` text), `gfx2d` CPU path, console | always |
| **L1** | any mode, `gfx2d` blitter subset | the mode is supported |
| **L2** | GPU with firmware, P3D | the GPU is found and the firmware loaded |

Boot goes bottom up. If a higher level fails, the lower one stays. A P3D screen opened without a GPU returns `ERR_NOT_SUPPORTED`, and the application decides what to do. **The console is always on L0.**

**Panic and early boot** use a separate minimal routine: draw a glyph into a 16 KB 1 bpp buffer with the CPU only (through a CPU window), resident in ROM. It uses no DMA, no interrupts and no scheduler, because they may be damaged at that moment.

## 5. `display` driver

Singleton, `DRV_FLAG_STATIC \| DRV_FLAG_HAS_IRQ`. The method contracts (modes, Surfaces, flip, V-Blank, palette, commands) are specified in [gpu-display-drivers.md](gpu-display-drivers.md), section 5. This section keeps the architectural rules.

- `display` is the only owner of the CRTC, video modes, display buffers, page flip, V-Blank and the hardware palette (decision 2).
- It hands out buffers as Surfaces (`display_surface`). `BACK` returns `ERR_BUSY` while a flip is pending.
- The palette has `2^bpp` entries in the current mode.
- The mode table also holds the CRTC register values and the page addresses (including the text page). The special case "if mode is 3, write the high address register" disappears from the Screen Manager.
- Protocol of a frame: draw into `BACK`, request the flip after the GPU finished, wait for it, then ask for `BACK` again.

## 6. `gfx2d` library

A library over a Surface, **not a driver**: no hardware, no state of its own beyond a context. It replaces `vbuf`, `vbuf_16k1b`, `vbuf_64k8b` and `gfx8.c`.

### 6.1. Scope by capability

| Group | 16 KB class (`SURF_CPU`) | 32 and 64 KB class |
| --- | :-: | :-: |
| `clear`, `fill`, `copy`, `scroll`, `blit` (with color key), `glyph`, `text` | yes (blitter and CPU) | yes (blitter) |
| `pixel`, `get_pixel`, `hline`, `vline`, `line`, `rect` | yes (CPU) | **no** (`ERR_NOT_SUPPORTED`); use the GPU |

Pixel formats of 1, 2, 4 and 8 bits are handled by small per-format branches. Everything else in a large mode is the GPU’s job.

### 6.2. Interface

```c
void    gfx2d_begin(const surface_t *s);          // select the target
uint8_t gfx2d_caps(const surface_t *s);
void    gfx2d_set_clip(int16_t x, int16_t y, int16_t w, int16_t h);
void    gfx2d_set_colors(uint8_t fg, uint8_t bg);
void    gfx2d_set_font(uint8_t font_id);
void    gfx2d_clear(uint8_t color);
void    gfx2d_fill(x, y, w, h, color);
void    gfx2d_copy(sx, sy, dx, dy, w, h);
void    gfx2d_scroll(int16_t lines, uint8_t fill);
void    gfx2d_blit(uint32_t src_phys, uint16_t stride, x, y, w, h, key);   // key = GFX2D_OPAQUE for none
void    gfx2d_glyph(int16_t x, int16_t y, uint8_t ch);
void    gfx2d_text(int16_t x, int16_t y, const char *s);
// CPU only, 16 KB class:
void    gfx2d_pixel(x, y, color);   uint8_t gfx2d_get_pixel(x, y);
void    gfx2d_hline(x, y, len, color);   void gfx2d_vline(x, y, len, color);
void    gfx2d_line(x1, y1, x2, y2, color);   void gfx2d_rect(x, y, w, h, color);
```

### 6.3. Mapping from `vbuf`

| `vbuf` method | Now |
| --- | --- |
| `clear`, `clear_rect`, `scroll_*`, `copy_rect`, `set/get_clip_rect` | `gfx2d_clear`, `gfx2d_fill`, `gfx2d_scroll`, `gfx2d_copy`, clip in the context |
| `put/get_pixel`, `hline`, `vline`, `line`, `draw_rect`, `fill_rect` | `gfx2d_*` (CPU, 16 KB class) and `gfx2d_fill` |
| `draw_char`, `draw_char_at_addr`, `draw_bitmap` | `gfx2d_glyph`, `gfx2d_blit` |
| `swap_buffers`, `get_backbuf`, `clear_backbuf` | `display_flip`, `display_surface(BACK)`, `gfx2d_clear` |
| `init`, `get_mode_info` | `display_set_mode`, `display_mode_info` |

The console (`console.c`) becomes a client: it draws glyphs through `gfx2d_glyph` into the text Surface and no longer knows `MM_TEXT_PHYS` or the 80-byte line layout.

## 7. Font service

A small **service driver** without hardware. The console, `gfx2d` and P3D must agree on where a font is and how large it is.

```c
typedef struct {
    uint32_t phys;          // physical address of the glyph bitmaps
    uint16_t count;         // number of glyphs
    uint8_t  w, h;          // glyph size in pixels (w <= 8 in v1)
    uint8_t  first;         // code of the first glyph
    uint8_t  glyph_bytes;   // bytes per glyph (h for 1 bpp, w <= 8)
    uint8_t  flags;         // FONT_1BPP (the only format in v1)
    uint8_t  _r;
} font_t;                   // 12 bytes
```

| Function | Contract |
| --- | --- |
| `font_default()` | id of the system font (8x8, in ROM, id 0) |
| `font_get(id, font_t *out)` | descriptor, `ERR_BAD_PARAMETER` for an unknown id |
| `font_register(const font_t *f)` | id of a loaded font (up to 8 fonts in total) |
| `font_glyph(id, ch)` | physical address of the glyph (for the blitter and the GPU) |

P3D takes a font from the service: libp3d fills the `FONT` table entry (bank and offset) from `font_get`.

## 8. `kbd` driver

### 8.1. Model

The hardware gives the state of every key. The driver keeps **one bit field of 256 bits (32 bytes) for the current state and one for the previous state**. On every poll (timer or interrupt):

1. read the hardware state into `cur`;
2. `diff = cur xor prev`; each set bit is one event with its key code and direction (down or up);
3. `prev = cur`.

The driver **does not produce ASCII**. The old behavior (a stream of ASCII codes built from state changes) conflicts with programs that poll the state, and it is removed. Two changes of one key within one poll interval merge into one, which is acceptable.

### 8.2. Key codes

Key codes follow the USB HID keyboard page (one byte): letters `0x04-0x1D`, digits `0x1E-0x27`, `Enter 0x28`, `Esc 0x29`, `Backspace 0x2A`, `Tab 0x2B`, `Space 0x2C`, `F1-F12 0x3A-0x45`, arrows `0x4F-0x52`, modifiers `0xE0-0xE7`. A table maps the hardware key numbers to these codes. Everything above the driver uses only `KEY_*`.

```c
typedef struct { uint8_t code; uint8_t flags; } key_event_t;   // 2 bytes
// flags: b0 DOWN, b1 REPEAT, b4 SHIFT, b5 CTRL, b6 ALT, b7 ALTGR

uint8_t kbd_get_event(key_event_t *e);   // 0 if the queue is empty
uint8_t kbd_is_down(uint8_t code);       // current state
uint8_t kbd_locks(void);                 // CAPS, NUM, SCROLL
uint8_t key_to_char(uint8_t code, uint8_t flags, uint8_t locks);   // pure function
void    kbd_set_layout(uint8_t layout);  // KBD_LAYOUT_US, KBD_LAYOUT_ES
```

`key_to_char` has the layout tables (plain, Shift, AltGr). Special keys give the `KBD_*` values of today, so existing code works unchanged. `kbd_hit()` and `kbd_getc()` stay as thin wrappers (read events, ignore key-up events, convert). Auto-repeat is generated in the driver and marked `REPEAT`.

### 8.3. Placement

- The interrupt top half only samples the hardware state and queues nothing but a flag (budget 100 T-states).
- The bottom half runs the diff, updates the event ring and calls the Screen Manager hook.
- The ring holds 32 events.

## 9. Screen Manager, version 0.2

The changes to the Screen Manager (display mode per screen, input streams and state, hot keys, focus-change rules) are merged into [screen-manager.md](screen-manager.md), version 0.2: the mode in section 6, hot keys and focus change in section 9.1, the input calls in section 11.1. The decisions in short:

- A screen has a display mode (a `DISPLAY_MODE_*` id). The manager sets it on activation if it differs, loads the palette (`2^bpp` entries) and applies the P3D shader pack. The mode-3 special case is removed.
- The manager is the only reader of `kbd_get_event`. It applies hot keys first, then delivers the event to the **active screen** only.
- Input has two models, chosen per screen at open: a stream (console) and a state (polling, Unity style).
- A hot key is absorbed completely. A focus change clears the stream queue and masks the keys that are held.

## 10. GPU in all modes

The P3D shaders assume 8 bpp and a pitch of 320 today. To run in the other modes the system block of a GPU call gets the destination description from the Surface:

```c
struct SysArgs {            // 8 bytes today, extended
    u8 fb_page; u8 table_page; u8 screen; u8 flags;
    u8 fb_fmt;              // channel pixel format of the Surface (1, 2, 4, 8 bpp)
    u8 _r;
    u16 fb_pitch;           // bytes per line of the Surface
};
```

The prologue loads the channel mode and the pitch from these fields instead of constants. **Open:** the shaders that read 8 bpp source data into a 1, 2 or 4 bpp destination need format-specific variants (or a conversion). P3D v1 targets the 8 bpp modes (`M16_80`, `M32_160`, `M64_320`); the other modes follow.

> **Consistency note.** This block differs from the current ABI in [libp3d-architecture.md](libp3d-architecture.md), section 5.1: the region origin (`org_x`, `org_y`) is dropped here, and `fb_pitch` and `fb_fmt` already exist in the client block there (in pixels and as an enum, here in bytes and bits per pixel). See [open-issues.md](open-issues.md), A1.

## 11. Migration plan

Every stage ends with a working LX-DOS.

| Stage | Work | Acceptance |
| :-: | --- | --- |
| 1 | headers: `DISPLAY_MODE_*`, `surface_t`; `screen` uses `display_set_mode` | the mode-3 special case is gone; the console is unchanged |
| 2 | `display` becomes the only CRTC writer (registers from `gfx8_mode`, `vbuf_*`, `screen` move in); the mode table of section 3 | no module outside `display` writes CRTC registers |
| 3 | `gfx2d` extracted from `gfx8.c` and `vbuf_64k8b`; console and LX-DOS moved onto it; `vbuf_*` wrappers kept for one release | console draws only through `gfx2d` |
| 4 | font service; console, `gfx2d`, libp3d use it | one font table for all consumers |
| 5 | `kbd` with state, events and `key_to_char`; wrappers `kbd_getc` and `kbd_hit` | LX-DOS input unchanged; a state-polling test program works |
| 6 | Screen Manager input and hot keys | `Ctrl+Fn` switches screens; no stuck keys |
| 7 | GPU surface format and pitch in the system block | P3D works in the 8 bpp modes |
| 8 | remove `vbuf`, `vbuf_16k1b`, `vbuf_64k8b`, `gfx8.c` | no references remain |

## 12. Open items

1. Confirm the horizontal resolutions (the table assumes 640, 320, 160, 80).
2. Palette size per mode (`2^bpp` entries): does the hardware palette index wrap or need a base per mode?
3. The hardware key numbers and the table to HID codes.
4. The CPU-window technique for the panic routine on the target hardware (window, bank).
5. Whether P3D must support 1, 2 and 4 bpp destinations, or only 8 bpp.
6. Number of fonts and the glyph width limit (the v1 format covers widths up to 8).

Cross-document conflicts and decisions are tracked in [open-issues.md](open-issues.md).