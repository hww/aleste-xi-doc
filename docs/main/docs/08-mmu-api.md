# LX BIOS: Driver Architecture Specification

| Version | Date       | Changes | Author |
|---------|------------|---------|--------|
| 1.3     | 2026-12-04 | Added terminology and defined resident/overlay driver code placement, page ownership, nested page-mapping preservation, VTable entry requirements, and supervisor-stack placement. Clarified the boundary between Memory Context management and temporary driver page mapping. | hww |
| 1.2     | 2026-11-05 | Converted to Markdown; merged duplicated sections; corrected the call-cost model, the state diagram and the hash example; fixed the `activate_driver` and AY shadow-register bugs; moved the audio example to MSX PSG ports; fixed command ranges, register preservation and nested context saving | hww |
| 1.1     | 2026-01-01 | Simplified API, added memory context, fixed states | hww |
| 1.0     | 2024-01-15 | Initial specification | hww |

> ****Units.**** Timings are in Z80 ****T-states**** (clock periods) and are nominal minimums: wait states inserted by the hardware add to them. Port addresses in examples are illustrative; the audio example uses the MSX PSG ports.

## Contents

0. [Terminology](#0-terminology)

1. [Purpose and scope](#1-purpose-and-scope)

2. [Design principles](#2-design-principles)

3. [Driver kinds](#3-driver-kinds)

4. [Driver interface](#4-driver-interface)

5. [Driver states](#5-driver-states)

6. [Polymorphism: slot activation](#6-polymorphism-slot-activation)

7. [Command interface](#7-command-interface)

8. [Memory contexts](#8-memory-contexts)

9. [Memory layout and driver code placement](#9-memory-layout-and-driver-code-placement)

10. [Dependencies](#10-dependencies)

11. [Performance budgets](#11-performance-budgets)

12. [Conventions: naming and files](#12-conventions-naming-and-files)

13. [Compliance and testing](#13-compliance-and-testing)

14. [Verification on hardware](#14-verification-on-hardware)

15. [Appendix A: polymorphic video driver](#appendix-a-polymorphic-video-driver)

16. [Appendix B: resident driver entry with temporary page mapping](#appendix-b-resident-driver-entry-with-temporary-page-mapping)

17. [Appendix C: audio driver skeleton (AY-3-8910)](#appendix-c-audio-driver-skeleton-ay-3-8910)

18. [Appendix D: C-Banks mapping recomendation](#appendix-d-c-banks-mapping-recomendation)

**---**

## 0. Terminology

The following terms are used consistently throughout this specification.

| Term | Definition | Size / scope | Notes |
|---|---|---:|---|
| Segment | A physical 16 KB memory unit that can be mapped into a Z80 page | 16 KB | Use `Segment` for the physical memory unit, not `Page`. |
| Page 0–3 | One of the four Z80 address windows: `0000h`, `4000h`, `8000h`, or `C000h` | 16 KB each | A Page is an address window; a Segment is the memory mapped into it. |
| Block | Four consecutive Segments aligned to a 64 KB boundary (`segment % 4 == 0`) | 64 KB | Allocation unit; contained within one S-Bank. |
| Physical Slot | A physical memory region selected by `addr[23:22]` in the 24-bit physical address | 4 MB | Distinct from a software Driver API Slot. |
| S-Bank A–D | An SDRAM address-interleaving selection identified by `BA[1:0] = addr[17:16]` | 64 KB interleaving unit | `sbank_of(segment) = (segment >> 2) & 3`; physical chip capacity is defined by the hardware specification. |
| Driver API Slot | A fixed, permanently mapped system-memory area containing the active jump-entry table for a polymorphic driver interface | 64 bytes | A software dispatch area; unrelated to a Physical Slot or a memory Page. |
| Resident code | Driver code that remains mapped and callable independently of temporary Page 1 mappings | Page 0 | Contains public driver entry points and any code required by interrupt-time dispatch. |
| Private code overlay | Driver implementation code that is mapped into Page 1 only while needed | Page 1 | Not directly callable through a VTable entry. |
| Memory Context | The complete memory configuration associated with an execution environment | Pages 0–3 | Managed by the Memory Context Manager. |
| Temporary page mapping | A scoped change to one or more pages made by a driver while executing an operation | Usually Page 1 and/or Page 2 | The driver saves the previous mapping and restores it before returning. |

The terms `Segment`, `Page`, `Block`, `Physical Slot`, `S-Bank`, and `Driver API Slot` describe different things and must not be interchanged. This specification uses `Segment` for the physical 16 KB unit and `Page` for the Z80 address window. The unqualified word `bank` is not used as a synonym for either term.

## 1. Purpose and scope

This document defines the architecture, interfaces and requirements for device drivers in the Aleste BIOS. It is the reference for driver authors and system integrators.

It covers the driver architecture, interfaces and calling conventions, data structures, driver states, and the memory-context mechanism. It does ****not**** cover hardware-specific details, memory maps or port addresses, which belong to separate hardware specifications.

## 2. Design principles

### 2.1 Speed through predictability

On an 8-bit machine abstraction costs clock cycles. This architecture therefore rejects runtime indirection models that trade cycles for theoretical flexibility, and works from the constraints of the Z80 and segmented memory:

- ****Every call matters.**** At 4 MHz and 50 Hz a frame is 20 ms, which is 80,000 T-states. Tens of T-states saved per operation decide whether graphics can be dynamic or only static.

- ****Memory is segmented.**** Remapping Pages is expensive, so it is done only when required and restored at the end of the operation.

- ****Simplicity enables speed.**** The fastest code is code that never runs.

Two techniques follow:

1. ****Polymorphism by copying jump instructions**** into a fixed slot, instead of calling through a pointer table.

2. ****Lazy Memory Context setup**** at execution-environment boundaries, using a fast identity check before programming the complete mapping.

### 2.2 Cost model

All figures are from the Z80 instruction timings (T-states).

| Operation                 | T-states | Where it appears                       |

|---------------------------|---------:|----------------------------------------|

| `CALL nn`                 | 17       | caller invokes a slot entry            |

| `JP nn`                   | 10       | the entry in the slot or VTable        |

| `RET`                     | 10       | driver returns                         |

| `JP (HL)`                 | 4        | indirect jump, address already in HL   |

| `LD HL,(nn)`              | 16       | loading a pointer for indirect call    |

| `LDIR`                    | 21 per byte, 16 for the last | activating a driver |

What this means in practice:

- A function is normally called with `CALL` and ends with `RET`. Called through a slot, the only extra cost is the `JP` in the slot: ****10 T-states****. A direct call costs `CALL` + `RET` = 27; a call through a slot costs `CALL` + `JP` + `RET` = 37.

- Calling through a pointer variable (`LD HL,(ptr)` + `JP (HL)`) costs 20 T-states and clobbers HL. The slot is twice as cheap and keeps every register free for arguments.

- Activating a driver copies its VTable once. Copying the 15-byte minimum VTable takes 14·21 + 16 = ****310 T-states**** (about 78 µs at 4 MHz). Copying a full 64-byte slot takes 63·21 + 16 = ****1339 T-states**** (about 335 µs).

- 1000 slot calls per frame spend 10,000 T-states (12.5% of the frame) on the `JP` overhead. Drivers with hot loops should expose a coarse operation (draw a line, fill a span) instead of being called per pixel.

### 2.3 The KISS rule

> It is better ****not**** to declare and implement a function, variable, constant or macro than to implement one without a clear, immediate purpose.

Before adding any element, ask: is it required by the hardware? Does it remove a proven bottleneck? Does it simplify the caller's API? Do not create abstraction layers "just in case", wrappers that only rename an existing call, or constants used only once.

## 3. Driver kinds

### 3.1 Singleton drivers

A singleton represents hardware that exists once and cannot be replaced: the MMU, the interrupt controller, the system timer. A singleton may still have private implementation code in a Page 1 overlay.

- The VTable is fixed at build time and never changes.

- Applications call methods directly through the driver's own labels, for example `call __mmu_switch_Segment`.

- The VTable is used by the system during boot (detection and initialization), not as a runtime polymorphism mechanism.

- Other drivers may depend on singletons.

### 3.2 Polymorphic drivers

A polymorphic driver gives several implementations one interface: video modes, filesystems (FAT12, TR-DOS), audio chips, console output.

- Applications ****always**** call the labels of the **polymorphic slot**, for example `call __video_draw_pixel`. They never know which implementation is active.

- Activation ****copies**** the chosen implementation's VTable into the slot (section 6). It is a copy, not a pointer assignment.

- All implementations of one interface share one VTable layout.

- A program written for one implementation therefore works with every other one.

### 3.3 Comparison

| Aspect              | Singleton                          | Polymorphic                              |
|---------------------|------------------------------------|------------------------------------------|
| Hardware            | one fixed device (MMU, CRTC)       | one interface, several implementations   |
| VTable in memory    | fixed                              | rewritten on each activation             |
| Called by the app   | through the driver's own labels    | through the slot labels                  |
| Switching           | not applicable                     | `CMD_SWITCH_DRIVER`                      |
| Call cost           | `CALL` + `JP` + `RET` = 37 T-states| 37 T-states, once activated              |

## 4. Driver interface

### 4.1 Mandatory methods

Every driver implements exactly five methods. They form the minimal VTable: ****5 × 3 = 15 bytes****.

| Offset | Method       | Purpose                                                                                                                                       |
|-------:|--------------|-----------------------------------------------------------------------------------------------------------------------------------------------|
| 0      | `detect()`   | Checks that the device is physically present with minimal hardware verification. No resource allocation. Safe to call at any time (hot-plug). |
| 3      | `init()`     | Software initialization: memory, data structures, initial configuration. Does not necessarily power the device on. Idempotent.               |
| 6      | `deinit()`   | Releases everything `init()` acquired. Handles partial initialization. Does not change the device's power state.                              |
| 9      | `get_info()` | Returns a pointer to the immutable `DriverInfo` block in HL.                                                                                  |
| 12     | `command()`  | Single entry for all control operations: power, mode, configuration, driver switching. A command code goes in A.                              |

A minimal driver needs nothing else. Everything is done through `init()` and the universal `command()`.

### 4.2 Optional methods and fast access

Passing commands in the accumulator is too slow for hot operations such as drawing a sprite or printing a character. A driver that needs speed adds ****optional methods****: extra `JP` entries at offsets 15, 18, … that enter the driver's resident public entry points. A resident entry point may call private implementation code through a temporary Page 1 mapping.

```asm

__driver_vtable:

__driver_detect:    jp detect_entry      ; offset 0    mandatory

__driver_init:      jp init_entry        ; offset 3    mandatory

__driver_deinit:    jp deinit_entry      ; offset 6    mandatory

__driver_get_info:  jp get_info_entry    ; offset 9    mandatory

__driver_command:   jp command_entry     ; offset 12   mandatory

__driver_method_1:  jp method_1_entry    ; offset 15   optional

__driver_method_2:  jp method_2_entry    ; offset 18   optional

; ... up to 16 optional methods

__driver_vtable_end:

```

- The VTable length is `5 + n` entries, where **n** is the number of optional methods.

- The ****slot is 64 bytes****, which holds 21 entries (5 mandatory + 16 optional). The size is chosen for alignment, so that addresses stay round and easy to remember. It is a capacity, not a cost: activation copies only `__driver_vtable_end - __driver_vtable` bytes.

- A simple driver (switch the mode, print text) copies 15 bytes. A complex driver copies more.

- Every entry that a driver does not implement points to the shared `_undefined_method` handler, which returns CF=1, A=`ERR_NOT_SUPPORTED`.

### 4.3 DriverInfo

```asm

DriverInfo:

    .name_ptr:      dw 0    ; pointer to ASCIIZ name

    .version_major: db 0

    .version_minor: db 0

    .flags:         dw 0    ; capability flags

    .device_id:     db 0    ; device type identifier

    .reserved:      db 0    ; alignment padding

```

Capability flags:

| Flag                    | Bit | Meaning                                  |
|-------------------------|----:|------------------------------------------|
| `DRV_FLAG_HOTPLUG`      | 0   | supports hot-plug detection              |
| `DRV_FLAG_POWER_CTRL`   | 1   | supports power-management commands       |
| `DRV_FLAG_HAS_IRQ`      | 2   | uses interrupt service routines          |
| `DRV_FLAG_POLYMORPHIC`  | 3   | several implementations available        |
| `DRV_FLAG_SEGMENTED_MEM`   | 4   | needs a non-default memory configuration            |
| `DRV_FLAG_STATIC`       | 5   | singleton: fixed VTable   |

> The prefix is `DRV_FLAG_` everywhere. Earlier drafts mixed `DRIVER_FLAG_*`, `DRV_FLAG_*` and `API_STATIC_BIT`.

### 4.4 Calling convention

Arguments and results are passed in registers as documented per method. The following rules apply to all methods.

- ****Result:**** success is CF=0 and A=0; failure is CF=1 and A=error code. Other registers may carry additional results.

- ****Register preservation:**** unless a method says otherwise, it may clobber AF, BC, DE and HL, and must preserve IX, IY and the alternate set (AF', BC', DE', HL').

```asm

    call __driver_method

    jr   c, .handle_error     ; one instruction to test the result

```

### 4.5 Error codes

| Code | Constant            | Meaning                          |
|-----:|---------------------|----------------------------------|
| 0x00 | `ERR_SUCCESS`       | completed successfully           |
| 0x01 | `ERR_NOT_SUPPORTED` | operation not supported          |
| 0x02 | `ERR_NO_DEVICE`     | target device not present        |
| 0x03 | `ERR_BAD_PARAMETER` | invalid parameter value          |
| 0x04 | `ERR_TIMEOUT`       | operation timed out              |
| 0x05 | `ERR_BUSY`          | device busy                      |
| 0x06 | `ERR_NO_MEMORY`     | insufficient memory              |
| 0x07 | `ERR_IO_ERROR`      | general I/O failure              |
| 0x08 | `ERR_WRONG_STATE`   | invalid in the current state     |
| 0x09 | `ERR_HARDWARE`      | hardware failure                 |
| 0x0A | `ERR_CONFIG`        | configuration error              |

## 5. Driver states

A driver is in exactly one of three states.

| State       | Meaning                                                                                             |
|-------------|------------------------------------------------------------------------------------------------------|
| ****ABSENT****  | Device not detected. The driver may be loaded but cannot confirm the hardware.                       |
| ****PRESENT**** | Device verified by `detect()`, software resources not allocated. Not operational.                    |
| ****READY****   | Fully initialized and operational. Power state (normal, suspended) is controlled by `command()`.     |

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

Methods valid in each state:

| State       | detect | init | deinit | command | get_info | Device methods |
|-------------|:------:|:----:|:------:|:-------:|:--------:|:--------------:|
| ****ABSENT****  | yes    | no   | no     | no      | yes      | no             |
| ****PRESENT**** | yes    | yes  | yes¹   | yes²    | yes      | no             |
| ****READY****   | yes³   | no   | yes    | yes     | yes      | yes            |

1. In PRESENT, `deinit()` is a successful no-op.

2. Only `POWER_ON`, `POWER_OFF` and `GET_STATUS`.

3. Hot-plug verification only; a successful `detect()` does not change the state.

> ****Fix in 1.2.**** Earlier drafts drew `PRESENT → ABSENT` on `deinit()`, but `deinit()` returns a driver to the post-`detect()` state, which is PRESENT. A driver leaves PRESENT for ABSENT when `detect()` fails.

## 6. Polymorphism: slot activation

### 6.1 Mechanism

Each polymorphic interface owns a ****slot****: a fixed block of RAM that holds a VTable of `JP` instructions. Activation:

1. The system validates the new VTable (length ≤ slot size, entries are `JP` opcodes).

2. If the current driver is READY, its driver state is retained as required and its `deinit()` is called.

3. The new VTable is copied into the slot with `LDIR`.

4. No complete Memory Context is applied merely because the active polymorphic implementation changes. Its resident public entry points manage any temporary Page 1 and/or Page 2 mappings required by their operations.

5. If the previous driver was READY, the system calls `init()` on the new one, so it ends up READY too. Otherwise the new driver starts in PRESENT or ABSENT as its `detect()` decides.

6. The system updates its internal references.

After step 3 the application's calls reach the new implementation through the resident entry points. The VTable dispatch overhead is paid on each call (Section 2.2); any temporary Page 1 or Page 2 mapping is an additional, operation-specific cost.

### 6.2 Reference implementation

```asm

; Activate a polymorphic driver.

; In:  HL = address of the new implementation's VTable

;      BC = its length in bytes (5 + n entries, times 3)

; Out: CF/A per section 4.4

__audio_activate_driver:

    ld   (current_driver), hl      ; remember the SOURCE (not the slot)

    ld   de, __audio_vtable        ; destination: the slot

    ldir

    xor  a                         ; CF=0, A=0

    ret

```

> ****Bug fixed in 1.2.**** The earlier template loaded `DE` with the slot address and then stored `DE` in `current_driver`, so `get_current_vtable` always returned the slot itself instead of the active implementation. The pointer to store is the **source** in HL.

### 6.3 Rules

- **The Driver API Slot is permanently mapped.** Callers must be able to reach it regardless of temporary Page 1 or Page 2 mappings.
- **Every VTable entry points to resident code.** A VTable entry must never point directly into a private code overlay in Page 1. The resident entry point may perform any required temporary page mapping before calling the private implementation.
- **The source VTable must be mapped while it is copied.** `CMD_SWITCH_DRIVER` must ensure that the source table is readable during the copy. The active Driver API Slot itself remains in permanently mapped system memory.
- **Interrupt safety.** If an interrupt handler can call through the slot (`DRV_FLAG_HAS_IRQ`), VTable activation must remain atomic with respect to that handler. The copy is protected as required by the interrupt architecture.
- **No universal context wrapper is implied.** A resident entry point is not required to switch the complete Memory Context merely because its implementation has private code. It performs only the temporary Page mappings needed by that operation and restores them before returning.

## 7. Command interface

`command()` takes a command code in A and command-specific parameters in other registers.

### 7.1 Standard commands

| Command            | Code | Parameters       | Description                  |
|--------------------|-----:|------------------|------------------------------|
| `CMD_POWER_ON`     | 0x01 | none             | enable device power          |
| `CMD_POWER_OFF`    | 0x02 | none             | disable device power         |
| `CMD_SUSPEND`      | 0x03 | none             | enter low-power suspend      |
| `CMD_RESUME`       | 0x04 | none             | resume from suspend          |
| `CMD_RESET`        | 0x05 | none             | hardware reset               |
| `CMD_GET_STATUS`   | 0x06 | none             | read device status           |
| `CMD_GET_CAPS`     | 0x07 | none             | read device capabilities     |
| `CMD_SET_CONFIG`   | 0x08 | HL = config_ptr  | apply configuration          |
| `CMD_GET_CONFIG`   | 0x09 | HL = buffer_ptr  | read configuration           |
| `CMD_SWITCH_DRIVER`| 0x10 | HL = vtable_ptr  | activate a new implementation|

### 7.2 Code ranges

| Range       | Use                                       |
|-------------|-------------------------------------------|
| 0x00–0x0F   | system commands, common to all drivers    |
| 0x10–0x1F   | driver-management commands                |
| 0x20–0xFF   | device-specific commands   |

### 7.3 Power-management sequence

```asm
    call __sd_detect          ; presence check
    jr   c, .no_device
    call __sd_init            ; software init
    jr   c, .init_failed

    ld   a, CMD_POWER_ON
    call __sd_command

    ld   hl, buffer           ; use the device
    ld   bc, sector_num
    call __sd_read_sector

    ld   a, CMD_SUSPEND       ; save power
    call __sd_command

    ; ... later
    ld   a, CMD_RESUME
    call __sd_command

    call __sd_deinit          ; clean shutdown
    ld   a, CMD_POWER_OFF
    call __sd_command
```

## 8. Memory contexts

### 8.1 Purpose and scope

A Memory Context describes the complete memory configuration associated with an execution environment. It is used when the system crosses an environment boundary, such as switching between the kernel and a user environment, or between distinct user environments.

`ensure_memory_context` is an environment-level operation. It compares the requested context with the currently recorded context. If they match, it returns without programming the hardware. If they differ, it configures the complete context, including the slot register and the Page mapper registers, and updates the current-context state.

**`ensure_memory_context` does not provide automatic save-and-restore semantics for nested driver calls.** It is not the mechanism for a driver to temporarily map its private code or data while calling another driver. Temporary driver mappings are specified in Section 9.

### 8.2 Structure

The current Memory Context descriptor is:

```asm
MemoryContext:
    .hash:       db 0    ; context identity/check value
    .slot_reg:   db 0    ; slot register value
    .page0_seg:  db 0    ; Segment mapped into Page 0
    .page1_seg:  db 0    ; Segment mapped into Page 1
    .page2_seg:  db 0    ; Segment mapped into Page 2
    .page3_seg:  db 0    ; Segment mapped into Page 3
    .flags:      db 0    ; context-specific flags
    .reserved:  db 0    ; reserved
```

The descriptor remains eight bytes in this specification. The exact identity/uniqueness scheme for registered context descriptors is not fixed by this revision. A short hash alone is not proof of equality unless its uniqueness is guaranteed; an implementation may use a registered configuration ID or verify the full descriptor on a hash match.

### 8.3 Lazy configuration

The Memory Context Manager uses a lazy check:

1. Compare the requested context identity with the identity recorded as current. The identity check must not allow a hash collision to be mistaken for configuration equality; use a collision-free registered ID or verify the descriptor when necessary.
2. If the identities are confirmed to match, do not touch the hardware registers.
3. If they differ, configure the complete environment mapping and update the current-context record.

The complete configuration operation is intentionally more expensive than a single-page mapping operation. Its purpose is to establish a known memory layout at an environment boundary, not to provide the cheapest possible temporary mapping for every driver call.

### 8.4 No implicit restoration

The caller that crosses an environment boundary is responsible for arranging the appropriate context on the next boundary transition. `ensure_memory_context` establishes the requested context; it does not by itself remember an arbitrary caller context and restore it when a driver method returns.

A driver must not rely on `ensure_memory_context` to restore Page 1 or Page 2 after a nested driver call. Use the scoped temporary mapping rules in Section 9 instead.

### 8.5 Context invalidation

If code changes the hardware mapping outside the Memory Context Manager, the manager's recorded current-context identity may no longer describe the actual hardware state. Such changes must be reported to or coordinated with the manager so that a later environment-level `ensure_memory_context` cannot incorrectly take its fast path.

The mechanism used to invalidate or reconcile the current-context record is implementation-defined. Direct, untracked writes to mapping registers are not permitted.

## 9. Memory layout and driver code placement

### 9.1 Four-page layout

The Z80 address space is divided into four 16 KB Pages. The intended driver architecture assigns them the following roles:

| Page | Address range | Primary role | Mapping policy |
|---|---|---|---|
| Page 0 | `0000h–3FFFh` | Interrupt vectors, kernel code, resident driver code and public driver entry points | Permanently mapped during normal operation |
| Page 1 | `4000h–7FFFh` | Private driver code overlays | May be temporarily mapped by a driver |
| Page 2 | `8000h–BFFFh` | Driver-selected data and shared working resources, such as samples, fonts, buffers, and memory-operation data | May be temporarily mapped by a driver |
| Page 3 | `C000h–FFFFh` | Driver parameters/state, VTables and supervisor stack | System mapping; the active supervisor stack must remain mapped |

Page 0 is the resident execution area. Page 1 and Page 2 are resources that a driver may use when needed. Page 3 contains system-resident data and the supervisor stack; its mapping must not be changed while that stack is active.

### 9.2 Resident and private driver code

A driver may consist of one or two code parts:

- **Resident part:** public entry points and any code that must remain callable regardless of temporary Page 1 mappings. This code resides in Page 0.
- **Private part:** internal implementation routines that may be placed in a Page 1 overlay. A driver is not required to have a private part; small drivers may keep all code resident.

The split is an optimization, not a requirement. Frequently used or timing-critical routines may remain resident. Less frequently used implementation code may be placed in a private overlay.

### 9.3 Public and private methods

Public methods are the stable entry points exposed to the kernel, other drivers, or callers through a polymorphic Driver API Slot. They must reside in resident code.

Private methods are internal routines belonging to the driver. They may reside in Page 1 and may be called only while the driver's required overlay is mapped. Private methods are not callable by another driver as an external interface. Cross-driver calls use the other driver's public resident interface.

A public method may be implemented entirely in resident code or may temporarily map its own private code and call a private implementation routine.

### 9.4 VTable placement and dispatch

The active Driver API Slot and the VTable entries it contains are resident and permanently reachable. Every VTable entry points to a resident public entry point in Page 0.

A VTable entry must never point directly to code in a Page 1 overlay. The overlay may be replaced by another driver's code, so such an entry would not be a stable callable address.

The resident entry point is responsible for any temporary mapping needed by its implementation. It must restore the previous mapping before returning to its caller. Drivers that have no private overlay, or whose operation does not need Page 1, incur no overlay-switching cost.

### 9.5 Temporary Page 1 and Page 2 mappings

Page 1 and Page 2 are independently useful resources. A driver may need neither, either one, or both:

- A driver using only resident code and resident data need not change either page.
- A driver using a private code overlay in Page 1 must save the previous Page 1 mapping, map its private code, and restore the previous Page 1 mapping before returning.
- A driver using temporary data in Page 2 must save the previous Page 2 mapping, map the required Segment, and restore the previous Page 2 mapping before returning.
- A driver using both pages must save and restore both mappings.

The driver is responsible for preserving every page mapping it changes. It must not save or restore pages that it does not change.

This rule is required for nested driver calls. If Driver A temporarily maps Page 1 and calls Driver B, Driver B saves the mapping it receives, performs its own mapping, and restores Driver A's mapping before returning. Driver A can then continue without having to guess what mapping remains active.

The save/restore operation must be properly nested (stack-disciplined), so recursive or nested calls cannot overwrite an outer call's saved mapping. The saved state should contain only the mapping values for the pages actually changed; saving all mapper registers for a one-page operation is unnecessary.

All hardware mapping changes must remain coordinated with the memory-management implementation. A temporary driver mapping must not leave the Memory Context Manager believing that an obsolete complete context is still physically active. The exact low-level helper/API for scoped page mapping is implementation-defined by this specification; `ensure_memory_context` is not a substitute for it.

### 9.6 Page 2 data ownership

Page 2 is not assigned permanently to one driver or one data type. Different drivers may map different Segments there for different operations—for example, audio sample data, font data, or a driver's larger working area.

A driver that changes Page 2 must restore the mapping it received before returning. Data ownership and lifetime remain the responsibility of the owning driver or subsystem. A driver may use Page 2 to access a data area larger than one 16 KB window, including data sets up to 64 KB, by changing the mapped Segment as required, subject to the same save/restore and ownership rules.

### 9.7 Page 3 and the supervisor stack

The supervisor stack resides in the system area mapped through Page 3. When an interrupt transfers execution from a user environment to supervisor execution, the system uses the supervisor stack in Page 3.

The active supervisor stack must never be unmapped or replaced. Any Memory Context used while supervisor code is running must preserve the Page 3 Segment containing that stack. Page 3 may also contain driver parameters, persistent driver state, and VTables, but their placement must not compromise the supervisor stack or the permanently reachable dispatch structures.

The stack used after an interrupt/privilege transition is the supervisor stack in Page 3. This specification does not introduce an additional, separate kernel stack.

### 9.8 Interrupt safety

Interrupt vectors, interrupt entry code, and any code that must execute before the supervisor mapping is established must be resident and reachable independently of Page 1 overlays.

An interrupt handler must not call private overlay code unless the interrupt architecture explicitly guarantees that the required overlay is mapped and protected for the entire handler. The default rule is that interrupt-time entry points and their immediately required code are resident.

The supervisor stack in Page 3 must remain mapped throughout interrupt handling. Nested interrupt behavior and stack depth are defined by the interrupt architecture, not by individual drivers.

### 9.9 Summary of placement rules

- Page 0 is the permanent resident code area.
- Page 1 is an optional private-code overlay.
- Page 2 is an optional, driver-selected data/workspace window.
- Page 3 contains system data and the supervisor stack; the active stack mapping is invariant.
- Public driver entry points and all VTable targets are resident.
- Private code may reside in Page 1, but VTable entries never point directly to it.
- A driver saves and restores only the Page 1 and/or Page 2 mappings that it changes.
- Nested driver calls restore the mapping that was active on entry.
- `ensure_memory_context` handles complete execution-environment configuration, not temporary driver-to-driver page switching.

## 10. Dependencies

A driver declares its dependencies as a null-terminated list of name strings, ended by an empty string:

```asm

DEPENDS_ON:

    db "MMU", 0     ; memory management unit

    db "PIC", 0     ; interrupt controller

    db 0            ; terminator

```

During initialization the system performs a topological analysis and ensures that all prerequisites are initialized first, that circular dependencies are detected and reported, and that a missing dependency blocks the driver's initialization with a clear error.

## 11. Performance budgets

| Operation              | Budget (T-states)                  |
|------------------------|------------------------------------|
| slot call overhead     | 10 (`JP`); full call 37            |
| `detect()`             | ≤ 1000                             |
| `command()`            | ≤ 2000                             |
| `init()` / `deinit()`  | no limit (one-time)                |
| context switch         | cached ≤ 50; uncached ≤ 250        |
| interrupt handler      | ≤ 200                              |

> Earlier drafts also stated "command execution ≤ 100 cycles for common operations", which contradicted the `command()` budget above. It is removed: a command's budget is the one in the table, and operations that must be faster belong in optional methods (section 4.2).

Memory (recommended): driver code ≤ 4096 bytes, driver data ≤ 1024 bytes, 8 bytes per `MemoryContext`, state ≤ 256 bytes.

## 12. Conventions: naming and files

### 12.1 Constant names

```

[DEVICE]_[TYPE]_[NAME]_[QUALIFIER]_[SUFFIX]

```

| Component   | Meaning           | Examples                              |
|-------------|-------------------|---------------------------------------|
| `DEVICE`    | hardware component| `MMU_`, `VIDEO_`, `AUDIO_`, `SYS_`    |
| `TYPE`      | kind of entity    | `PORT_` (I/O), `REG_` (MMIO), `CMD_`  |
| `NAME`      | element           | `CTRL`, `STATUS`, `DATA`, `MODE`      |
| `QUALIFIER` | modifier          | `SUPER`, `USER`, `NATIVE`, `ENABLE`   |
| `SUFFIX`    | value type        | `_BIT`, `_MASK`, `_SIZE`, `_BASE`     |

Examples: `MMU_PORT_CTRL_SUPER_BIT`, `VIDEO_CMD_SET_MODE`, `AUDIO_REG_VOLUME_A`.

### 12.2 Files and scope

The toolchain is z88dk (`z80asm`).

- ****One file, one device.**** A driver's VTable, data and code live in one `.asm` file.

- ****`.inc` files are for declarations only:**** `extern` declarations and numeric constants (`equ`). They must ****not**** contain `defc`, which causes redefinition errors when included twice.

- ****`.asm` files are for definitions:**** `defc` for linker symbols, plus the relevant `.inc` includes.

- ****C interface layer.**** A separate `.h` / `.c` pair marshals the C stack arguments into Z80 registers.

### 12.3 Directory layout

```
XiAlesteBIOS/
├── include/                 C headers
│   ├── bios/                BIOS subsystems (drivers.h, errors.h)
│   └── drivers/             public driver APIs (mmu.h, video.h)
├── inc/                     assembly headers
│   ├── bios/                drivers.inc (DRV_FLAG_*), errors.inc
│   ├── drivers/             extern labels (mmu.inc, video.inc)
│   └── hardware/            ports.inc, memory.inc
└── drivers/                 implementations
    ├── mmu/mmu.asm
    └── video/
        ├── video.asm        polymorphic slot
        └── video_mode0.asm  concrete implementation
```

### 12.4 Page-mapping macros

Port numbers belong to the hardware specification. The macros below show the intended use; the addresses are illustrative.

```asm
PORT_PAGE_0       equ 0xFC    ; window 0 (0000-3FFF)
PORT_PAGE_1       equ 0xFD    ; window 1 (4000-7FFF)
PORT_PAGE_2       equ 0xFE    ; window 2 (8000-BFFF)
PORT_PAGE_3       equ 0xFF    ; window 3 (C000-FFFF)
PORT_GLOBAL_CTRL  equ 0xF0    ; master control register


MACRO SWITCH_CODE_PAGE Segment   ; window 1, preserves other registers
    ld   a, Segment
    out  (PORT_PAGE_1), a
ENDM


MACRO SWITCH_DATA_PAGE Segment   ; window 2
    ld   a, Segment
    out  (PORT_PAGE_2), a
ENDM

```

## 13. Compliance and testing

All drivers must pass the Driver Compliance Test Suite, which validates API conformance and calling conventions, state-transition correctness, error-handling protocol, resource management (leak detection), performance budgets, and interoperability with system services.

Production drivers must also demonstrate 95%+ test coverage of all code paths, stress testing under resource exhaustion, fault-injection testing of error recovery, complete documentation of device-specific commands, and backward compatibility across minor versions.

## 14. Verification on hardware

The figures in this document are computed from the Z80 instruction timings. Before the budgets in section 10 are treated as guarantees, measure them on the target machine:

1. The cost of a slot call, with the wait states of the target's memory.

2. The fast and slow paths of the context switch (section 8.2).

3. The `LDIR` copy time of the VTables of real drivers.

**---**

## Appendix A: polymorphic video driver

Two implementations behind one slot. The application calls only `__video_*` labels.

```asm
; ---- video.asm: the polymorphic slot (64 bytes, in the system window) ----
    SECTION DRV_VTABLE
    ALIGN 64
__video_vtable:
__video_detect:     jp _undefined_method
__video_init:       jp _undefined_method
__video_deinit:     jp _undefined_method
__video_get_info:   jp _undefined_method
__video_command:    jp _undefined_method
__video_draw_pixel: jp _undefined_method
__video_draw_line:  jp _undefined_method
__video_vtable_end:


; ---- video_mono.asm: implementation 1 ----
__video_mono_vtable:
    jp mono_detect
    jp mono_init
    jp mono_deinit
    jp mono_get_info
    jp mono_command
    jp mono_draw_pixel
    jp mono_draw_line

; ---- video_color.asm: implementation 2 (same layout) ----

__video_color_vtable:
    jp color_detect
    jp color_init
    jp color_deinit
    jp color_get_info
    jp color_command
    jp color_draw_pixel
    jp color_draw_line

; ---- choosing an implementation ----

select_video:

    ld   a, (current_mode)
    cp   MODE_COLOR
    ld   hl, __video_color_vtable
    jr   z, .go
    ld   hl, __video_mono_vtable

.go:
    ld   a, CMD_SWITCH_DRIVER
    jp   __video_command           ; HL = new VTable

```

`ld hl, ...` does not change the flags, so the `jr z` still sees the result of `cp`. After the switch the application keeps calling `__video_draw_pixel` and the active mode decides what happens.

## Appendix B: resident driver entry with temporary page mapping

A VTable entry points to a resident entry point. If the implementation needs a private Page 1 overlay or temporary Page 2 data, the entry point saves and restores only the page mappings it changes.

The following is illustrative pseudocode. The actual mapping-register access and helper ABI are defined by the hardware and memory-manager specifications.

```asm
; Resident entry point in Page 0.
; Example: private implementation code is in Page 1.
; Save only Page 1, map the driver's overlay, call it, then restore Page 1.

sound_play_entry:
    ; Save current Page 1 mapping using the platform's page-mapping helper.
    ; Map the sound driver's private code Segment into Page 1.
    ; Call sound_play_impl while that Segment is mapped.
    ; Restore the Page 1 mapping that was active on entry.
    ; Preserve the method's documented result (including CF/A).
    ret
```

If an operation also uses Page 2, it saves and restores Page 2 as well. If it uses only resident code and does not change Page 1 or Page 2, no temporary mapping operation is required.

This entry point does not call `ensure_memory_context` merely to access its private implementation. `ensure_memory_context` is reserved for complete execution-environment configuration (Section 8).

## Appendix C: audio driver skeleton (AY-3-8910)

An excerpt that shows the structure; the remaining methods follow the same pattern. The VTable follows the standard order (section 4.2): the five mandatory methods first, then the audio-specific ones.

```asm
; ---- audio.asm: polymorphic slot ----
    SECTION DRV_VTABLE
    ALIGN 64
    PUBLIC __audio_vtable
__audio_vtable:
__audio_detect:      jp _undefined_method   ; 0   mandatory
__audio_init:        jp _undefined_method   ; 3   mandatory
__audio_deinit:      jp _undefined_method   ; 6   mandatory
__audio_get_info:    jp _undefined_method   ; 9   mandatory
__audio_command:     jp _undefined_method   ; 12  mandatory
__audio_play_note:   jp _undefined_method   ; 15
__audio_stop:        jp _undefined_method   ; 18
__audio_set_volume:  jp _undefined_method   ; 21

; ... noise, envelope, tone, register access, chord, beep

__audio_vtable_end:


    SECTION DRV_DATA

DEPENDS_ON:  db 0                            ; no dependencies

_audio_info:
    dw   @name
    db   1, 0                                ; version 1.0
    dw   DRV_FLAG_POLYMORPHIC
    db   0                                   ; device_id
    db   0                                   ; reserved
@name: db "AY-3-8910 Audio Driver", 0

    SECTION DRV_DATA

current_driver: dw 0
```

The example targets the AY-3-8910 as it is wired in MSX computers. The chip appears to the Z80 as three I/O ports: `A0h` latches the register number, `A1h` writes data, `A2h` reads data (the range `A0h`–`A3h` is decoded for the PSG). For other hardware, change the three constants.

```asm
defc AY_REGISTER_PORT = 0xA0    ; write: select register
defc AY_DATA_PORT     = 0xA1    ; write: value
defc AY_READ_PORT     = 0xA2    ; read:  value

```

The implementation keeps a shadow copy of the 16 chip registers, so reads never touch the hardware.

```asm
; Write a chip register and update its shadow copy.
; In:  A = register number (0-15), E = value
; Out: A clobbered; BC, DE, HL preserved

ay_write_reg:
    push bc
    push hl
    ld   c, a                    ; C = register number
    ld   b, 0
    ld   hl, _ay_shadow_regs
    add  hl, bc                  ; HL = &shadow[reg]
    ld   (hl), e                 ; update the shadow
    ld   a, c
    out  (AY_REGISTER_PORT), a   ; select the register
    ld   a, e
    out  (AY_DATA_PORT), a       ; write the value
    pop  hl
    pop  bc
    ret

; Silence every channel.

_audio_ay8910_stop_all:
    ld   a, AY_REG_ENABLE
    ld   e, 0x3F                 ; bits 0-2: tones off, bits 3-5: noise off
    call ay_write_reg
    ld   b, 3
    ld   c, AY_REG_VOLUME_A
.loop:
    ld   a, c
    ld   e, 0
    call ay_write_reg
    inc  c
    djnz .loop
    xor  a                       ; CF=0, A=0
    ret

```

## Appendix D: C-Banks mapping recomendation

![C-Banks Layout (Fixed)](gen/os_cbanks.svg)

- "Color indicates the physical SDRAM internal bank: BA[1:0] = PAGE[1:0] = addr[17:16]."
- "The MMIO range is decoded on the bus and never reaches the SDRAM. In legacy mode, I/O also goes to FF0000 + port. Everything else in slot 3 is free RAM, for example for GPU surfaces, MS2 samples or a future RAM disk."

![C-Banks Kernel Layout](gen/os_cbanks_kernel.svg)

---

> ****Bugs fixed in 1.2**** (they were in the earlier template):
> - The register-write helper added the **value** instead of the register number to the shadow base address, because `C` was reused. `ay_write_reg` takes both as explicit arguments.
> - The caller loaded a frequency into A and then called the select routine, which used A as the register number. Select and write are now one routine.
> - "Disable all tones" wrote 0x38, which turns the **noise** off and leaves the tones on. Writing 0x3F turns off both.
