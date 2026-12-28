# LX BIOS: Screen Manager Specification

| Version | Date | Changes |
| --- | --- | --- |
| 0.1 | 2026-12-07 | Draft: screens, focus, throttling, syscalls |
| 0.2 | 2026-12-25 | Merged the Screen Manager changes of the architecture document (section 9): display mode per screen, input (stream and state), hot keys, focus-change rules; the panic path is CPU-only; the system block layout is referenced instead of repeated; part of the documentation set |

> **Part of the LX display documentation set.** Map and reading order: [index.md](index.md). Open points and conflicts: [open-issues.md](open-issues.md).

> **Conventions.** Symbolic names (`SYS_SCR_*`, `DSP_*`, `SCR_*`) get their values in the kernel and BIOS specifications. Timings are Z80 T-states, **estimates to be verified on hardware**. Terms follow the LX BIOS Driver Architecture Specification (`../bios/02-driver-architecture.md`), the driver placement rules, the scheduler specification (`../bios/03-multitasking.md`), the **GPU and Display Controller Drivers Specification** ([gpu-display-drivers.md](gpu-display-drivers.md), called *the driver specification* below) and the system architecture ([display-input-architecture.md](display-input-architecture.md), called *the architecture* below).

## 1. Purpose and scope

Several applications run at the same time, and there is one display. The **Screen Manager** gives every application an abstract screen and decides which one is shown. It is **not a window system**: exactly one screen is shown at a time. Showing several applications side by side, and split-screen between them, are deferred (section 18). Split-screen inside one application is not the manager's business: libp3d handles it with several viewports in one scene.

The manager is a **service driver**: it has the standard driver lifecycle (VTable, states, dependencies) but no hardware of its own.

```text
application --libp3d--> syscalls --> Screen Manager --> gpu driver, display driver
LX-DOS console ----------(same path, an ordinary client)
kernel (boot, panic, debug) --> system screen (screen 0), same manager
```

Out of scope: scene data formats and drawing (libp3d), the GPU packet transport and the display controller (driver specification), the keyboard driver and key codes (architecture, section 8), window management.

## 2. Design decisions

| # | Question | Decision |
| --- | --- | --- |
| 1 | One display buffer set or one per application? | **One shared double-buffered frame**, owned by the display driver. Only the active screen draws. No per-application buffers. The display driver reallocates the frame when the active screen's display mode differs |
| 2 | Does the kernel have its own screen? | **Yes**: the system screen (screen 0), owned by the kernel, with a small table bank, a text window and a font. The mode of the system screen is an open item ([open-issues.md](open-issues.md), A2). The mode of every other screen is part of its description (section 6) |
| 3 | Where does the LX-DOS console draw? | In **its own screen**, as an ordinary client. The kernel never depends on LX-DOS, so panic and debug output work when LX-DOS is dead. How a console that renders on the CPU (`gfx2d`) takes part in the frame protocol is open ([open-issues.md](open-issues.md), A3) |
| 4 | Does an application have a screen? | A graphics application opens one (or more) screens. A text-only program writes to the console and opens none |
| 5 | Who hands out screen memory? | The **kernel** allocates banks. The application **names** them when it opens a screen. The manager **checks** them. Display buffers belong to the display driver and are never visible to applications |
| 6 | What happens to requests from inactive screens? | They are accepted and **discarded** without work for the GPU. `present` on an inactive screen sleeps until the next frame (section 7.4) |
| 7 | Is the graphics library a driver? | No. Three entities: the GPU and display controller are **drivers**; the Screen Manager is a **service driver**; libp3d is a **user library**. `gfx2d` is also a library and the font service a service driver (architecture, section 1) |

## 3. Concepts

- **Screen.** A client's drawing target: an owner task, a table bank (the scene), a palette, an optional shader pack, and a state. Up to `SCR_MAX` client screens plus the system screen exist.
- **Active screen.** Exactly one screen is active (has the focus). Only it reaches the GPU and the display. All others are **inactive**: they keep their data and wait.
- **System screen (screen 0).** Owned by the kernel. Can be shown on top of the active screen (overlay) or instead of it (exclusive).
- **Display buffers.** One double-buffered frame, allocated by the display driver. The manager asks the display driver for the back buffer and passes it to the GPU in the system part of each call. Applications never name it.
- **Region.** The description has region fields, which must be zero in v1 (the full display). They exist so that tiling can be added without changing the interface.

## 4. Driver identity

| Item | Value |
| --- | --- |
| Name | `LX Screen Manager` |
| Flags | `DRV_FLAG_STATIC`, **`DRV_FLAG_SERVICE`** (new) |
| Dependencies | `gpu`, `display`, `MMU`, memory manager, scheduler |
| Placement | resident (page 0): syscall entries, queue, pump hook, VBlank hook. Overlay (page 1): open, close, palette, activate, cleanup |

**`DRV_FLAG_SERVICE`:** the driver has no hardware. `detect()` only checks that its dependencies are READY and never touches ports. Lifecycle, initialization order and dependency cycle checks are those of all drivers.

States: ABSENT (a dependency is missing), PRESENT (dependencies are READY), READY (tables allocated, system screen created, hooks installed). `init()` creates the system screen and installs the completion hook of the GPU and the V-Blank hook of the display. `deinit()` closes all screens.

## 5. Ownership and buffers

| Object | Allocated by | Named by | Checked by |
| --- | --- | --- | --- |
| Display buffers | display driver | not named (the manager passes the back buffer in the system block) | display driver |
| Table bank of a screen | kernel memory manager, to the task | the application, in `open` | manager: owned by the caller, not used by another screen |
| Data banks (pixels, maps, fonts) | kernel memory manager | inside the application's own tables | **not checked** (see 14) |
| Shader pack image | the application | `pack_bank`, `pack_off` in `open` | manager: bank owned by the caller |
| Queue, palette save area, screen slot | the manager | not named |  |
| System screen bank | kernel | not named |  |

The memory manager provides a **bank ownership table** (owner task of each bank). Banks owned by the system (display buffers, kernel) are never accepted from a client.

## 6. Screen description and states

```c
struct ScreenDesc {           // 16 bytes, from the application to open()
    u8  flags;                // b0: HAS_PACK, b1: HAS_PALETTE, b3..b2: input model (0 none, 1 STREAM, 2 STATE, 3 BOTH)
    u8  table_bank;           // table bank of the scene
    u8  pack_bank;            // shader pack: load-only packet, valid if HAS_PACK
    u8  mode;                 // DISPLAY_MODE_* id of the screen
    u16 pack_off;
    u16 palette_ptr;          // initial palette in caller memory, valid if HAS_PALETTE
    i16 x, y, w, h;           // region, reserved: must be 0 in v1
};
```

If `HAS_PALETTE` is not set the screen starts with the system default palette. A non-zero region returns `ERR_NOT_SUPPORTED`.

`mode` is a `DISPLAY_MODE_*` id (architecture, section 3); an unknown id returns `ERR_NOT_SUPPORTED`. The palette of the screen has `2^bpp` entries of that mode. The `mode` byte and the input-model bits are proposed in this revision ([open-issues.md](open-issues.md), B3).

| State | Meaning |
| --- | --- |
| CLOSED | slot is free |
| OPEN | exists, inactive |
| ACTIVE | has the focus; draws |
| CLOSING | the owner left; waiting for the GPU before the slot is released |

An **active** screen cycles through frame phases:

```text
EDIT      the application owns its tables and writes them
QUEUED    present was called; the GPU renders from the tables (the application must not write them)
RENDERED  the GPU finished; the tables belong to the application again (event DSP_RENDERED)
```

## 7. Frame protocol

### 7.1. Calls of an active screen

`submit` copies call records into the **queue** of the manager, which holds `SCR_QUEUE_RECS` records. A full queue puts the caller to sleep until the pump frees space. `present` closes the frame. The application may then do its logic for the next frame in private memory and call `wait`, which returns when the tables are free (`DSP_RENDERED`).

```c
struct CallRec {              // 26 bytes
    u8  entry;                // GPU entry index, must be >= user_first
    u8  words;                // payload words: 12
    u8  client[16];           // client block, written by libp3d
    u8  sys[8];               // system block, written by the manager (section 11)
};
```

The client block is opaque to the manager. The manager fills the system block while copying the record into the queue.

### 7.2. Pump

The pump is the manager's only engine. It runs as a hook after a GPU completion and after V-Blank (bottom half: not preempted, never sleeps).

```text
pump():
  if gpu busy:                 return
  if flip not done yet:        return        // the back buffer is still being shown
  if a record is queued:       gpu_call(record.entry, record payload); return
  if the frame is closed:
      if the overlay is on and not yet drawn: queue its text call; return
      display_flip(); send DSP_RENDERED to the owner

on V-Blank hook:  if a flip was requested and is done: mark flip done; pump()
on GPU hook:      pump()
```

The back buffer cannot be drawn into until the previous flip has happened, so the first record of a frame waits for it. The application is not blocked by this: it can already edit and submit, because `submit` only queues.

The pump runs in the bottom half, so a launch does not cost a context switch. If the kernel cannot call hooks (driver specification, section 7), the pump runs in a system task and each launch adds two context switches.

### 7.3. Frame pacing

The frame rate is a multiple of V-Blank: the next frame's first launch waits for the flip, and the flip waits for the render. A slow render lengthens the frame, which is the **frame hold** of the library.

### 7.4. Behavior of an inactive screen (throttling)

| Call | Inactive screen |
| --- | --- |
| `submit` | success; the records are **discarded** (no copy, no GPU work) |
| `present` | the caller **sleeps until the next V-Blank** or until activation; returns with `L = 1` (frame not shown) |
| `wait` | returns at once (nothing in flight) |
| `palette` | written to the save area, not applied |
| `open`, `close`, `info` | work normally |

The sleep in `present` is what stops a background game loop from using the processor at full speed: it runs at most once per frame. An application should treat `L = 1` as a hint to skip expensive work. The cost of an idle presenter is one wake-up per V-Blank.

## 8. System screen

Screen 0 is created by `init()` from a static template in the ROM (a table bank with a viewport, a text table and a font). It belongs to the kernel and is not a syscall target.

| Mode | Behavior |
| --- | --- |
| `SYS_HIDDEN` | never drawn |
| `SYS_OVERLAY` | drawn as the last call of every frame of the active screen, over its content |
| `SYS_EXCLUSIVE` | screen 0 is the active screen (boot, panic, system messages) |

Kernel entry points (resident, not syscalls):

| Entry | In | Action |
| --- | --- | --- |
| `__scr_sys_mode` | A = mode | selects the mode. Leaving `SYS_EXCLUSIVE` returns the focus to the previous screen |
| `__scr_sys_clear` | none | clears the text window |
| `__scr_sys_puts` | HL = ASCIIZ, D = row, E = column, B = attribute (fg<<4 or bg) | writes text |
| `__scr_panic` | HL = ASCIIZ | **polling path**, never returns. Uses the minimal CPU-only routine of the architecture (section 4: a glyph drawn into a 16 KB 1 bpp buffer through a CPU window, resident in ROM). Uses no GPU, DMA, interrupts, queue or scheduler |

The overlay is one extra GPU call per frame and is limited to a few rows. The text entry of the GPU comes from the libp3d ABI (`P3D_ENTRY_TEXT`). The overlay needs a mode that P3D supports (the 8 bpp modes, architecture section 10); in other modes it is not drawn ([open-issues.md](open-issues.md), A2). The panic path replaces the earlier GPU-based one (B2).

## 9. Focus and activation

**Policy** (which screen gets the focus) belongs to the shell (LX-DOS) and the kernel. The manager only executes it. `activate` is privileged: the caller needs the focus capability (`CAP_FOCUS`).

```text
activate(new):
 1. discard the old screen's queue; wait until the GPU is idle and no flip is pending
 2. if the new screen's mode differs from the current one: display_set_mode (reallocates and clears the buffers)
 3. load the new screen's palette (display_pal_load from its save area)
 4. if the new screen's shader pack differs from the loaded one: gpu_load it (compare pack_bank, pack_off)
 5. active = new; raise the priority of its owner (PRIO_FOCUS) and restore the previous owner's
 6. send DSP_DEACTIVATED to the old owner and DSP_ACTIVATED to the new one
```

- When the mode is the same, the display keeps showing the **last frame of the old screen** until the new owner presents its first frame, so there is no blank flash. When the mode differs, `display_set_mode` clears the buffers, so the screen stays blank until the first frame of the new screen.
- After `DSP_ACTIVATED` the application redraws everything. This is already the normal case, because libp3d redraws the whole frame each time.
- Initial focus: the first client screen opened when no client screen is active. If the active screen closes, the focus goes to the previously active screen, or to the system screen in `SYS_EXCLUSIVE` if there is none.
- Key input is routed by the manager itself (section 11.1). The shell only sets the hot-key table (section 9.1) and the focus policy.

### 9.1. Hot keys and focus change

- **Hot keys.** A hot key is **absorbed completely**: neither the press nor the release reaches the application. By default `Ctrl+F1 ... F8` select a screen by number if it is open (the numbering of screen ids is an open item, [open-issues.md](open-issues.md), A7). The table `{modifiers, code, action, argument}` is set by the shell and needs `CAP_FOCUS`.
- **Focus change.** (1) The stream queue is cleared. (2) Keys held at the moment of the switch (including `Ctrl`) are **masked** for the new screen until they are released. (3) An inactive screen sees every key released and an empty stream. (4) A task can read only the keys of its own screen.

## 10. Palette

The hardware palette is global. It belongs to the active screen.

- Every screen has a **save area** in kernel memory (size from the display driver's capabilities, at most 768 bytes), allocated in `open`. It starts as the application's initial palette or the system default.
- `palette` writes the save area. If the screen is active it also calls `display_pal_load`.
- **System entries.** The entries `SYS_PAL_FIRST` to `SYS_PAL_FIRST + SYS_PAL_COUNT - 1` (a ramp of 16) are reserved for the system screen. After every `palette` call the manager restores them in the save area. Applications must not use them for their own colors. (In modes with 16 or fewer palette entries this reservation cannot hold: [open-issues.md](open-issues.md), A4.)
- Activation loads the whole palette once, so it costs one `display_pal_load` per focus change.

## 11. System calls

Calls use the scheduler's syscall mechanism (`A` = number, arguments in `HL` and `DE`, `BC` and index registers are scratch, results in `HL`, `A`, `F`). On failure `CF = 1` and `A` holds the error. On success `CF = 0`, `A = 0`.

| Syscall | In | Out | Notes |
| --- | --- | --- | --- |
| `SYS_SCR_OPEN` | HL = `ScreenDesc` | L = screen id | validates banks, allocates slot, queue share and save area |
| `SYS_SCR_CLOSE` | D = id |  | if the screen is active, activation passes as in section 9 |
| `SYS_SCR_SUBMIT` | D = id, E = count, HL = array of `CallRec` (only `entry`, `words` and `client` are read) |  | all or nothing: every record is validated first. May sleep if the queue is full |
| `SYS_SCR_PRESENT` | D = id | L = 1 if the frame was not shown | closes the frame; sleeps on an inactive screen (7.4) |
| `SYS_SCR_WAIT` | D = id |  | sleeps until the tables are free |
| `SYS_SCR_PALETTE` | HL = `PalReq` |  | `PalReq` is `u8 id, u8 first, u8 count, u16 data` |
| `SYS_SCR_ACTIVATE` | D = id |  | privileged (`CAP_FOCUS`) |
| `SYS_SCR_INFO` | HL = `ScreenInfo` buffer |  | display mode, active screen id and its owner, frame counter, `user_first`, `vec_count`, ABI version |

The system block written by the manager (8 bytes: back-buffer bank, table bank, screen id, flags, region origin) is defined by the libp3d ABI ([libp3d-architecture.md](libp3d-architecture.md), section 5.1). Its planned extension with the Surface format and pitch is in the architecture, section 10; the two differ, see [open-issues.md](open-issues.md), A1.

**Errors:** `ERR_BAD_PARAMETER` (unknown screen, not owned by the caller, entry below `user_first` or at or above `vec_count`, bank not accepted), `ERR_NO_MEMORY` (no free screen slot), `ERR_NOT_SUPPORTED` (non-zero region), `ERR_WRONG_STATE` (screen closing), `ERR_PERMISSION` (activate without `CAP_FOCUS`).

**Events** (event type `EV_DISPLAY`, a dedicated type, argument is a bit mask): `DSP_RENDERED` 0x01, `DSP_ACTIVATED` 0x02, `DSP_DEACTIVATED` 0x04, `DSP_VBLANK` 0x08 (to sleeping inactive presenters), `DSP_KEY` 0x10 (a key event is waiting for the screen; wakes a sleeping key wait). The scheduler must merge arguments of this type with OR (the sketch overwrites with the last value).

### 11.1. Input

The manager is the only reader of `kbd_get_event` (architecture, decision 7). It applies hot keys first (section 9.1), then delivers each event to the **active screen only**. The input model is chosen per screen in `ScreenDesc.flags` at `open`: `STREAM`, `STATE` or `BOTH`.

|  | Stream (console) | State (polling, Unity style) |
| --- | --- | --- |
| Meaning | queue of events or characters, consumed on read | the current key states and the edges of the last frame |
| Calls | `scr_key_get(id, &e)`, `scr_key_wait(id, &e)` (sleeps) | `scr_key_down(id, code)`, `scr_key_pressed(id, code)`, `scr_key_released(id, code)` |

- The edges of the state model are latched at the frame boundary (`present`): `edges = state xor prev`, so two reads of a key within one frame agree.
- The stream is one queue of 32 events for the active screen. It is cleared on a focus change.
- A sleeping `scr_key_wait` is woken by `EV_DISPLAY` with the bit `DSP_KEY` (merged with OR like the others).
- The call names are those of the architecture. Syscall numbers, registers and the event structure (`key_event_t`, architecture section 8.2) are to be assigned (section 19).

## 12. Task exit and cleanup

The kernel calls `command(CMD_OWNER_EXIT, task)` **before** it frees the task's banks:

1. For each screen of the task: if it is active, move the focus as for `close`; mark it CLOSING.
2. If a packet of that screen is in flight, wait for it by polling, within the packet time limit (`GPU_CMD_SET_WAIT_LIMIT`). On timeout the GPU driver recovers (reset and firmware reload).
3. Free the queue share, the save area and the slot.
4. Return. Only then does the kernel release the banks.

Without step 2 a bank could be reused while the GPU still reads it.

## 13. LX-DOS console and applications

- **Console.** An ordinary client. It opens a screen whose table bank holds a text window, and a system font shared read-only. Text programs use standard output and do not open screens.
- **Graphics application.** Libp3d opens one screen with the application's table bank. Split-screen within the application is two viewports in that bank and needs no extra screen.
- **Debug.** Frame counters and GPU times (from the driver statistics) are written to the system screen and shown as an overlay.

## 14. Privileges and protection

- Screen ids are checked against the caller (owner task).
- Entries below `user_first` (system programs such as block copy) are rejected for clients. Only the manager and the kernel can run them.
- The GPU writes **only** to the display buffers (the back buffer named by the manager in the system block). A client cannot make it write elsewhere.
- **Data banks are not validated.** The GPU only reads them, so a bad table can produce a wrong picture or read foreign memory as pixels, but cannot corrupt anything. A validator in libp3d may check the table bank directory later (section 18).
- The table bank of a screen must not be the table bank of another screen.

## 15. Resources and budgets

| Item | Value |
| --- | --- |
| `SCR_MAX` client screens | 8 (the scheduler has at most 8 tasks) plus the system screen |
| Queue | `SCR_QUEUE_RECS` = 16 records of 26 bytes = 416 bytes, for the active screen only |
| Save area | up to 768 bytes per open screen |
| Resident code and data | code <= 1.5 KB, data <= 1 KB |
| Overlay code | <= 3 KB |

Targets (estimates, to be measured):

| Operation | T-states |
| --- | --: |
| syscall entry and exit (from the scheduler sketch) | about 400 |
| `submit`, one record (copy of 26 bytes) | about 450 |
| pump launch of one record (`gpu_call` with 24 bytes) | about 800 |
| a frame of 10 records: submit (400 + 10 x 450) plus 10 launches | about 12,900, which is 4-5 percent of a 60 Hz frame at 16 MHz |
| activation | one `display_pal_load` plus an optional pack load |

The record path is the price of the simple queue. When it is too expensive, a **call list in the table bank** (one record per frame, walked by the GPU) reduces both syscalls and launches (section 18).

## 16. Compliance tests

1. `open` with banks that are not owned, owned by another task, or used by another screen: rejected. A non-zero region: `ERR_NOT_SUPPORTED`.
2. An inactive screen: `submit` discards, `present` sleeps until V-Blank and returns `L = 1`, no GPU call is made.
3. `activate`: palette and shader pack are switched, events are delivered, the old frame stays visible until the first new frame.
4. A frame of 16 records with a queue that is full: the caller sleeps and resumes; no record is lost or duplicated.
5. The back buffer is not used before the previous flip. The frame rate is a multiple of V-Blank when the render is slow.
6. Entries below `user_first` and unknown entries are rejected; nothing is queued after a rejected `submit`.
7. Exit of a task during a frame, active and inactive: the GPU is idle before its banks are freed; the focus moves.
8. Overlay on and off while the active screen presents; the system palette entries survive `palette` calls.
9. `__scr_panic` with the GPU busy, with the GPU hung, and with the scheduler stopped.
10. Two clients alternating focus for a long time, with no leak of slots, queue or save areas.
11. Input: a hot key is absorbed (press and release); keys held during a focus change are masked until released; state edges agree within a frame; the stream queue is cleared on a focus change; a key wait wakes on `DSP_KEY`.

## 17. Requirements on other components

| Component | Requirement |
| --- | --- |
| Scheduler | dedicated `EV_DISPLAY` with OR-merge of arguments; a way to sleep and wake from kernel code; an API to set a task's priority; the interrupt hook facility of the driver specification |
| Memory manager | bank ownership table; banks freed only after `CMD_OWNER_EXIT` returns |
| libp3d ABI | entry indexes, the client block layout, the system block layout, `P3D_ENTRY_TEXT` |
| BIOS | the `DRV_FLAG_SERVICE` bit and the `CMD_OWNER_EXIT` code |
| Display driver | palette entry size and mode count in `CMD_GET_CAPS`; `display_set_mode`, `display_surface`; palette of `2^bpp` entries |
| `kbd` driver | event ring read with `kbd_get_event`, and a hook that tells the manager that events are waiting (architecture, section 8) |

## 18. Deferred

- Several screens visible at once: regions, tiling, z-order and the retention of the regions of screens that skip a frame.
- Independent frame rates and off-screen surfaces.
- A call list in the table bank (one `present` per frame), which removes the queue.
- Validation of data banks by a libp3d routine.
- A focus-order policy (shell). The routing mechanism is in sections 9.1 and 11.1.

## 19. Open items

1. The size and the format of the palette entry, which decide the save-area size.
2. The tick rate and the packet time limit used in cleanup.
3. Whether the scheduler can wake and put to sleep tasks from inside a kernel hook.
4. The number of the `DRV_FLAG_SERVICE` bit and of `CMD_OWNER_EXIT`.
5. Closed: every display buffer is at most 64 KB (architecture, section 3), so `fb_page` stays a single bank number. A taller mode would reopen this.
6. The mode of the system screen, and the overlay in modes that P3D does not support ([open-issues.md](open-issues.md), A2).
7. Syscall numbers, registers and the event structure of the input calls (section 11.1).
8. The remaining conflicts with the architecture are tracked in [open-issues.md](open-issues.md).