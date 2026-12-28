# LX BIOS: GPU and Display Controller Drivers Specification

| Version | Date | Changes |
| --- | --- | --- |
| 0.1 | 2026-12-07 | Draft: GPU packet-transport driver, display controller driver |
| 0.2 | 2026-12-25 | Display driver merged with the display contract of the architecture document (modes by id, Surfaces, `display_surface`, `display_wait_vblank` with a count); method tables by index (BIOS 1.3 slot entries); placement wording aligned with BIOS 1.3; part of the documentation set |

> **Part of the LX display documentation set.** Map and reading order: [index.md](index.md). System architecture and the video mode table: [display-input-architecture.md](display-input-architecture.md). The caller of these drivers: [screen-manager.md](screen-manager.md). Scene data and the GPU call ABI: [libp3d-architecture.md](libp3d-architecture.md). Open points: [open-issues.md](open-issues.md).

> **Conventions.** Port, register, bit and constant names are symbolic (`GPU_REG_*`, `DISP_REG_*`, `IRQ_SRC_*`); their values belong to the hardware specification. Timings are Z80 T-states and are targets to be verified on hardware (BIOS specification, section 13). Terms, states, error codes and the calling convention follow the **LX BIOS Driver Architecture Specification** (`../bios/02-driver-architecture.md`, version 1.3 or later: slot entries and method indices, section 6) and the driver placement rules.

## 1. Purpose and scope

This document specifies two **singleton drivers**:

- **`gpu`**: starts programs on the graphics processor and reports their completion. It is a **packet transport**: the contents of a packet are opaque to it.
- **`display`**: the display controller: video modes (the table of the architecture document), display buffers as Surfaces, page flip, palette, and the V-Blank interrupt.

Out of scope: shader programs and firmware internals, scene data and formats ([libp3d-architecture.md](libp3d-architecture.md)), the sharing of the display among applications ([screen-manager.md](screen-manager.md)), the video mode table and the `surface_t` format ([display-input-architecture.md](display-input-architecture.md), section 3: used here, not redefined), and the hardware port map.

Layering:

```text
application --libp3d--syscall--> Screen Manager (service driver)
                                   |-- gpu driver     (packets in, status out)
                                   |-- display driver (mode, buffers, flip, palette, V-Blank)
```

Only the Screen Manager and the kernel (boot, panic) call these two drivers. Applications never do.

### 1.1. Design rules

1. **Conventions live in the firmware descriptor, not in code.** Vector base, payload address and ABI version are read from a descriptor (section 4.7). Nothing that may change is hard-coded in the drivers or in their callers.
2. **One packet format for everything:** a program call, a firmware load and a shader-pack load are all the same packet.
3. **No hidden waiting.** Methods return immediately. Waiting is explicit (`gpu_wait` for boot and panic, events otherwise).
4. **Interrupt top halves only record.** All decisions are made in the bottom half (section 7).

## 2. Hardware model seen by the drivers

### 2.1. GPU

- **Program memory** of `prog_size` instructions. Addresses are instruction numbers. A 32-bit instruction occupies two 16-bit words.
- A resident **bootloader** at the top of program memory executes packets. It is part of the hardware and is not replaced by drivers.
- Registers (symbolic): `GPU_REG_PKT_BANK` and `GPU_REG_PKT_OFF` (physical address of a packet), `GPU_REG_CMD` (command: `GPU_CMD_START`), `GPU_REG_STATUS` (BUSY and last status).
- A program ends with `HALT n`. **`n` is the status byte** of the call. The hardware then clears BUSY and raises `IRQ_SRC_GPU` if enabled.

### 2.2. Display controller

- Mode registers (`DISP_REG_*`): resolution, bits per pixel, timing.
- A display page register that selects the buffer being shown.
- A palette of 256 entries. The entry format and port are given by the hardware specification.
- A V-Blank interrupt (`IRQ_SRC_VBLANK`).

## 3. Common rules

- Both drivers are **singletons** (`DRV_FLAG_STATIC`) with `DRV_FLAG_HAS_IRQ`. The VTable is fixed at build time. Callers use the driver's own labels: `call __gpu_start`, `call __display_flip`. The drivers have no slot table in the user environment (BIOS 6.4), so applications cannot call them.
- **Calling convention** is BIOS section 4.4: CF=0 and A=0 on success, CF=1 and A=error on failure; AF, BC, DE and HL may be clobbered; IX, IY and the alternate set are preserved. Extra results are returned in B, DE and HL as documented per method.
- **Physical address (`PhysAddr`)** is passed in E:HL. E is the bank number (64 KB unit) and HL is the offset inside the bank. It is the form the GPU uses.
- **Placement.** All public methods, the VTable and the interrupt top halves are in the resident part. `init`, firmware loading and rarely used commands may be in an overlay; such a method is reached through an overlay slot entry (`DRV_SLOT_OVL`, BIOS 6.4), and no VTable entry jumps into the overlay window directly. The page numbers of the placement rules differ from the BIOS specification: see [open-issues.md](open-issues.md), A6.
- Memory pointers passed to methods (`payload`, palette data) must point into memory that is **currently mapped** for the kernel. Mapping them is the caller's job.

## 4. GPU driver

### 4.1. Identity

| Item | Value |
| --- | --- |
| Name | `LX GPU Packet Driver` |
| Flags | `DRV_FLAG_STATIC \| DRV_FLAG_HAS_IRQ` |
| Dependencies (`DEPENDS_ON`) | `MMU`, `PIC` |
| Packet buffer | one, driver-owned, in the system area (page 3), size `GPU_PKT_BUF_SIZE` |

### 4.2. Packet format

```c
struct GpuPacket {            // in physical RAM, word-aligned
    u16 load_words;           // payload length in 16-bit words, even; 0 = nothing to load
    u16 load_addr;            // program memory address (instruction number) for the payload
    u16 entry_addr;           // instruction address to run; 0xFFFF = load only, do not run
    u16 payload[];            // load_words words, two words per program memory cell
};
```

The bootloader copies the payload to `load_addr`, then jumps to `entry_addr`. With `entry_addr = 0xFFFF` it raises the interrupt and halts with status 0 (load only). With `load_words = 0` it jumps straight to `entry_addr`.

### 4.3. Packet rules

The driver validates every packet that passes through `gpu_start` and `gpu_call`:

1. `load_words` is even.
2. `load_addr + load_words / 2 <= load_limit` (the first address that packets must not overwrite, from the descriptor). The bootloader area is never written.
3. The packet (header and payload) lies inside **one 64 KB bank** and starts on a word boundary.
4. `entry_addr` is `0xFFFF`, or lies below `load_limit`. For `gpu_call` it is computed from the descriptor (section 4.8) and lies in the vector range.
5. The payload is opaque. The driver neither reads nor interprets it.

A violation returns `ERR_BAD_PARAMETER` and nothing is started.

### 4.4. Execution protocol

```text
caller                       gpu driver                      GPU
  |-- gpu_call / gpu_start --> validate; BUSY? -> ERR_BUSY
  |                           build packet in the packet buffer (gpu_call)
  |                           write packet address; write START ---> bootloader: copy, jump
  |<-- return (CF=0) --------  busy = 1                         ... program runs ...
  |                                                            HALT n; BUSY=0; IRQ
  |                           top half: status = n; busy = 0; post event
  |<-- hook / event ---------  (bottom half)
  |-- gpu_poll / gpu_status -> B = n
```

Only **one packet is in flight**. The packet buffer is busy until completion. A second start returns `ERR_BUSY`.

### 4.5. Status byte

| Bits | Meaning |
| --- | --- |
| 6..0 | result code of the program. `0` = success. Recommended ranges: `0x01-0x1F` ABI-level errors (unknown entry, bad bank, bad table, bad range), `0x20-0x7F` program-specific |
| 7 | reserved for the hardware (see the hardware specification) |

The driver **does not interpret** the code. A call that reached `HALT` completes with CF=0 whatever the code is. The caller reads the code in B. `GPU_ST_ERROR` (sticky flag, section 4.8) is set when the code is not zero.

### 4.6. States

| State | Condition | Valid operations |
| --- | --- | --- |
| ABSENT | no response from the GPU | `detect`, `get_info` |
| PRESENT | the GPU responds, no firmware loaded | `detect`, `init`, `deinit`, `command` (`GET_STATUS`, `LOAD_FIRMWARE`) |
| READY | firmware loaded and descriptor valid | all methods |

`BUSY` is a run-time flag of the READY state, not a separate driver state.

- `detect()`: reads `GPU_REG_ID` and `GPU_REG_STATUS`. No side effects.
- `init()`: loads the default firmware (`__gpu_default_fw`, a descriptor built into the BIOS ROM), checks `abi_version`, enables `IRQ_SRC_GPU`. Idempotent.
- `deinit()`: waits for or abandons the running packet, disables the interrupt, clears the hook.

### 4.7. Firmware descriptor

A firmware image is built as a **load-only packet**. The build tool also produces a descriptor, which the driver reads on `LOAD_FIRMWARE`. All conventions of the firmware are in it.

```c
struct GpuFwDesc {            // 18 bytes
    u16 signature;
    u16 abi_version;          // major << 8 | minor of the packet and entry convention
    u16 load_limit;           // first instruction address packets must not overwrite
    u16 vec_base;             // instruction address of entry vector 0
    u16 args_addr;            // instruction address where call payloads are loaded
    u16 args_max;             // maximum payload length, words
    u16 image_off;            // offset of the firmware image packet in image_bank
    u8  vec_count;            // number of entry vectors
    u8  user_first;           // first entry index callable by clients; lower entries are system-only
    u8  image_bank;           // bank of the firmware image packet
    u8  _r;
};
```

The descriptor is also what `CMD_GET_CAPS` returns (a copy). The Screen Manager and libp3d read `vec_count`, `user_first` and `abi_version` from it. A major ABI mismatch makes `init()` fail with `ERR_CONFIG`.

### 4.8. Methods

Optional methods follow the five mandatory ones (BIOS 4.2). The table gives the method **index**; the slot offset is `index x DRV_SLOT_SIZE` (BIOS 6.4).

| Index | Method | In | Out and notes |
| --: | --- | --- | --- |
| 5 | `gpu_start` | E:HL = packet | CF=0 started. Errors: `ERR_BUSY`, `ERR_BAD_PARAMETER`, `ERR_WRONG_STATE`. Does not wait. For system use (raw packets) |
| 6 | `gpu_poll` | none | CF=0 and B = status byte if the packet has finished. CF=1, A=`ERR_BUSY` if it is running |
| 7 | `gpu_call` | A = entry index, HL = payload (mapped), C = payload words | Builds the header (`load_addr = args_addr`, `entry_addr = vec_base + A`), copies the payload into the packet buffer, then starts as `gpu_start`. Errors as `gpu_start`; `ERR_BAD_PARAMETER` if `A >= vec_count` or `C > args_max` |
| 8 | `gpu_load` | E:HL = image packet | Starts a load-only packet and waits by polling. For firmware and shader packs at load time |
| 9 | `gpu_wait` | DE = timeout in ticks (0 = default) | Polling wait. CF=0 and B = status, or CF=1, A=`ERR_TIMEOUT`. For boot and panic, when there is no scheduler |
| 10 | `gpu_status` | none | A = flags (`GPU_ST_BUSY`, `GPU_ST_DONE`, `GPU_ST_ERROR`, the last two sticky until `CMD_RESET` or the next start); B = last status byte |

Entry-index privilege (`user_first`) is **not enforced here**: the driver is called only by trusted system code. The Screen Manager enforces it for applications.

### 4.9. Commands (`command()`, code in A)

Standard codes of BIOS 7.1 are supported: `CMD_RESET`, `CMD_GET_STATUS`, `CMD_GET_CAPS`, `CMD_SET_CONFIG` and `CMD_GET_CONFIG` (configuration: wait timeout and mode of completion, see below). Device-specific codes:

| Code | Name | Parameters | Action |
| --: | --- | --- | --- |
| 0x20 | `GPU_CMD_LOAD_FIRMWARE` | HL = `GpuFwDesc` | loads the image, validates the descriptor, makes the driver READY. Fails with `ERR_BUSY` while a packet runs |
| 0x21 | `GPU_CMD_SET_HOOK` | HL = handler, 0 = none | sets the completion hook (section 4.10) |
| 0x22 | `GPU_CMD_SET_WAIT_LIMIT` | DE = ticks | maximum time of one packet; exceeded means `ERR_TIMEOUT` and recovery (section 4.12) |
| 0x23 | `GPU_CMD_GET_STATS` | HL = buffer | packets started, packets failed, last status, longest run in ticks |

### 4.10. Completion notification

- **Top half (ISR, interrupts off, budget 200 T-states).** Reads the status, stores it, clears `busy`, posts the event to the kernel event queue.
- **Bottom half.** If a hook is set, the kernel calls it after the event is drained. The hook is a **resident** routine that runs with interrupts enabled, is not preempted, may call driver methods (`gpu_call`, `gpu_poll`), and **must not sleep**. In: A = status byte. If no hook is set, the event is delivered to the event owner as `EV_IRQ` with the source mask.

The hook is how the Screen Manager chains the next packet without a context switch.

### 4.11. Errors

| Code | When |
| --- | --- |
| `ERR_NO_DEVICE` | `detect` or `init` found no GPU |
| `ERR_WRONG_STATE` | firmware not loaded |
| `ERR_BUSY` | a packet is in flight |
| `ERR_BAD_PARAMETER` | packet or entry rejected (section 4.3) |
| `ERR_TIMEOUT` | `gpu_wait` or the run limit expired |
| `ERR_CONFIG` | firmware ABI mismatch, invalid descriptor |
| `ERR_HARDWARE` | the GPU reports a fault or does not halt after reset |

### 4.12. Recovery

On `ERR_TIMEOUT` the driver resets the GPU (`GPU_CMD_RESET`), reloads the current firmware and sets the state to READY. If the reload fails the state becomes PRESENT. The event for the lost packet carries the status `0x7F`. Packets that the caller still wants must be started again by the caller.

### 4.13. Budgets (targets)

| Operation | Budget |
| --- | --- |
| `gpu_start` (without payload copy) | <= 300 T-states |
| `gpu_call` with 16 bytes of payload | <= 700 T-states (includes the copy, about 330) |
| `gpu_poll`, `gpu_status` | <= 100 T-states |
| top half | <= 200 T-states |
| resident code and data | code <= 1 KB, data <= 300 bytes (packet buffer included) |

---

## 5. Display driver

### 5.1. Identity

| Item | Value |
| --- | --- |
| Name | `LX Display Driver` |
| Flags | `DRV_FLAG_STATIC \| DRV_FLAG_HAS_IRQ` |
| Dependencies | `MMU`, `PIC` |

### 5.2. Model

- The driver is the **only owner** of the CRTC, the video modes, the display buffers, the page flip, V-Blank and the hardware palette. No other module writes CRTC registers (architecture, decision 2).
- The driver owns the **display buffers**: the buffers that are shown and drawn. Their number and location are decided by the driver at `init()` and mode set. Other components obtain them as **Surfaces** (`surface_t`, architecture section 3.1) through the methods below and never choose banks themselves.
- **Back buffer** is the one being drawn. **Front buffer** is the one being shown. A **flip** exchanges them at the next V-Blank.
- A **frame counter** increments in the V-Blank top half.
- A **mode** is one of the nine `DISPLAY_MODE_*` ids of architecture section 3 (buffer classes of 16, 32 and 64 KB, 1 to 8 bits per pixel). The driver keeps the CRTC register values and the page addresses (including the text page) for every mode.
- The palette is **global** and has `2^bpp` entries in the current mode. Its sharing is a matter for the Screen Manager.

### 5.3. States

| State | Condition |
| --- | --- |
| ABSENT | the controller does not respond |
| PRESENT | it responds, no mode set |
| READY | mode set, buffers allocated, V-Blank interrupt enabled |

`init()` sets the default mode (a `DISPLAY_MODE_*` id from the BIOS configuration), allocates the buffers, clears them and enables the interrupt. `deinit()` disables the interrupt and releases the buffers.

### 5.4. Modes

The mode table (ids, sizes, bits per pixel, buffer classes) is defined in architecture section 3 and is not repeated here. `display_mode_info` returns one entry:

```c
struct DisplayModeInfo {      // 8 bytes
    u16 width;
    u16 height;
    u8  bpp;                  // 1, 2, 4 or 8
    u8  buffers;              // 2 = double buffering
    u8  flags;                // reserved
    u8  _r;
};
```

`display_set_mode` with an unknown id returns `ERR_NOT_SUPPORTED`. It programs the CRTC, reallocates the buffers and clears them, so the previous image is lost. It is allowed only when no frame is being drawn (the Screen Manager guarantees this). `CMD_GET_CAPS` returns the number of modes and the palette entry size.

### 5.5. Methods

Optional methods follow the five mandatory ones (BIOS 4.2). The table gives the method **index**; the slot offset is `index x DRV_SLOT_SIZE` (BIOS 6.4).

| Index | Method | In | Out and notes |
| --: | --- | --- | --- |
| 5 | `display_flip` | none | requests a flip at the next V-Blank. `ERR_BUSY` if one is already pending |
| 6 | `display_surface` | A = `DISPLAY_FRONT` (0) or `DISPLAY_BACK` (1), HL = buffer for a `surface_t` (10 bytes) | fills the Surface. `ERR_BUSY` for `BACK` while a flip is pending. Replaces `display_get_back` |
| 7 | `display_wait_vblank` | B = number of V-Blanks (0 = 1), DE = timeout in ticks (0 = default) | polling wait for boot and panic. The timeout is only a guard against a dead interrupt |
| 8 | `display_pal_set` | A = index, HL = value | writes one palette entry now. `ERR_BAD_PARAMETER` if A is not below `2^bpp` |
| 9 | `display_pal_load` | A = first index, C = count (0 = all `2^bpp` entries), HL = data (mapped) | writes entries now. Tearing is possible: callers who care call it right after a V-Blank |
| 10 | `display_status` | none | A = flags (`DISP_ST_FLIP_PENDING`, `DISP_ST_IN_VBLANK`), DE = frame counter |
| 11 | `display_mode_count` | none | B = number of modes |
| 12 | `display_mode_info` | A = mode id, HL = buffer for a `DisplayModeInfo` | `ERR_BAD_PARAMETER` for an unknown id |
| 13 | `display_set_mode` | A = mode id | see section 5.4. `ERR_NOT_SUPPORTED` for an unknown id, `ERR_BUSY` if a flip is pending |
| 14 | `display_get_mode` | none | B = current mode id |

The V-Blank top half does only two things: increments the counter and, if a flip is pending, writes the display page register and exchanges the front and back indexes.

> The method set and its contracts come from architecture section 5. The indices and the register conventions of the new methods (`display_surface`, `display_mode_*`, `display_set_mode`, `display_get_mode`) are assigned in this revision and need confirmation ([open-issues.md](open-issues.md), B1 and B3).

### 5.6. Commands

Standard: `CMD_RESET`, `CMD_GET_STATUS`, `CMD_GET_CAPS`. `CMD_SET_CONFIG` and `CMD_GET_CONFIG` are not used: the mode is set with `display_set_mode`. Device-specific:

| Code | Name | Action |
| --: | --- | --- |
| 0x20 | `DISP_CMD_BLANK` | turns the output off (the image is kept) |
| 0x21 | `DISP_CMD_UNBLANK` | turns the output on |
| 0x22 | `DISP_CMD_SET_HOOK` | HL = V-Blank hook, 0 = none. Same contract as the GPU hook (section 4.10); in: DE = frame counter |

### 5.7. Errors

`ERR_NO_DEVICE`, `ERR_WRONG_STATE` (no mode set), `ERR_BUSY` (flip pending), `ERR_NOT_SUPPORTED` (mode id), `ERR_NO_MEMORY` (no banks for the buffers), `ERR_BAD_PARAMETER` (palette index or count, mode id).

### 5.8. Budgets (targets)

| Operation | Budget |
| --- | --- |
| `display_flip`, `display_surface`, `display_status` | <= 100 T-states |
| `display_set_mode` | to be measured (CRTC programming, buffer clear) |
| `display_pal_load` of `2^bpp` entries | to be measured; it depends on the port timing |
| V-Blank top half | <= 200 T-states |

---

## 6. Dependencies and initialization order

```text
MMU -> PIC -> gpu -> display -> (Screen Manager)
```

`gpu` and `display` do not depend on each other. The kernel initializes both before the scheduler starts. During boot, before the scheduler, they run in polling mode (`gpu_wait`, `display_wait_vblank`). After the scheduler starts, the Screen Manager switches them to event mode by installing the hooks.

## 7. Interrupt contract

- A top half reads and acknowledges the hardware, updates the driver state and posts an event. It never calls other drivers, never touches memory contexts and never sleeps. Budget: 200 T-states.
- A bottom half is a hook. It runs after the kernel drains the event queue, with interrupts enabled and without preemption.
- **Requirement on the kernel:** a hook facility for interrupt sources (`kernel_irq_hook`: source number and handler), so that a hook is called without a context switch. Without it, the event goes to the task that owns `EV_IRQ`, and the Screen Manager must run as a task, with two extra context switches per GPU packet.

## 8. Compliance tests

1. `detect` with and without the GPU, and a repeated `init`.
2. A load-only packet and a run packet: the status byte round-trips for several values.
3. Rejected packets: odd length, crossing a 64 KB boundary, entry out of range, payload larger than `args_max`, overlap of the bootloader area.
4. `gpu_start` while busy returns `ERR_BUSY` and does not disturb the running packet.
5. Timeout and recovery: a program that never halts; the driver returns to READY.
6. A hook is called once per completion, with the status in A, and a hook that calls `gpu_call` works.
7. Display: a flip takes effect at V-Blank, exactly once; a second flip request while pending returns `ERR_BUSY`.
8. The frame counter is monotonic over a long run and wraps correctly.
9. A palette load of `2^bpp` entries (256 in the 8 bpp modes) with and without the V-Blank alignment.
10. Register preservation (IX, IY, alternate set) and the budgets of sections 4.13 and 5.8.
11. Display modes: `display_set_mode` for every mode id and for an unknown id; `display_surface` returns the right size, pitch and capability bits for each mode; a mode change clears the buffers.

## 9. Items for the hardware specification

1. Register map: `GPU_REG_*`, `DISP_REG_*`, status bits, bit 7 of the status byte.
2. Interrupt source numbers of the GPU and of V-Blank.
3. Program memory size, bootloader area, whether `load_addr` may be written inside it.
4. Addressing of a packet: bank and offset, behavior at the end of a bank, alignment.
5. Palette entry format and port; whether writes are safe outside V-Blank; whether the palette index wraps or needs a base per mode (architecture section 12, item 2).
6. The CRTC register values and page addresses of the nine modes (architecture section 3). Every buffer is at most 64 KB, so a buffer fits one bank; a taller mode would reopen the multi-bank layout question.
7. Default timeouts in ticks, the tick rate.