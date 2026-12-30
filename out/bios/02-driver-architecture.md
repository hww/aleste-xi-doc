# LX BIOS: Driver Architecture Specification

| Version | Date       | Changes | Author |
|---------|------------|---------|--------|
| 1.4     | 2026-12-28 | Finalized 5-byte `DRV_VTABLE` hooks (`VHOOK_DIRECT`, `VHOOK_OVL` via `RST 28h`, `VHOOK_USER` via `RST 20h` + `RET`), 1 KB user trampoline (`0xFAC0..0xFF3F` = 230 slots), build-time 5-byte grid verification in `mkrom`, and Window 3 system layout (`![Window 3 System Area (0xC000..0xFFFF)](gen/drv_top_layout.svg)

*Figure 1 — Window 3 System Area (0xC000..0xFFFF)*`) | hww |
| 1.3     | 2026-12-24 | Dual-environment slots, `RST 20h` user-environment hook with `RST_SRC` hardware address latch, `INT_OFF`/`INT_ON` critical sections | hww |
| 1.2     | 2026-11-05 | Converted to Markdown; corrected call-cost model, state diagram, and `activate_driver` | hww |
| 1.1     | 2026-01-01 | Simplified API, added memory context, fixed states | hww |
| 1.0     | 2024-01-15 | Initial specification | hww |

> **Units.** Timings are in Z80 **T-states** (clock periods) and are nominal minimums. Port addresses follow the `MMU v4b` port map (`mmu.yaml`).

---

## 1. Purpose and scope

This document defines the architecture, interfaces, calling conventions, slot formats, and memory placement rules for device drivers in the Aleste LX BIOS.

---

## 2. Design principles & cost model

1. **Polymorphism by copying 5-byte slot entries** (`VHOOK_DIRECT` or `VHOOK_OVL`) into a fixed table, rather than indirect pointer calls.
2. **One slot address, two environments.** Every slot in `DRV_VTABLE` (`0xFAC0..0xFF3F`) has the exact same 16-bit address in Supervisor mode (where it executes `JP` or `RST 28h`) and in User mode (where the 1 KB user trampoline holds `RST 20h; RET`).
3. **Strict 5-byte grid without alignment gaps.** All driver VTables are linked contiguously starting at `MM_DRV_VTABLE` (`0xFAC0`) with zero padding (`ALIGN 32` / `ALIGN 64` are forbidden in `DRV_VTABLE`). `mkrom` enforces `(addr - 0xFAC0) % 5 == 0` for every exported symbol at build time.

| Operation / Call path | T-states | Notes |
|---|---:|---|
| Resident slot (`CALL` + `VHOOK_DIRECT` `JP` + `RET`) | 37 | 10 T-states overhead over a direct `CALL` |
| Overlay slot (`CALL` + `RST 28h` + `ovl_call` + `RET`) | ~730 | 5 bytes total; eliminates separate 7-byte resident stubs |
| User-mode slot (`CALL` + `RST 20h` hook + slot + `RET`) | ~260 + slot | Hardware `RST_SRC` latch + `env_rst_hook` dispatch |
| Polymorphic activation (`LDIR` of 25-byte min VTable) | 520 | One-time cost on `CMD_SWITCH_DRIVER` |

---

## 3. Driver kinds

- **Singleton drivers** (`MMU`, `ENV`, `INT`, `TIMER`, `DMA`, `DMAQ`, `CRTC`, `DISPLAY`, `GPU`, `SCREEN`): fixed 5-byte `DRV_VTABLE` entries at build time.
- **Polymorphic drivers** (`AUDIO`, `PALETTE`, `KBD`, `SND`, `FDC`): expose a fixed interface VTable (`__<drv>_vtable`); activating an implementation copies its 5-byte slot entries into `__<drv>_vtable` inside a hardware critical section (`INT_OFF`/`INT_ON`).

---

## 4. Driver interface

Every driver begins its VTable with five mandatory methods (`5 × 5 = 25 bytes`), followed by optional device-specific methods at offsets `25, 30, 35, ...`:

| Offset | Method | Purpose |
|---:|---|---|
| +0 | `detect()` | Verify hardware presence without allocating resources |
| +5 | `init()` | Initialize software state and data structures (idempotent) |
| +10 | `deinit()` | Release resources allocated by `init()` |
| +15 | `get_info()` | Return pointer to `DriverInfo` in `HL` (Supervisor only) |
| +20 | `command()` | Control dispatcher (command code in `A`) |
| +25+ | optional methods | Fast-path entry points (`DRV_VTABLE_ENTRY_SIZE = 5`) |

- **Result convention:** success is `CF = 0, A = 0`; failure is `CF = 1, A = error_code`.
- **Register preservation:** methods preserve `IX`, `IY`, and alternate registers (`AF', BC', DE', HL'`) unless documented otherwise.

---

## 5. Driver states

```mermaid
stateDiagram-v2
    [*] --> ABSENT
    ABSENT --> PRESENT: detect() succeeds
    ABSENT --> ABSENT: detect() fails
    PRESENT --> READY: init() succeeds
    PRESENT --> ABSENT: detect() fails
    READY --> PRESENT: deinit()
    READY --> ABSENT: device removed
    READY --> READY: command()
```

---

## 6. 5-byte VTable hooks & 1 KB user trampoline (`inc/bios/vhook.inc`)

### 6.1 Hook formats (`DRV_VTABLE_ENTRY_SIZE = 5`)

Every slot in `DRV_VTABLE` (`0xFAC0..0xFF3F`, `1152 bytes = 230 slots`) is exactly **5 bytes**:

| Environment | Macro | Machine bytes | Behavior |
|---|---|---|---|
| **Supervisor (resident)** | `VHOOK_DIRECT target` | `C3 lo hi 00 00` | `JP target` + 2 `NOP`s |
| **Supervisor (overlay)** | `VHOOK_OVL id, flags, target` | `EF id fl lo hi` | `RST 28h` (`0028h: JP ovl_call`) + overlay ID, flags, target address |
| **User (1 KB trampoline)** | `VHOOK_USER` | `E7 C9 00 00 00` | `RST 20h` (`MMU v4b` trap, `RST_SRC = slot + 1`) + `RET` + 3 `NOP`s |

> **Important (`z80asm`):** Inside `VHOOK_OVL`, `defb 0xEF` and separate `defb ovl_id` / `defb flags` directives are used so `z80asm` emits exact opcode `0xEF` (`RST 28h`) and resolves `EXTERN OVL_ID_*` relocations cleanly.

### 6.2 Call paths

**Supervisor call:**

```text
CALL __scr_open (0xFE1F)
  └─► VHOOK_OVL OVL_ID_SCR, 0, scr_open_ovl
        └─► RST 28h (0x0028 -> JP ovl_call) maps OVL_SCR_P1 into Window 1, calls scr_open_ovl, restores Window 1, RET
```

**User-mode call (via 1 KB trampoline):**

```text
User: CALL __display_mode_count (0xFDEF)
  └─► User Window 3 (0xFDEF): E7 (RST 20h)
        ├─► Hardware latches RST_SRC = 0xFDF0, switches to Supervisor, increments sup_depth
        ├─► 0x0020 (JP env_rst_hook): reads slot = RST_SRC - 1 = 0xFDEF, unmasks INT, calls 0xFDEF in Supervisor
        ├─► Supervisor 0xFDEF: VHOOK_DIRECT disp_mode_count_impl -> returns A = 9
        └─► env_rst_hook re-masks INT, arms exit (OUT (0F1h), 0), restores User SP, RET -> User 0xFDF0 (C9 = RET) -> User caller
```

### 6.3 Polymorphic activation

```asm
__audio_activate_driver:
    out  (0xE8), a              ; CRIT_ENTER: sup_depth + 1 (preserves AF and IFF1)
    ld   (current_driver), hl   ; store SOURCE table pointer (not destination slot)
    ld   de, __audio_vtable
    ldir                        ; copy (5 + n) * 5 bytes
    out  (0xE9), a              ; CRIT_EXIT:  sup_depth - 1
    xor  a
    ret
```

### 6.4 Reserved restart vectors

| Vector | Constant | Role |
|---|---|---|
| `0020h` | `RST_USER_HOOK` | User trampoline trap (`MMU v4b` latches `RST_SRC = addr + 1` -> `JP env_rst_hook`) |
| `0028h` | `RST_OVL_CALL` | Supervisor overlay dispatcher (`JP ovl_call`) |
| `0030h` | `RST_SYS_CALL` | Reserved supervisor system gate before `0038h` |
| `0038h` | — | Maskable interrupt (`IM 1` -> `JP __int_isr`) |
| `0066h` | — | Non-maskable interrupt (`NMI`) |

---

## 7. Memory placement & Window 3 layout

The memory organization of the kernel and Window 3 system area is generated from `os_cbanks.yaml`:

![C-Banks Kernel Layout (Z80 64 KB Windows)](gen/os_cbanks_kernel.svg)

*Figure 2 — C-Banks Kernel Layout (Z80 64 KB Windows)*

![Window 3 System Area (0xC000..0xFFFF)](gen/drv_top_layout.svg)

*Figure 3 — Window 3 System Area (0xC000..0xFFFF)*

### Placement rules

- **Window 0 (`0000h–3FFFh`):** Permanent BIOS resident code and vectors (`0000h`, `0020h`, `0028h`, `0038h`, `0066h`).
- **Window 1 (`4000h–7FFFh`):** Temporary overlay window (`OVL_VBUF_P1`, `OVL_GPU_P1`, `OVL_SCR_P1`, physical slot `0xEC0000`). `ovl_call` automatically saves the caller's Window 1 bank (`ovl_p1_caller`), maps the target overlay, executes it, and restores Window 1 on return.
- **Window 2 (`8000h–BFFFh`):** Working window for caller buffers, video tables, and DMA staging. Drivers that modify Window 2 (`0xEE` / `0xFE`) must save and restore the previous bank before returning.
- **Window 3 (`C000h–FFFFh`):** Contains `DOS_TOP`, `DRV_CODE`, `DRV_DATA`, `DRV_VTABLE` (`0xFAC0..0xFF3F`), and `DRV_KSTACK` (`0xFF40..0xFFFC`). In User mode, `env_create_sys_impl` initializes `0xFAC0..0xFF3F` with 5-byte `VHOOK_USER` slots (`E7 C9 00 00 00`).

---

## 8. Caller memory access & interrupt safety

- **Caller pointers:** Because an overlay in Window 1 or User memory mapping may hide the caller's buffer, overlay drivers access caller memory through `ovl_p1_caller` / `__dma_phys` or environment segment copy primitives (`__env_seg_copy`), never by assuming Window 1 holds caller RAM.
- **Interrupt handlers (`DRV_FLAG_HAS_IRQ`):** ISRs must never invoke `ovl_call` or non-reentrant driver slots. An ISR saves all touched registers and `SUPER_MMIO_PAGE` (`0xEA`), performs minimal work, and signals the main loop via flags or queues.

---

## 9. Build-time ABI & alignment verification (`tools/mkrom`)

When building `LX.ROM`, `mkrom` parses `build/aleste.map` and:

1. Exports all public symbols (`__<drv>_*`) into `build/bios_abi.asm` along with an `ABI_ID` fingerprint checked when loading `LXDOS.SYS`.
2. **Enforces 5-byte alignment:** For every public symbol in `DRV_VTABLE`, `mkrom` verifies `(addr - 0xFAC0) % 5 == 0` and fails the build if any gap or misaligned entry shifts subsequent slots off the 5-byte grid.
3. Generates `build/user_vtable.bin` (`0xFAC0..0xFFFF`) containing the matching 5-byte `VHOOK_USER` slots.

---

## 10. File layout

```text
aleste-xi-bios/
├── include/
│   ├── bios/                C headers (drivers.h)
│   └── drivers/             C driver APIs (display.h, screen.h, gpu.h, kbd.h, mmu.h, env.h, ...)
├── inc/
│   ├── bios/                vhook.inc (VHOOK_DIRECT, VHOOK_OVL, VHOOK_USER), drivers.inc, errors.inc
│   ├── drivers/             auto-generated EXTERN declarations (build/inc/drivers/*.inc)
│   └── hardware/            memmap.inc, ports_aleste.inc, memory_aleste.inc
├── drivers/                 assembly driver implementations
└── tools/                   mkrom.c, geninc.c, inc2h.c, mkdbg.c, mkdos.c
```

---

## Appendix A: Polymorphic driver example (`audio`)

```asm
include "inc/bios/vhook.inc"

; ---- audio.asm: polymorphic interface slot in DRV_VTABLE (no ALIGN!) ----
    SECTION DRV_VTABLE
    PUBLIC __audio_vtable
__audio_vtable:
__audio_detect:      VHOOK_DIRECT _undefined_method    ; +0  (5 bytes)
__audio_init:        VHOOK_DIRECT _undefined_method    ; +5  (5 bytes)
__audio_deinit:      VHOOK_DIRECT _undefined_method    ; +10 (5 bytes)
__audio_get_info:    VHOOK_DIRECT _undefined_method    ; +15 (5 bytes)
__audio_command:     VHOOK_DIRECT _undefined_method    ; +20 (5 bytes)
__audio_play_note:   VHOOK_DIRECT _undefined_method    ; +25 (5 bytes)
__audio_vtable_end:

; ---- concrete implementation table ----
__audio_ay8910_vtable:
    VHOOK_DIRECT _audio_ay8910_detect
    VHOOK_DIRECT _audio_ay8910_init
    VHOOK_DIRECT _audio_ay8910_deinit
    VHOOK_DIRECT _audio_ay8910_get_info
    VHOOK_DIRECT _audio_ay8910_command
    VHOOK_DIRECT _audio_ay8910_play_note
```

---

## Appendix B: Overlay-backed driver example (`palette_12b` / `screen`)

```asm
include "inc/bios/vhook.inc"

    SECTION DRV_VTABLE
__palette_12b_vtable:
    VHOOK_OVL OVL_ID_VBUF, 0, _palette_12b_detect_ovl      ; +0  (5 bytes, RST 28h)
    VHOOK_OVL OVL_ID_VBUF, 0, _palette_12b_install_ovl     ; +5  (5 bytes)
    VHOOK_OVL OVL_ID_VBUF, 0, _palette_12b_get_info_ovl    ; +10 (5 bytes)
    VHOOK_OVL OVL_ID_VBUF, 0, _palette_12b_command_ovl     ; +15 (5 bytes)
    VHOOK_OVL OVL_ID_VBUF, 0, _palette_12b_uninstall_ovl   ; +20 (5 bytes)
    VHOOK_OVL OVL_ID_VBUF, 0, _palette_12b_set_color_ovl   ; +25 (5 bytes)
    VHOOK_OVL OVL_ID_VBUF, 0, _palette_12b_set_border_ovl  ; +30 (5 bytes)
    VHOOK_OVL OVL_ID_VBUF, 0, _palette_12b_load_ovl        ; +35 (5 bytes)
```

---

## Appendix C: Physical C-Banks Layout

![C-Banks Layout (Fixed)](gen/os_cbanks.svg)

*Figure 4 — C-Banks Layout (Fixed)*

<sub>Notes:<br>1) Color indicates the physical SDRAM internal bank: BA[1:0] = PAGE[1:0] = addr[17:16].<br>2) The MMIO range is decoded on the bus and never reaches the SDRAM. In legacy mode, I/O also goes to FF0000 + port. Everything else in slot 3 is free RAM, for example for GPU surfaces, MS2 samples or a future RAM disk.</sub>

- Color indicates the physical SDRAM internal bank: `BA[1:0] = PAGE[1:0] = addr[17:16]`.
- The MMIO range (`0xFF0000..0xFFFFFF`) is decoded on the bus and never reaches SDRAM.

*End of document.*
