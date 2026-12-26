# LX BIOS: Driver Architecture Specification

| Version | Date       | Changes                                                                                                                                                                                                           | Author |
|---------|------------|-------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------|--------|
| 1.3     | 2026-12-24 | Dual-environment slots: 5-byte slot entries (`JP` or `RST` overlay call), user-environment hook (`RST` trap with hardware address latch), slot tables at the top of memory, caller-memory primitives with an origin flag, reserved restart vectors, `INT_OFF`/`INT_ON` critical sections; cost model, activation and examples updated | hww    |
| 1.2     | 2026-11-05 | Converted to Markdown; merged duplicated sections; corrected the call-cost model, the state diagram and the hash example; fixed the `activate_driver` and AY shadow-register bugs; moved the audio example to MSX PSG ports; fixed command ranges, register preservation and nested context saving | hww    |
| 1.1     | 2026-01-01 | Simplified API, added memory context, fixed states                                                                                                                                                                | hww    |
| 1.0     | 2024-01-15 | Initial specification                                                                                                                                                                                             | hww    |

> **Units.** Timings are in Z80 **T-states** (clock periods) and are nominal minimums: wait states inserted by the hardware add to them. Port addresses in examples are illustrative; the audio example uses the MSX PSG ports.

> **Estimates.** Figures marked ≈ are estimates from counting instructions in the reference BIOS code (`ovl_call`, the user-hook entry and exit). They are not measurements; section 13 lists what to measure before they are treated as budgets.

## Contents

1. [Purpose and scope](#1-purpose-and-scope)
2. [Design principles](#2-design-principles)
3. [Driver kinds](#3-driver-kinds)
4. [Driver interface](#4-driver-interface)
5. [Driver states](#5-driver-states)
6. [Slots, hooks and polymorphism](#6-slots-hooks-and-polymorphism)
7. [Command interface](#7-command-interface)
8. [Memory contexts](#8-memory-contexts)
9. [Dependencies](#9-dependencies)
10. [Performance budgets](#10-performance-budgets)
11. [Conventions: naming and files](#11-conventions-naming-and-files)
12. [Compliance and testing](#12-compliance-and-testing)
13. [Verification on hardware](#13-verification-on-hardware)

- [Appendix A: polymorphic video driver](#appendix-a-polymorphic-video-driver)
- [Appendix B: memory context wrapper](#appendix-b-memory-context-wrapper)
- [Appendix C: audio driver skeleton (AY-3-8910)](#appendix-c-audio-driver-skeleton-ay-3-8910)
- [Appendix D: overlay-backed driver (palette)](#appendix-d-overlay-backed-driver-palette)

---

## 1. Purpose and scope

This document defines the architecture, interfaces and requirements for device drivers in the Aleste BIOS. It is the reference for driver authors and system integrators.

It covers the driver architecture, interfaces and calling conventions, data structures, driver states, the memory-context mechanism, the slot entry formats, and the two call paths into a driver (from the supervisor environment and from the user environment). It does **not** cover hardware-specific details, memory maps or port addresses, which belong to separate hardware specifications (for the MMU features this document relies on, see the MMU v4 port map).

## 2. Design principles

### 2.1 Speed through predictability

On an 8-bit machine abstraction costs clock cycles. This architecture therefore rejects runtime indirection models that trade cycles for theoretical flexibility, and works from the constraints of the Z80 and of banked memory:

- **Every call matters.** At 4 MHz and 50 Hz a frame is 20 ms, which is 80,000 T-states. Tens of T-states saved per operation decide whether graphics can be dynamic or only static.
- **Memory is banked.** Remapping banks is expensive, so it is done as rarely as possible and as fast as possible when unavoidable.
- **Simplicity enables speed.** The fastest code is code that never runs.

Three techniques follow:

1. **Polymorphism by copying slot entries** (a `JP` or an overlay-call descriptor) into a fixed slot, instead of calling through a pointer table.
2. **One slot address, two environments.** The same address is the real entry in the supervisor environment and a one-instruction hook in the user environment, so supervisor and user code call a driver in exactly the same way.
3. **Lazy memory-context switching**, validated by a cheap hash comparison.

### 2.2 Cost model

All figures are from the Z80 instruction timings (T-states).

| Operation                 | T-states | Where it appears                          |
|---------------------------|---------:|-------------------------------------------|
| `CALL nn`                 | 17       | caller invokes a slot entry               |
| `JP nn`                   | 10       | resident slot entry                       |
| `RST n`                   | 11       | overlay slot entry; user-environment hook |
| `RET`                     | 10       | method returns                            |
| `JP (HL)`                 | 4        | indirect jump, address already in HL      |
| `LD HL,(nn)`              | 16       | loading a pointer for indirect call       |
| `LDIR`                    | 21 per byte, 16 for the last | activating a driver   |

Call paths (the paths themselves are defined in section 6.5):

| Path                                  | Overhead before the method runs                    | Basis    |
|---------------------------------------|----------------------------------------------------|----------|
| resident slot, supervisor environment | 27 (`CALL` + `JP`); 37 with the method's `RET`     | exact    |
| overlay slot, supervisor environment  | 28 (`CALL` + `RST`) + the `ovl_call` round trip ≈ 700 | estimate |
| any slot, user environment            | ≈ 260 (hook entry and exit) + the cost of the slot entry itself | estimate |

What this means in practice:

- A function is normally called with `CALL` and ends with `RET`. Called through a resident slot, the only extra cost is the `JP` in the slot: **10 T-states**. A direct call costs `CALL` + `RET` = 27; a call through a slot costs `CALL` + `JP` + `RET` = 37.
- Calling through a pointer variable (`LD HL,(ptr)` + `JP (HL)`) costs 20 T-states and clobbers HL. The slot is twice as cheap and keeps every register free for arguments.
- An overlay entry replaces the former `JP` plus a resident stub (`CALL ovl_call` with an inline descriptor: 10 bytes per method) with one 5-byte entry. That is 5 bytes less per method and 16 T-states less before `ovl_call` starts (`CALL` 17 + `RST` 11 = 28, against `CALL` 17 + `JP` 10 + `CALL` 17 = 44). The round trip through `ovl_call` itself dominates the cost.
- Activating a driver copies its slot entries once. Copying the 25-byte minimum VTable takes 24·21 + 16 = **520 T-states** (about 130 µs at 4 MHz). Copying a full 128-byte slot takes 127·21 + 16 = **2683 T-states** (about 670 µs).
- 1000 resident slot calls per frame spend 10,000 T-states (12.5% of the frame) on the `JP` overhead. A user-environment call to an overlay method costs on the order of 1,000 T-states, so a frame affords only dozens of them. Drivers with hot loops should expose a coarse operation (draw a line, fill a span) instead of being called per pixel.

### 2.3 The KISS rule

> It is better **not** to declare and implement a function, variable, constant or macro than to implement one without a clear, immediate purpose.

Before adding any element, ask: is it required by the hardware? Does it remove a proven bottleneck? Does it simplify the caller's API? Do not create abstraction layers "just in case", wrappers that only rename an existing call, or constants used only once.

## 3. Driver kinds

### 3.1 Singleton drivers

A singleton represents hardware that exists once and cannot be replaced: the MMU, the interrupt controller, the system timer.

- The slot entries are fixed at build time and never change.
- Code in the supervisor environment calls methods directly through the driver's own labels, for example `call __mmu_switch_bank`.
- A singleton method that user-environment programs need is listed in a slot table like any other (static content, section 6.4), and user programs call it through that slot.
- The VTable is used by the system during boot (detection and initialization), not as a runtime polymorphism mechanism.
- Other drivers may depend on singletons.

### 3.2 Polymorphic drivers

A polymorphic driver gives several implementations one interface: video modes, filesystems (FAT12, TR-DOS), audio chips, console output.

- Applications **always** call the labels of the *polymorphic slot*, for example `call __video_draw_pixel`, from either environment. They never know which implementation is active.
- Activation **copies** the chosen implementation's slot entries into the slot (section 6). It is a copy, not a pointer assignment.
- All implementations of one interface share one layout: the same method order and the same argument and pointer conventions. The user-environment image of the slot is fixed per interface and does not change on activation.
- A program written for one implementation therefore works with every other one.

### 3.3 Comparison

| Aspect              | Singleton                                      | Polymorphic                              |
|---------------------|------------------------------------------------|------------------------------------------|
| Hardware            | one fixed device (MMU, CRTC)                   | one interface, several implementations   |
| Slot entries        | fixed                                          | rewritten on each activation             |
| Called by the app   | driver's own labels (supervisor); slot (user)  | through the slot labels                  |
| Switching           | not applicable                                 | `CMD_SWITCH_DRIVER`                      |
| Call cost           | resident entry: `CALL` + `JP` + `RET` = 37 T-states; overlay and user paths: section 2.2 | same |

## 4. Driver interface

### 4.1 Mandatory methods

Every driver implements exactly five methods. They form the minimal VTable: **5 × `DRV_SLOT_SIZE` = 25 bytes** (`DRV_SLOT_SIZE` is 5, section 6.4).

| Offset | Method       | Purpose                                                                                                                                       |
|-------:|--------------|-----------------------------------------------------------------------------------------------------------------------------------------------|
| 0      | `detect()`   | Checks that the device is physically present with minimal hardware verification. No resource allocation. Safe to call at any time (hot-plug). |
| 5      | `init()`     | Software initialization: memory, data structures, initial configuration. Does not necessarily power the device on. Idempotent.                |
| 10     | `deinit()`   | Releases everything `init()` acquired. Handles partial initialization. Does not change the device's power state.                              |
| 15     | `get_info()` | Returns a pointer to the immutable `DriverInfo` block in HL. Supervisor environment only: the block lives in driver data.                    |
| 20     | `command()`  | Single entry for all control operations: power, mode, configuration, driver switching. A command code goes in A.                              |

A minimal driver needs nothing else. Everything is done through `init()` and the universal `command()`.

Methods 0–3 are not exported to the user environment. `command()` and every optional method are (section 6.4).

### 4.2 Optional methods and fast access

Passing commands in the accumulator is too slow for hot operations such as drawing a sprite or printing a character. A driver that needs speed adds **optional methods**: extra slot entries at offsets 25, 30, … that enter the driver's internals directly.

```asm
__driver_vtable:
__driver_detect:    DRV_SLOT_JP  detect_impl      ; offset 0    mandatory
__driver_init:      DRV_SLOT_JP  init_impl        ; offset 5    mandatory
__driver_deinit:    DRV_SLOT_JP  deinit_impl      ; offset 10   mandatory
__driver_get_info:  DRV_SLOT_JP  get_info_impl    ; offset 15   mandatory
__driver_command:   DRV_SLOT_JP  command_impl     ; offset 20   mandatory
__driver_method_1:  DRV_SLOT_OVL OVL_ID_X, method_1_impl   ; offset 25   optional, code in an overlay
__driver_method_2:  DRV_SLOT_JP  method_2_impl    ; offset 30   optional, resident
; ... up to 16 optional methods
__driver_vtable_end:
```

- The VTable length is `(5 + n) × DRV_SLOT_SIZE` bytes, where *n* is the number of optional methods. Offsets are always `DRV_SLOT_SIZE × index`; never hard-code 3 or 5.
- The **slot capacity is 128 bytes**, which holds 25 entries; with the limit of 16 optional methods a VTable needs at most 21 entries (105 bytes). The size is chosen for alignment, so that addresses stay round and easy to remember. It is a capacity, not a cost: activation copies only `__driver_vtable_end - __driver_vtable` bytes.
- A simple driver (switch the mode, print text) copies 25 bytes. A complex driver copies more.
- Every entry that a driver does not implement is `DRV_SLOT_JP _undefined_method`; the shared handler returns CF=1, A=`ERR_NOT_SUPPORTED`.

### 4.3 DriverInfo

```asm
DriverInfo:
    .name_ptr:      dw 0    ; pointer to ASCIIZ name
    .version_major: db 0
    .version_minor: db 0
    .flags:         dw 0    ; capability flags
    .device_id:     db 0    ; device type identifier
    .reserved:      db 0    ; alignment padding
```

Capability flags:

| Flag                    | Bit | Meaning                                  |
|-------------------------|----:|------------------------------------------|
| `DRV_FLAG_HOTPLUG`      | 0   | supports hot-plug detection              |
| `DRV_FLAG_POWER_CTRL`   | 1   | supports power-management commands       |
| `DRV_FLAG_HAS_IRQ`      | 2   | uses interrupt service routines          |
| `DRV_FLAG_POLYMORPHIC`  | 3   | several implementations available        |
| `DRV_FLAG_BANKED_MEM`   | 4   | needs a banked memory context            |
| `DRV_FLAG_STATIC`       | 5   | singleton: fixed VTable   |

> The prefix is `DRV_FLAG_` everywhere. Earlier drafts mixed `DRIVER_FLAG_*`, `DRV_FLAG_*` and `API_STATIC_BIT`.

### 4.4 Calling convention

Arguments and results are passed in registers as documented per method. The following rules apply to all methods.

- **Result:** success is CF=0 and A=0; failure is CF=1 and A=error code. Other registers may carry additional results.
- **Register preservation:** unless a method says otherwise, it may clobber AF, BC, DE and HL, and must preserve IX, IY and the alternate set (AF', BC', DE', HL').
- **Environment transparency.** A method cannot tell whether it was called from the supervisor environment or through the user hook (section 6.5), and must not try. Every register the method receives is the caller's, and every register it returns goes back to the caller, also through the hook.
- **Pointers.** A method never dereferences a pointer argument directly; it moves the data with the caller-memory primitives of section 6.6.

```asm
    call __driver_method
    jr   c, .handle_error     ; one instruction to test the result
```

### 4.5 Error codes

| Code | Constant            | Meaning                          |
|-----:|---------------------|----------------------------------|
| 0x00 | `ERR_SUCCESS`       | completed successfully           |
| 0x01 | `ERR_NOT_SUPPORTED` | operation not supported          |
| 0x02 | `ERR_NO_DEVICE`     | target device not present        |
| 0x03 | `ERR_BAD_PARAMETER` | invalid parameter value          |
| 0x04 | `ERR_TIMEOUT`       | operation timed out              |
| 0x05 | `ERR_BUSY`          | device busy                      |
| 0x06 | `ERR_NO_MEMORY`     | insufficient memory              |
| 0x07 | `ERR_IO_ERROR`      | general I/O failure              |
| 0x08 | `ERR_WRONG_STATE`   | invalid in the current state     |
| 0x09 | `ERR_HARDWARE`      | hardware failure                 |
| 0x0A | `ERR_CONFIG`        | configuration error              |

## 5. Driver states

A driver is in exactly one of three states.

| State       | Meaning                                                                                              |
|-------------|------------------------------------------------------------------------------------------------------|
| **ABSENT**  | Device not detected. The driver may be loaded but cannot confirm the hardware.                       |
| **PRESENT** | Device verified by `detect()`, software resources not allocated. Not operational.                    |
| **READY**   | Fully initialized and operational. Power state (normal, suspended) is controlled by `command()`.     |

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

| State       | detect | init | deinit | command | get_info | Device methods |
|-------------|:------:|:----:|:------:|:-------:|:--------:|:--------------:|
| **ABSENT**  | yes    | no   | no     | no      | yes      | no             |
| **PRESENT** | yes    | yes  | yes¹   | yes²    | yes      | no             |
| **READY**   | yes³   | no   | yes    | yes     | yes      | yes            |

1. In PRESENT, `deinit()` is a successful no-op.
2. Only `POWER_ON`, `POWER_OFF` and `GET_STATUS`.
3. Hot-plug verification only; a successful `detect()` does not change the state.

> **Fix in 1.2.** Earlier drafts drew `PRESENT → ABSENT` on `deinit()`, but `deinit()` returns a driver to the post-`detect()` state, which is PRESENT. A driver leaves PRESENT for ABSENT when `detect()` fails.

## 6. Slots, hooks and polymorphism

### 6.1 Mechanism

Each interface owns a **slot**: a fixed block of memory at the top of the address space (section 6.7) that holds an array of 5-byte **slot entries** (section 6.4). Polymorphic activation replaces the entries:

1. The system validates the new images (length ≤ slot capacity, a multiple of `DRV_SLOT_SIZE`, every entry starts with `JP` or `RST RST_OVL`).
2. If the current driver is READY, its context is saved and its `deinit()` is called.
3. The new images are copied into the slot with `LDIR`, inside a critical section.
4. The new driver's memory context is applied.
5. If the previous driver was READY, the system calls `init()` on the new one, so it ends up READY too. Otherwise the new driver starts in PRESENT or ABSENT as its `detect()` decides.
6. The system updates its internal references.

After step 3 the application's calls reach the new implementation with no further cost. Only the supervisor image of the slot is rewritten; the user-environment image of the same slot never changes (section 6.4). Activation is the only place where polymorphism costs anything (section 2.2).

### 6.2 Reference implementation

```asm
; Activate a polymorphic driver.
; In:  HL = address of the new implementation's slot images
;      BC = their length in bytes ((5 + n) * DRV_SLOT_SIZE)
; Out: CF/A per section 4.4
__audio_activate_driver:
    CRIT_ENTER                     ; hardware INT_OFF: the caller's IFF is not touched
    ld   (current_driver), hl      ; remember the SOURCE (not the slot)
    ld   de, __audio_vtable        ; destination: the slot
    ldir
    CRIT_EXIT                      ; hardware INT_ON
    xor  a                         ; CF=0, A=0
    ret
```

> **Bug fixed in 1.2.** The earlier template loaded `DE` with the slot address and then stored `DE` in `current_driver`, so `get_current_vtable` always returned the slot itself instead of the active implementation. The pointer to store is the *source* in HL.

### 6.3 Rules

- **The slot lives in memory that is never remapped** (the system window), at the top of the address space, at the same address in both environments (section 6.7).
- **The source images must be mapped while they are copied.** `CMD_SWITCH_DRIVER` maps the source's bank first if the source is banked.
- **Critical section.** The copy is always wrapped in `CRIT_ENTER` / `CRIT_EXIT` (the hardware `INT_OFF` / `INT_ON` depth counters), not in `di` / `ei`, so the caller's interrupt state is preserved. The worst case is about 2.7k T-states (a full slot, section 2.2).
- **Entries are absolute.** A slot entry contains only a `JP` or an overlay descriptor, never a relative jump, so an image can be copied to any slot of the same interface.
- **No method is called from interrupt context.** Interrupt handlers must not call any slot: `ovl_call`, the origin flag and the caller-memory primitives keep global state and are not reentrant. The only driver code that runs in interrupt context is the driver's own interrupt handler (`DRV_FLAG_HAS_IRQ`). It can interrupt a method at any instruction, so the handler saves and restores every register and every piece of hardware state it touches (`MMIO_PAGE` included), and a method changes any state it shares with the handler inside a critical section.
- **Banked drivers.** Code in a bank other than the one mapped at call time is reached through an overlay entry (section 6.4). The context wrappers of Appendix B remain valid for drivers that need a particular bank configuration through section 8.

### 6.4 Slot entry formats

Every slot entry is `DRV_SLOT_SIZE` = 5 bytes. The same address has two images, one for each environment.

**Supervisor image** (what `CALL slot` executes in the supervisor environment):

| Kind       | Bytes             | Macro                         | Meaning                                  |
|------------|-------------------|-------------------------------|------------------------------------------|
| resident   | `C3 lo hi 00 00`  | `DRV_SLOT_JP impl`            | `JP impl`, two padding bytes             |
| overlay    | `EF id 00 lo hi`  | `DRV_SLOT_OVL id, fn`         | `RST RST_OVL`, overlay id, a reserved byte (must be 0), function address |
| undefined  | as resident       | `DRV_SLOT_JP _undefined_method` | returns `ERR_NOT_SUPPORTED`            |

**User image** (what the user environment sees at the same address):

| Kind          | Bytes             | Meaning                                                   |
|---------------|-------------------|-----------------------------------------------------------|
| exported      | `E7 C9 00 00 00`  | `RST RST_USER_HOOK`, `RET`, padding                       |
| not exported  | `37 3E 01 C9 00`  | `SCF`, `LD A,ERR_NOT_SUPPORTED`, `RET`: fails without leaving the user environment |

The opcode values follow from the vector constants (`E7` = `RST 20h`, `EF` = `RST 28h`); drivers always use the macros and never the numbers.

The user image is a **build-time constant**. `mkrom` generates it from the interface table that also defines the slot addresses (section 6.7). For each interface, entries 0–3 get the not-exported image, entries 4 to *N* − 1 (*N* is the number of methods the interface declares) get the exported image, and the rest of the 128 bytes gets the not-exported image again. The loader copies the image to the top of a user environment when the environment is created (about 2.7k T-states per interface). Drivers never create or modify hooks.

Because the image depends only on the interface, activating another implementation never touches it, and a driver for an interface that already exists is visible to every running program. A new *interface* appears only in environments created after it was added to the interface table.

An entry is also a valid function pointer: a program can pass the address of a slot entry to code that calls it indirectly.

### 6.5 Call paths

**Supervisor environment** (the kernel, drivers, LX-DOS and the programs it runs):

```
CALL slot ─┬─ resident entry: JP impl ... RET
           └─ overlay entry:  RST RST_OVL → ovl_call → method in the overlay → RET
```

`ovl_call` reads the descriptor that follows the `RST`, maps the overlay into the window its section is linked for (`OVL_<NAME>_P<n>`), remembers the caller's bank of that window (the primitives of section 6.6 need it), calls the function, puts the caller's bank back and returns the registers as the method left them. It does not touch the caller's registers or memory otherwise. Calls from one overlay into another nest.

**User environment:**

```
CALL slot → RST RST_USER_HOOK
          → the hardware enters the supervisor environment and latches the address of the RST (the slot address)
          → the BIOS hook handler switches to the BIOS stack and performs CALL slot in the supervisor environment
          → the supervisor image runs as above
          → the handler returns to the user environment at slot + 1, where RET returns to the caller
```

The method therefore runs exactly as if the supervisor environment had called it. The hook relies on three MMU features defined in the hardware specification: the `RST` fetch trap, the read-only latch of the `RST` address, and the `INT_OFF` / `INT_ON` depth counters.

Consequences for driver authors:

- **One code path.** There is no separate "user version" of a method (section 4.4).
- **Origin.** The hook sets a global origin flag to `USER` for the duration of the call; the caller-memory primitives (section 6.6) use it to find the caller's data.
- **Exported methods are decided by position** (section 6.4), not by the driver. Anything that must stay supervisor-only has to be one of methods 0–3.
- **Stack.** From the user environment a method runs on the BIOS stack, which is small (128 bytes at the time of writing) and shared with the hook frames and `ovl_call`. A method documents its maximum stack use; recommended ≤ 32 bytes.
- **Interrupts.** The hook releases interrupts after it has switched stacks, so a method is interruptible unless it uses a critical section.
- **Driver data is invisible to the user environment.** Results go back in registers or through the buffers of section 6.6, never as pointers into driver data.

### 6.6 Access to the caller's memory

**One flow of control.** Driver methods are called from one flow of control at a time and never from an interrupt handler (section 6.3). A method is called either from the supervisor environment or from the user environment, and the BIOS records which in a global, the **origin** (`SUPERVISOR` or `USER`). The user hook sets it to `USER` on entry and restores it on exit; otherwise it is `SUPERVISOR`.

Memory the caller points to may be hidden while a method runs: an overlay occupies a window of the supervisor map, and user memory is not mapped at all. A method therefore never dereferences a pointer argument directly. It says what it wants (a block, a length, a direction) and the BIOS moves the data according to the origin:

| Primitive         | In                                                  | Effect                                                   |
|-------------------|-----------------------------------------------------|----------------------------------------------------------|
| `drv_from_caller` | HL = caller address, DE = own buffer, BC = length   | copies BC bytes from the caller's memory into the buffer |
| `drv_to_caller`   | HL = own buffer, DE = caller address, BC = length   | copies BC bytes from the buffer into the caller's memory |

Rules:

- **Result.** CF=0 on success; BC = 0 succeeds and does nothing. CF=1 and A=`ERR_BAD_PARAMETER` if the range cannot be accessed. On return HL and DE are advanced and BC is 0, as after `LDIR`, so a method can process a large buffer in pieces.
- **Implementation contract.** The primitives are resident BIOS code (`EXTERN`, like `ovl_call`) and can be called from resident and overlay code. They accept any length and ranges that cross page boundaries. They never use the window that the running overlay occupies, and every bank they change is restored before they return. For the `SUPERVISOR` origin they also see the caller's memory that the running overlay hides (the caller's bank of that window). They preserve every register except AF, BC, DE and HL.
- **The method's own buffer must be visible** while a primitive runs: resident data, or memory in a window the method keeps mapped.
- **The origin is inherited.** A method that forwards the caller's pointer to another driver uses a plain `CALL`. A method that passes a pointer of its own uses `DRV_CALL_LOCAL slot`, which sets the origin to `SUPERVISOR` for the call and restores it afterwards (a BIOS service, about 100 T-states, estimate). Without it the callee would read the pointer as a user address.
- **DMA.** A method that hands a caller buffer to DMA uses `__dma_phys`, which takes the caller's page-1 bank (`ovl_p1_caller`) into account. Extending it to user-origin addresses is a BIOS task.
- **Cost.** A primitive costs the `LDIR` (21 T-states per byte) plus a fixed overhead, which is larger for the `USER` origin because a page is switched in and out. Move data in large pieces, not byte by byte (section 13 asks to measure it).
- **Commands** with buffers (`CMD_SET_CONFIG`, `CMD_GET_CONFIG`) work from the user environment the same way: the command code tells the driver the direction and the size.

### 6.7 Memory placement

- **Slot tables sit at the top of the address space**, in the system window, at fixed addresses that are the same in both environments. Base addresses and the number of interfaces are defined in the memory map; the capacity of one slot is 128 bytes (section 4.2).
- **Driver data and code go below the slot tables.** The user environment contains only the slot tables, never driver data.
- **The addresses are ABI.** They never change; new methods are appended after the existing ones and the reserved room of the slot is used up from the end.
- **In the user environment the slot area is reserved.** The user stack starts below it, and a user program places no code or data there.
- **Linking.** `DRV_VTABLE` is linked at the fixed slot address by `mkrom`; there is no `ALIGN` for it. `DRV_DATA` and `DRV_CODE` are linked below.

### 6.8 Reserved restart vectors

| Vector  | Constant         | Use                                                                    |
|---------|------------------|------------------------------------------------------------------------|
| `0020h` | `RST_USER_HOOK`  | user-environment hook: hardware trap (section 6.5)                     |
| `0028h` | `RST_OVL`        | overlay entry in the supervisor environment; the vector holds `JP ovl_call` |
| `0008h`, `0010h`, `0018h`, `0030h` | — | not used by the BIOS; free for guest software |
| `0038h` | —                | interrupt                                                              |

Drivers must not use `RST 20h` or `RST 28h` for anything else. The loader provides the code at both vectors in every page-0 bank that can be visible in window 0 of the supervisor map. The constants are defined once, in `drivers.inc`.

## 7. Command interface

`command()` takes a command code in A and command-specific parameters in other registers.

### 7.1 Standard commands

| Command            | Code | Parameters       | Description                  |
|--------------------|-----:|------------------|------------------------------|
| `CMD_POWER_ON`     | 0x01 | none             | enable device power          |
| `CMD_POWER_OFF`    | 0x02 | none             | disable device power         |
| `CMD_SUSPEND`      | 0x03 | none             | enter low-power suspend      |
| `CMD_RESUME`       | 0x04 | none             | resume from suspend          |
| `CMD_RESET`        | 0x05 | none             | hardware reset               |
| `CMD_GET_STATUS`   | 0x06 | none             | read device status           |
| `CMD_GET_CAPS`     | 0x07 | none             | read device capabilities     |
| `CMD_SET_CONFIG`   | 0x08 | HL = config_ptr  | apply configuration          |
| `CMD_GET_CONFIG`   | 0x09 | HL = buffer_ptr  | read configuration           |
| `CMD_SWITCH_DRIVER`| 0x10 | HL = vtable_ptr  | activate a new implementation|

Commands that pass buffers move the data with the caller-memory primitives (section 6.6). `CMD_SWITCH_DRIVER` is meaningful only in the supervisor environment: its pointer refers to driver images, not to caller data.

### 7.2 Code ranges

| Range       | Use                                       |
|-------------|-------------------------------------------|
| 0x00–0x0F   | system commands, common to all drivers    |
| 0x10–0x1F   | driver-management commands                |
| 0x20–0xFF   | device-specific commands   |

### 7.3 Power-management sequence

```asm
    call __sd_detect          ; presence check
    jr   c, .no_device
    call __sd_init            ; software init
    jr   c, .init_failed

    ld   a, CMD_POWER_ON
    call __sd_command

    ld   hl, buffer           ; use the device
    ld   bc, sector_num
    call __sd_read_sector

    ld   a, CMD_SUSPEND       ; save power
    call __sd_command
    ; ... later
    ld   a, CMD_RESUME
    call __sd_command

    call __sd_deinit          ; clean shutdown
    ld   a, CMD_POWER_OFF
    call __sd_command
```

## 8. Memory contexts

### 8.1 Structure

A driver that needs a particular bank configuration defines an 8-byte `MemoryContext`:

```asm
MemoryContext:
    .hash:      db 0    ; hash of the bank configuration
    .slot_reg:  db 0    ; slot register value
    .bank_w0:   db 0    ; window 0 bank
    .bank_w1:   db 0    ; window 1 bank
    .bank_w2:   db 0    ; window 2 bank
    .bank_w3:   db 0    ; window 3 bank
    .flags:     db 0    ; context-specific flags
    .reserved:  db 0    ; padding
```

The hash covers every configuration byte:

```
hash = slot_reg ^ bank_w0 ^ bank_w1 ^ bank_w2 ^ bank_w3 ^ flags
```

Example: slot 1, banks 0x10, 0x20, 0x35 and 0x01, flags 0:

```
0x01 ^ 0x10 ^ 0x20 ^ 0x35 ^ 0x01 ^ 0x00 = 0x05
```

> **Fix in 1.2.** The earlier example gave the hash as 0xA5, but those values XOR to 0x00.

### 8.2 Switching protocol

Before driver code runs, the system makes sure the right context is active. The system keeps a pointer to the current context and its hash.

1. **Fast path.** Compare the hash of the current context with the driver's. If equal, continue immediately. This costs about 48 T-states including the `CALL` (`CALL` 17 + `LD A,(nn)` 13 + `CP (HL)` 7 + `RET Z` 11).
2. **Slow path.** Push the pointer to the current context on the stack, apply the driver's configuration (writes to the bank ports), update the current-context pointer and hash. This costs roughly 230 T-states: five port writes at about 24 T-states each, plus the cache update.
3. **Restore.** Pop the saved pointer and re-apply that context if its hash differs.

Saving on the stack makes nested driver calls safe: a video driver that calls the MMU driver does not overwrite its own saved context.

`ensure_memory_context` and `restore_previous_context` **preserve all registers, including AF**, so a driver's error result (CF, A) survives the restore.

### 8.3 Context cache

The cache holds four contexts of the same 8-byte layout (32 bytes in total):

```asm
context_tlb:
    ds 4 * 8              ; four MemoryContext entries
current_context:      dw 0   ; pointer to the active MemoryContext
current_context_hash: db 0
```

When all four entries are in use, the oldest is replaced (round-robin).

### 8.4 Note on the XOR hash

XOR is symmetric: two contexts that differ only by swapping the banks of two windows have the same hash, and the fast path would wrongly report a match. In practice two drivers rarely differ only by such a swap, but if they do, give them different `flags` values. A position-sensitive hash avoids the problem at almost no cost (`RLCA` + `XOR`, 8 T-states per byte):

```
h = 0
for b in (slot_reg, bank_w0, bank_w1, bank_w2, bank_w3, flags):
    h = rotl8(h) ^ b
```

For the example in 8.1 this gives 0xF6. Either definition works, as long as the whole system uses one.

## 9. Dependencies

A driver declares its dependencies as a null-terminated list of name strings, ended by an empty string:

```asm
DEPENDS_ON:
    db "MMU", 0     ; memory management unit
    db "PIC", 0     ; interrupt controller
    db 0            ; terminator
```

During initialization the system performs a topological analysis and ensures that all prerequisites are initialized first, that circular dependencies are detected and reported, and that a missing dependency blocks the driver's initialization with a clear error.

## 10. Performance budgets

| Operation                        | Budget (T-states)                       |
|----------------------------------|-----------------------------------------|
| resident slot call overhead      | 10 (`JP`); full call 37                 |
| overlay slot call overhead       | 11 (`RST`) + `ovl_call` (≈ 700)         |
| user-environment hook            | ≈ 260 + the cost of the slot entry      |
| `detect()`                       | ≤ 1000                                  |
| `command()`                      | ≤ 2000                                  |
| `init()` / `deinit()`            | no limit (one-time)                     |
| context switch                   | cached ≤ 50; uncached ≤ 250             |
| interrupt handler                | ≤ 200                                   |

> Earlier drafts also stated "command execution ≤ 100 cycles for common operations", which contradicted the `command()` budget above. It is removed: a command's budget is the one in the table, and operations that must be faster belong in optional methods (section 4.2).

Memory (recommended): driver code ≤ 4096 bytes, driver data ≤ 1024 bytes, 8 bytes per `MemoryContext`, state ≤ 256 bytes, stack use of a method ≤ 32 bytes (section 6.5), 128 bytes of slot per interface (section 6.7).

## 11. Conventions: naming and files

### 11.1 Constant names

```
[DEVICE]_[TYPE]_[NAME]_[QUALIFIER]_[SUFFIX]
```

| Component   | Meaning           | Examples                              |
|-------------|-------------------|---------------------------------------|
| `DEVICE`    | hardware component| `MMU_`, `VIDEO_`, `AUDIO_`, `SYS_`    |
| `TYPE`      | kind of entity    | `PORT_` (I/O), `REG_` (MMIO), `CMD_`  |
| `NAME`      | element           | `CTRL`, `STATUS`, `DATA`, `MODE`      |
| `QUALIFIER` | modifier          | `SUPER`, `USER`, `NATIVE`, `ENABLE`   |
| `SUFFIX`    | value type        | `_BIT`, `_MASK`, `_SIZE`, `_BASE`     |

Examples: `MMU_PORT_CTRL_SUPER_BIT`, `VIDEO_CMD_SET_MODE`, `AUDIO_REG_VOLUME_A`.

### 11.2 Files and scope

The toolchain is z88dk (`z80asm`).

- **One file, one device.** A driver's VTable, data and code live in one `.asm` file.
- **`.inc` files are for declarations only:** `extern` declarations and numeric constants (`equ`). They must **not** contain `defc`, which causes redefinition errors when included twice.
- **`.asm` files are for definitions:** `defc` for linker symbols, plus the relevant `.inc` includes.
- **C interface layer.** A separate `.h` / `.c` pair marshals the C stack arguments into Z80 registers.

### 11.3 Directory layout

```
XiAlesteBIOS/
├── include/                 C headers
│   ├── bios/                BIOS subsystems (drivers.h, errors.h)
│   └── drivers/             public driver APIs (mmu.h, video.h)
├── inc/                     assembly headers
│   ├── bios/                drivers.inc (DRV_FLAG_*, DRV_SLOT_*, RST_*, CRIT_*), errors.inc
│   ├── drivers/             extern labels (mmu.inc, video.inc)
│   └── hardware/            ports.inc, memory.inc
└── drivers/                 implementations
    ├── mmu/mmu.asm
    └── video/
        ├── video.asm        polymorphic slot
        └── video_mode0.asm  concrete implementation
```

### 11.4 Banked-memory, critical-section and slot macros

Port numbers belong to the hardware specification. The addresses below follow the MMU v4 port map; driver code runs in the supervisor environment and uses the supervisor ports.

```asm
PORT_BANK_SUPER_0  equ 0xEC   ; window 0 (0000-3FFF), supervisor map
PORT_BANK_SUPER_1  equ 0xED   ; window 1 (4000-7FFF)
PORT_BANK_SUPER_2  equ 0xEE   ; window 2 (8000-BFFF)
PORT_BANK_SUPER_3  equ 0xEF   ; window 3 (C000-FFFF)
PORT_INT_OFF_SUPER equ 0xE8   ; write: critical-section depth + 1
PORT_INT_ON_SUPER  equ 0xE9   ; write: depth - 1
PORT_GLOBAL_CTRL   equ 0xF0   ; master control register

MACRO SWITCH_CODE_BANK bank   ; window 1 (clobbers A)
    ld   a, bank
    out  (PORT_BANK_SUPER_1), a
ENDM

MACRO SWITCH_DATA_BANK bank   ; window 2 (clobbers A)
    ld   a, bank
    out  (PORT_BANK_SUPER_2), a
ENDM

MACRO CRIT_ENTER              ; AF and all other registers unchanged
    out  (PORT_INT_OFF_SUPER), a
ENDM

MACRO CRIT_EXIT
    out  (PORT_INT_ON_SUPER), a
ENDM
```

`CRIT_ENTER` / `CRIT_EXIT` nest, and they leave the caller's `IFF` untouched, which `di` / `ei` cannot do. Every `CRIT_ENTER` needs its `CRIT_EXIT`.

Slot macros (in `drivers.inc`; `RST_OVL` and `RST_USER_HOOK` are `equ` constants, never `defc`, section 11.2):

```asm
DRV_SLOT_SIZE   equ 5
RST_USER_HOOK   equ 0x20
RST_OVL         equ 0x28

MACRO DRV_SLOT_JP impl                 ; resident entry, 5 bytes
    jp   impl
    nop
    nop
ENDM

MACRO DRV_SLOT_OVL id, fn              ; overlay entry, 5 bytes
    rst  RST_OVL
    db   id, 0                         ; overlay id, reserved byte (must be 0)
    dw   fn
ENDM

MACRO DRV_CALL_LOCAL slot              ; call with the SUPERVISOR origin (section 6.6)
    call drv_call_local                ; EXTERN, BIOS service
    dw   slot
ENDM
```

## 12. Compliance and testing

All drivers must pass the Driver Compliance Test Suite, which validates API conformance and calling conventions, state-transition correctness, error-handling protocol, resource management (leak detection), performance budgets, and interoperability with system services.

The suite also checks the slot rules of section 6: every entry is exactly `DRV_SLOT_SIZE` bytes and starts with `JP` or `RST RST_OVL`; entries of all implementations of one interface have the same offsets; no slot is called from interrupt context; a method gives the same results when called from the supervisor environment and through the user hook; a method's stack use stays within what it documents; and no method dereferences a caller pointer directly.

Production drivers must also demonstrate 95%+ test coverage of all code paths, stress testing under resource exhaustion, fault-injection testing of error recovery, complete documentation of device-specific commands, and backward compatibility across minor versions.

## 13. Verification on hardware

The figures in this document are computed from the Z80 instruction timings, and the figures marked ≈ are estimates. Before the budgets in section 10 are treated as guarantees, measure them on the target machine:

1. The cost of a resident slot call, with the wait states of the target's memory.
2. The fast and slow paths of the context switch (section 8.2).
3. The `LDIR` copy time of the slot images of real drivers (5-byte entries).
4. The round trip of an overlay slot (`RST` + `ovl_call`).
5. The round trip of the user hook (entry, the slot, exit).
6. The deepest BIOS stack use for the worst nesting: hook + `ovl_call` + nested overlay + method.
7. The caller-memory primitives (section 6.6): the fixed overhead and the per-byte cost, for each origin.

---

## Appendix A: polymorphic video driver

Two implementations behind one slot. The application calls only `__video_*` labels.

```asm
; ---- video.asm: the polymorphic slot (128 bytes, fixed address at the top of memory) ----
    SECTION DRV_VTABLE                 ; linked at the slot address by mkrom; no ALIGN
__video_vtable:
__video_detect:     DRV_SLOT_JP _undefined_method
__video_init:       DRV_SLOT_JP _undefined_method
__video_deinit:     DRV_SLOT_JP _undefined_method
__video_get_info:   DRV_SLOT_JP _undefined_method
__video_command:    DRV_SLOT_JP _undefined_method
__video_draw_pixel: DRV_SLOT_JP _undefined_method
__video_draw_line:  DRV_SLOT_JP _undefined_method
__video_vtable_end:

; ---- video_mono.asm: implementation 1 (everything resident) ----
__video_mono_vtable:
    DRV_SLOT_JP mono_detect
    DRV_SLOT_JP mono_init
    DRV_SLOT_JP mono_deinit
    DRV_SLOT_JP mono_get_info
    DRV_SLOT_JP mono_command
    DRV_SLOT_JP mono_draw_pixel
    DRV_SLOT_JP mono_draw_line

; ---- video_color.asm: implementation 2 (same layout; drawing code in an overlay) ----
__video_color_vtable:
    DRV_SLOT_JP  color_detect
    DRV_SLOT_JP  color_init
    DRV_SLOT_JP  color_deinit
    DRV_SLOT_JP  color_get_info
    DRV_SLOT_JP  color_command
    DRV_SLOT_OVL OVL_ID_VIDEO, color_draw_pixel_ovl
    DRV_SLOT_OVL OVL_ID_VIDEO, color_draw_line_ovl

; ---- choosing an implementation ----
select_video:
    ld   a, (current_mode)
    cp   MODE_COLOR
    ld   hl, __video_color_vtable
    jr   z, .go
    ld   hl, __video_mono_vtable
.go:
    ld   a, CMD_SWITCH_DRIVER
    jp   __video_command           ; HL = new slot images
```

`ld hl, ...` does not change the flags, so the `jr z` still sees the result of `cp`. After the switch the application keeps calling `__video_draw_pixel` and the active mode decides what happens. A user program calls the same address; there the entry is `RST 20h` / `RET`, and the hook makes the same call in the supervisor environment (section 6.5).

## Appendix B: memory context wrapper

A driver that needs a particular bank configuration (section 8) points its slot entries at wrappers like this one. Code that only needs to run from an overlay uses an overlay entry instead (section 6.4), which needs no wrapper.

```asm
; Driver context: sound code in window 1, samples in window 2.
snd_context:
    .hash:      db 0x05       ; 0x01 ^ 0x10 ^ 0x20 ^ 0x35 ^ 0x01
    .slot_reg:  db 0x01
    .bank_w0:   db 0x10       ; system
    .bank_w1:   db 0x20       ; driver code
    .bank_w2:   db 0x35       ; sample data
    .bank_w3:   db 0x01       ; system stack
    .flags:     db 0
    .reserved:  db 0

; Context wrapper: ensure the context, call the implementation, restore.
; Requires: ensure_memory_context and restore_previous_context preserve
;           all registers including AF (section 8.2).
play_sound_safe:
    push hl
    ld   hl, snd_context
    call ensure_memory_context
    pop  hl
    call play_sound_impl          ; result in CF / A
    jp   restore_previous_context ; tail jump; must keep AF intact
```

If the hash matches, `ensure_memory_context` does a compare and returns without touching the ports.

## Appendix C: audio driver skeleton (AY-3-8910)

An excerpt that shows the structure; the remaining methods follow the same pattern. The VTable follows the standard order (section 4.2): the five mandatory methods first, then the audio-specific ones.

```asm
; ---- audio.asm: polymorphic slot ----
    SECTION DRV_VTABLE                          ; linked at the slot address; no ALIGN
    PUBLIC __audio_vtable
__audio_vtable:
__audio_detect:      DRV_SLOT_JP _undefined_method   ; 0   mandatory
__audio_init:        DRV_SLOT_JP _undefined_method   ; 5   mandatory
__audio_deinit:      DRV_SLOT_JP _undefined_method   ; 10  mandatory
__audio_get_info:    DRV_SLOT_JP _undefined_method   ; 15  mandatory
__audio_command:     DRV_SLOT_JP _undefined_method   ; 20  mandatory
__audio_play_note:   DRV_SLOT_JP _undefined_method   ; 25
__audio_stop:        DRV_SLOT_JP _undefined_method   ; 30
__audio_set_volume:  DRV_SLOT_JP _undefined_method   ; 35
; ... noise, envelope, tone, register access, chord, beep
__audio_vtable_end:

    SECTION DRV_DATA
DEPENDS_ON:  db 0                            ; no dependencies
_audio_info:
    dw   @name
    db   1, 0                                ; version 1.0
    dw   DRV_FLAG_POLYMORPHIC
    db   0                                   ; device_id
    db   0                                   ; reserved
@name: db "AY-3-8910 Audio Driver", 0

    SECTION DRV_DATA
current_driver: dw 0
```

The example targets the AY-3-8910 as it is wired in MSX computers. The chip appears to the Z80 as three I/O ports: `A0h` latches the register number, `A1h` writes data, `A2h` reads data (the range `A0h`–`A3h` is decoded for the PSG). For other hardware, change the three constants.

```asm
defc AY_REGISTER_PORT = 0xA0    ; write: select register
defc AY_DATA_PORT     = 0xA1    ; write: value
defc AY_READ_PORT     = 0xA2    ; read:  value
```

The implementation keeps a shadow copy of the 16 chip registers, so reads never touch the hardware.

```asm
; Write a chip register and update its shadow copy.
; In:  A = register number (0-15), E = value
; Out: A clobbered; BC, DE, HL preserved
ay_write_reg:
    push bc
    push hl
    ld   c, a                    ; C = register number
    ld   b, 0
    ld   hl, _ay_shadow_regs
    add  hl, bc                  ; HL = &shadow[reg]
    ld   (hl), e                 ; update the shadow
    ld   a, c
    out  (AY_REGISTER_PORT), a   ; select the register
    ld   a, e
    out  (AY_DATA_PORT), a       ; write the value
    pop  hl
    pop  bc
    ret

; Silence every channel.
_audio_ay8910_stop_all:
    ld   a, AY_REG_ENABLE
    ld   e, 0x3F                 ; bits 0-2: tones off, bits 3-5: noise off
    call ay_write_reg
    ld   b, 3
    ld   c, AY_REG_VOLUME_A
.loop:
    ld   a, c
    ld   e, 0
    call ay_write_reg
    inc  c
    djnz .loop
    xor  a                       ; CF=0, A=0
    ret
```

> **Bugs fixed in 1.2** (they were in the earlier template):
>
> - The register-write helper added the *value* instead of the register number to the shadow base address, because `C` was reused. `ay_write_reg` takes both as explicit arguments.
> - The caller loaded a frequency into A and then called the select routine, which used A as the register number. Select and write are now one routine.
> - "Disable all tones" wrote 0x38, which turns the *noise* off and leaves the tones on. Writing 0x3F turns off both.

## Appendix D: overlay-backed driver (palette)

An excerpt adapted from `palette_12b.asm`: `install` is renamed `init`, `uninstall` is renamed `deinit`, and the methods are reordered to the standard order of section 4.1. The code of most methods lives in the overlay `OVL_VBUF_P1`.

Before this revision each method needed a 3-byte `jp` in the VTable plus a 7-byte resident stub:

```asm
    jp _palette_12b_set_color                 ; VTable, 3 bytes
_palette_12b_set_color:                       ; resident stub, 7 bytes
    call ovl_call
    db   OVL_ID_VBUF, 0
    dw   _palette_12b_set_color_ovl
```

Now the slot entry is the stub, 5 bytes, and nothing else is resident:

```asm
    SECTION DRV_VTABLE
__palette_12b_vtable:
    DRV_SLOT_OVL OVL_ID_VBUF, _palette_12b_detect_ovl      ;  0  detect
    DRV_SLOT_OVL OVL_ID_VBUF, _palette_12b_init_ovl        ;  5  init
    DRV_SLOT_OVL OVL_ID_VBUF, _palette_12b_deinit_ovl      ; 10  deinit
    DRV_SLOT_JP  _palette_12b_get_info                     ; 15  get_info: resident, returns a pointer into DRV_DATA
    DRV_SLOT_OVL OVL_ID_VBUF, _palette_12b_command_ovl     ; 20  command: buffers go through the primitives
    DRV_SLOT_OVL OVL_ID_VBUF, _palette_12b_set_color_ovl   ; 25  A = index, BC = colour
    DRV_SLOT_OVL OVL_ID_VBUF, _palette_12b_set_border_ovl  ; 30  BC = colour
    DRV_SLOT_OVL OVL_ID_VBUF, _palette_12b_load_ovl        ; 35  HL = table of words, read in pieces with drv_from_caller
__palette_12b_vtable_end:
```

`load` and the buffer commands (`save_state`, `restore_state`) no longer read through HL or DE directly, because the caller's memory may be hidden by the overlay or belong to the user environment. They call `drv_from_caller` / `drv_to_caller` with a small resident buffer and process the data piece by piece (section 6.6).

The eight entries take 40 bytes instead of 80, and a call reaches `ovl_call` after 28 T-states instead of 44 (section 2.2).