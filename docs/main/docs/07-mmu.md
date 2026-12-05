# LX MMU: Native and Legacy Memory Management

> [!IMPORTANT]
> More info about memory layout explained in the document [GPU Memory](../../gpu/docs/04_memory.md)

## 0. How to read this document

This document describes the memory management unit of Aleste LX: the
operating modes, the slot/bank model, the control registers, the mode
switching mechanisms, and the reset state.

**RTL (`gen_rtl`, latest) is authoritative.** All previously open
specification questions have been resolved in favor of the current RTL
implementation (`mmu_native.sv` and `mmu_legacy.sv`).

### Markers used in this document

| Marker | Meaning |
|---|---|
| **✔ By design** | An intentional RTL decision, finalized as the LX standard. |
| **ℹ Spec note:** | Historical note showing where legacy spec (`lx_mmu7.md`) differed from the final RTL. |

### Labels used in this document

| Label | Meaning |
|---|---|
| **Mandatory** | Required for LX. |
| **Optional** | May be implemented, may be omitted. |

---

## 1. Principles

The system is built around a Z80 processor with an extended 24-bit
physical address space (16 MB), implemented through a bank-switching
mechanism similar to MSX, but with extended functionality. It supports
two operating modes (Native and Legacy) and two privilege levels
(Supervisor and User) for backward compatibility and enhanced
functionality.

**System state:**

```
S = {supervisor_mode, native_mode, mmio_userlock}
```

---

## 2. Operating modes

### 2.1 Privilege mode

Determines the level of access to system resources.

| Mode | Description |
|---|---|
| **User Mode** | Execution of application code. Restricted access to memory slots and I/O ports. |
| **Supervisor Mode** | Execution of kernel code. Full access to all system resources. Hardware entry on trap events or syscalls. After reset, the system always starts in this mode. |

### 2.2 Compatibility mode

Determines which I/O device set and memory management mechanism is
active.

| Mode | Description |
|---|---|
| **Legacy Mode** | Hardware and software compatibility with the Amstrad CPC 6128 (and Aleste 520EX extensions via `mmu_legacy.sv`). CPC port addressing is used. In `supervisor` mode, this setting is ignored and `native` mode is always active. |
| **Native Mode** | Extended mode with new functionality, using a modern I/O port set and a full slot-based memory mapping mechanism (`mmu_native.sv`). |

### 2.3 Mode table

The two bits `supervisor_mode` and `native_mode` in `GLOBAL_CTRL` (`F0h`)
determine the current operating mode. Their values are described in the
following enums:

**Table 1 — supervisor_mode (GLOBAL_CTRL[0])**

| Value | Name | Description |
| --- | --- | --- |
| 0 | <a id="User"></a>**User** | Application code; access to slots and I/O is restricted |
| 1 | <a id="Supervisor"></a>**Supervisor** | Kernel code; full access to all resources; hardware trap entry |


**Table 2 — native_mode (GLOBAL_CTRL[1])**

| Value | Name | Description |
| --- | --- | --- |
| 0 | <a id="Legacy"></a>**Legacy** | CPC 6128 compatibility; ignored in Supervisor mode |
| 1 | <a id="Native"></a>**Native** | Extended LX mode with slot/bank MMU |


**Important:** In Supervisor mode, the `native_mode` bit has no effect.
Native memory and device access mechanisms are always used.

**✔ By design (RTL):** `reg_ctrl_super_in = cpu_write_data_reg[0]`,
`reg_ctrl_native_mode = reg_control[1]`.

---

## 3. Memory organization

### 3.1 Logical and physical address spaces

- **Physical address space:** 24 bits (16 MB).
- **Z80 logical address space:** 16 bits (64 KB).
- **Logical slots:** the 64 KB logical space is divided into four
  16 KB slots:

![Logical Slots (16-bit Z80 address space)](gen/mmu_slots.svg)

**Table 3 — Logical Slots (16-bit Z80 address space)**

| Range | Name | Size | Purpose |
| --- | --- | --- | --- |
| `0x0000`–`0x3FFF` | <a id="Slot_0___CPC_RAM"></a>**Slot 0 — CPC RAM** | 16 KiB | Base memory |
| `0x4000`–`0x7FFF` | <a id="Slot_1___CPC_ROM"></a>**Slot 1 — CPC ROM** | 16 KiB | System firmware |
| `0x8000`–`0xBFFF` | <a id="Slot_2___User_extended"></a>**Slot 2 — User extended** | 16 KiB | User extended memory |
| `0xC000`–`0xFFFF` | <a id="Slot_3___Supervisor_memory"></a>**Slot 3 — Supervisor memory** | 16 KiB | Privileged memory |


### 3.2 Bank switching

An 8-bit page (bank) register maps a 16 KB logical slot into the 24-bit
physical address space. The physical address is formed as:

```
physical_address = {slot, bank, offset}
```

where `slot` is 2 bits (0–3), `bank` is 8 bits (0–255), and `offset` is
14 bits (`cpu_a[13:0]`).

**✔ By design (RTL):** `m_wb_adr_o = {current_slot, mapper_bank, cpu_a[13:0]}`
in `mmu_native.sv` (2 + 8 + 14 = 24 bits).

> **ℹ Spec note:** Supersedes the erroneous 38-bit formula `{bank_reg[7:0], cpu_a[13:0]}` from spec v7.

### 3.3 Internal mapper registers

There are **16 internal mapper registers**, organized as 4 slots × 4
pages:

**Table 4 — Internal Mapper Registers (16 × 8-bit)**

| Offset | Name | Access | Reset | Description |
| --- | --- | --- | --- | --- |
| `0x00` | <a id="MAPPER_0"></a>**MAPPER_0** | rw | 0x00 | Slot 0, page 0 |
| `0x01` | <a id="MAPPER_1"></a>**MAPPER_1** | rw | 0x00 | Slot 0, page 1 |
| `0x02` | <a id="MAPPER_2"></a>**MAPPER_2** | rw | 0x00 | Slot 0, page 2 |
| `0x03` | <a id="MAPPER_3"></a>**MAPPER_3** | rw | 0x00 | Slot 0, page 3 |
| `0x04` | <a id="MAPPER_4"></a>**MAPPER_4** | rw | 0x00 | Slot 1, page 0 |
| `0x05` | <a id="MAPPER_5"></a>**MAPPER_5** | rw | 0x00 | Slot 1, page 1 |
| `0x06` | <a id="MAPPER_6"></a>**MAPPER_6** | rw | 0x00 | Slot 1, page 2 |
| `0x07` | <a id="MAPPER_7"></a>**MAPPER_7** | rw | 0x00 | Slot 1, page 3 |
| `0x08` | <a id="MAPPER_8"></a>**MAPPER_8** | rw | 0x00 | Slot 2, page 0 |
| `0x09` | <a id="MAPPER_9"></a>**MAPPER_9** | rw | 0x00 | Slot 2, page 1 |
| `0x0A` | <a id="MAPPER_10"></a>**MAPPER_10** | rw | 0x00 | Slot 2, page 2 |
| `0x0B` | <a id="MAPPER_11"></a>**MAPPER_11** | rw | 0x00 | Slot 2, page 3 |
| `0x0C` | <a id="MAPPER_12"></a>**MAPPER_12** | rw | 0x00 | Slot 3, page 0 |
| `0x0D` | <a id="MAPPER_13"></a>**MAPPER_13** | rw | 0x00 | Slot 3, page 1 |
| `0x0E` | <a id="MAPPER_14"></a>**MAPPER_14** | rw | 0x00 | Slot 3, page 2 |
| `0x0F` | <a id="MAPPER_15"></a>**MAPPER_15** | rw | 0x00 | Slot 3, page 3 |


The index is computed as:

```
mapper_index = {current_slot, cpu_page}
```

where `cpu_page` is `cpu_a[15:14]` for memory access, or `cpu_a[1:0]` for
I/O access.

**✔ By design (RTL):** `mapper_index = {current_slot, cpu_page}`,
`mapper_bank = reg_bank[mapper_index]`.

---

## 4. Control registers (Native mode)

### 4.1 Port map

All MMU control and timer registers are located at ports `E0–EF` and `F0–FF`:

**Table 5 — Control Registers (Ports F0–FF, E0–EF)**

| Offset | Name | Access | Reset | Description |
| --- | --- | --- | --- | --- |
| `0xE0` | <a id="MMU_EXT"></a>**MMU_EXT** | rw | — | Extended mapper access, ports E0–EF (CPU only) |
| `0xF0` | <a id="GLOBAL_CTRL"></a>**GLOBAL_CTRL** | rw | 0x13 | Mode control (supervisor=1, native=1, lock=1) |
| `0xF1` | <a id="MMIO_PAGE"></a>**MMIO_PAGE** | rw | 0x00 | 7-bit MMIO page |
| `0xF2` | <a id="SYSCALL"></a>**SYSCALL** | wo | — | Supervisor entry (write-only) |
| `0xF3` | <a id="CLOCK_CTRL"></a>**CLOCK_CTRL** | rw | 0x02 | CPU clock divider (Supervisor only), divide by 4 |
| `0xFA` | <a id="SUPER_SLOT"></a>**SUPER_SLOT** | rw | 0xFF | Supervisor slot select (all pages → slot 3) |
| `0xFB` | <a id="USER_SLOT"></a>**USER_SLOT** | rw | 0x00 | User slot select (all pages → slot 0) |
| `0xFC` | <a id="BANK_0"></a>**BANK_0** | rw | 0x00 | Bank register for current slot, page 0 |
| `0xFD` | <a id="BANK_1"></a>**BANK_1** | rw | 0x00 | Bank register for current slot, page 1 |
| `0xFE` | <a id="BANK_2"></a>**BANK_2** | rw | 0x00 | Bank register for current slot, page 2 |
| `0xFF` | <a id="BANK_3"></a>**BANK_3** | rw | 0x00 | Bank register for current slot, page 3 |


**✔ By design (RTL):**
- `CONTROL_REG_ADDR = 8'hF0`
- `MMIO_PAGE_ADDR = 8'hF1`
- `SYSCALL_ADDR = 8'hF2`
- `CLOCK_CTRL_ADDR = 8'hF3`
- `F4h–F7h` = 32-bit free-running 1 MHz timer (read-only)
- `SLOT_SUPER_ADDR = 8'hFA`
- `SLOT_USER_ADDR = 8'hFB`
- `MAPPER_0_ADDR = 8'hFC` … `MAPPER_3_ADDR = 8'hFF`
- `MMU_EXT = 8'hE0` … `8'hEF`

> **ℹ Spec note:** `SUPER_SLOT` is finalized at `FAh` (not `F9h`), and `MMU_EXT` is mapped directly to I/O ports `E0–EF` (not via the `FF0080–FF00BF` MMIO window).

### 4.2 GLOBAL_CTRL (`F0`)

![GLOBAL_CTRL (F0h)](gen/mmu_global_ctrl.svg)

**Table 6 — GLOBAL_CTRL (F0h)**

| Field | Bits | Width | Description |
| --- | --- | --- | --- |
| <a id="RSV"></a>**RSV** | [7:5] | 3 | Reserved |
| <a id="mmio_userlock"></a>**mmio_userlock** | [4] | 1 | 0 = unlocked, 1 = locked. Blocks all MMU ports (E0–FF) in User mode. Only Supervisor can change this bit. |
| <a id="interrupt_hold"></a>**interrupt_hold** | [3] | 1 | 1 = block INT to CPU (set on syscall entry/exit, released by kernel or on RET) |
| <a id="supervisor_hook"></a>**supervisor_hook** | [2] | 1 | 0 = disabled, 1 = enabled. Enables hardware entry into Supervisor mode on M1 at 0038h (IM 1) or 0066h (NMI). |
| <a id="native_mode"></a>**native_mode** | [1] | 1 | 0 = Legacy (CPC 6128), 1 = Native (LX). Ignored in Supervisor mode. [`native_mode_vals`](gen/native_mode_vals.md) |
| <a id="supervisor_mode"></a>**supervisor_mode** | [0] | 1 | 0 = User, 1 = Supervisor. Hardware trap entry on 0038h/0066h. [`supervisor_mode_vals`](gen/supervisor_mode_vals.md) |


**✔ By design (RTL):**
- Bit 0: `supervisor_mode` (write `0` arms Supervisor exit; read returns current state)
- Bit 1: `native_mode` (`1` = Native, `0` = Legacy)
- Bit 2: `trap_enabled` (`1` = enable hardware traps on `0038h`/`0066h`)
- Bit 3: `int_hold` (interrupt mask/hold during critical kernel sections and Supervisor exit; automatically set on `SYSCALL` or Supervisor exit arming, cleared by kernel writing `0` to bit 3 or upon exit completion)
- Bit 4: `mmio_userlock` (`1` = lock User access to MMIO/MMU ports, `0` = unlock)

Reset state is `8'b0001_0011` (`mmio_userlock=1`, `native_mode=1`, `supervisor_mode=1`).

### 4.3 MMIO_PAGE (`F1`)

7-bit register (values 0–127) selecting the MMIO_LO page. The MMIO
window is at ports `00–7F`.

Formula:

```
physical_address = 0xFF0000 + (MMIO_PAGE << 7) + A[6:0]
```

**✔ By design (RTL):** `m_wb_adr_o = {8'hFF, 2'b00, reg_mmio_page[6:0], cpu_a[6:0]}`.

### 4.4 SYSCALL (`F2`)

Port for invoking operating system commands. Write-only trigger; reading returns the last written function code (`reg_syscall_function`).

- **Native mode:** `F2h` (`cpu_a[7:0] == 0xF2`).
- **Legacy mode:** `F2xxh` (`cpu_a[15:8] == 0xF2`).

**✔ By design (RTL):** `is_syscall_trigger_cs = (SYSCALL_ADDR == (reg_ctrl_native_mode ? cpu_a[7:0] : cpu_a[15:8]))`.
Syscall is handled in `mmu_native.sv` only. `mmu_legacy.sv` forwards `F2xx` I/O writes to the Wishbone bus, where `mmu_native.sv` intercepts them to enter Supervisor mode and assert `int_hold`.

### 4.5 CLOCK_CTRL (`F3`)

CPU clock divider. Bits 0–3: bus clock divider used to derive the CPU
clock. Supervisor mode only (unless `mmio_userlock=0`).

**✔ By design (RTL):** `reg_clock = cpu_write_data_reg`,
`cpu_clock_conf = reg_clock[3:0]`. Reset value is `8'b0000_0010` (divide by 4).

### 4.6 Free-running 1 MHz Timer (`F4–F7`)

32-bit microsecond counter (`54 MHz / 54`) accessible at ports `F4h` (bits 7:0) through `F7h` (bits 31:24).
- **Atomic snapshot:** Reading any port in `F4h–F7h` latches a 32-bit snapshot if more than 3 `M1` cycles have elapsed since the previous timer read, allowing multi-byte reads (`IN L,(C) / INC C / IN H,(C)`) without tearing.
- **User access:** Readable in User Native mode even when `mmio_userlock = 1` (read-only, no side effects other than snapshot latching).

**✔ By design (RTL):** Implemented in `mmu_native.sv` (`is_tmr_read`).

### 4.7 SUPER_SLOT (`FA`) / USER_SLOT (`FB`)

Each register holds four 2-bit slot numbers, allowing independent slot selection per 16 KB page:

| Bits | Slot page |
|---|---|
| 1:0 | Slot page 0 (`0000-3FFF`) |
| 3:2 | Slot page 1 (`4000-7FFF`) |
| 5:4 | Slot page 2 (`8000-BFFF`) |
| 7:6 | Slot page 3 (`C000-FFFF`) |

**✔ By design (RTL):** `current_slot = reg_super_slot[cpu_page*2 +: 2]`
(in Supervisor), `reg_user_slot[cpu_page*2 +: 2]` (in User), where
`cpu_page = cpu_a[15:14]` for memory, `cpu_a[1:0]` for I/O.
Reset values: `reg_super_slot = 8'hFF` (all pages mapped to slot 3), `reg_user_slot = 8'h00` (all pages mapped to slot 0).

### 4.8 BANK_0–3 (`FC–FF`)

Select the memory page for each of the four pages in the current slot
set. Writing to `BANK_0–3` updates `reg_bank[{current_slot_reg, 2'b00..11}]`.

**✔ By design (RTL):** `MAPPER_0_ADDR: reg_bank[{current_slot_reg, 2'b00}] <= cpu_write_data_reg`,
etc.

### 4.9 MMU_EXT (`E0–EF`)

Direct read/write access to all 16 internal mapper registers (`reg_bank[0..15]`) for fast context save/restore.

**✔ By design (RTL):** `5'b0????: reg_bank[cpu_a[3:0]] <= cpu_write_data_reg`
in `mmu_native.sv`. `E0` → index 0, `E1` → index 1, …, `EF` → index 15.

---

## 5. Mode switching

### 5.1 Software switching

Write to `GLOBAL_CTRL` (`F0`):

```
S ← {data[0], data[1]}
```

Setting `data[0] = 1` keeps/sets Supervisor mode; writing `data[0] = 0` initiates the synchronized Supervisor exit sequence (§5.4).

**✔ By design (RTL):** `reg_ctrl_super_in = din[0]`,
`reg_ctrl_native_mode = reg_control[1]`.

### 5.2 Hardware trap to Supervisor

Entry into privileged mode is performed by hardware when:

```
trap = (trap_enabled == 1) ∧ (M1 active) ∧ (cpu_a == 0038h ∨ cpu_a == 0066h)
```

**✔ By design (RTL):** `trap_condition = m1_detected & reg_ctrl_trap_enabled & (cpu_a == 16'h0038 || cpu_a == 16'h0066)`.

### 5.3 Syscall

Syscall is the mechanism to enter Supervisor mode from User code. It is
handled in `mmu_native.sv` in both Native and Legacy modes:

- **Native mode:** port `F2h` (`cpu_a[7:0] == 0xF2`).
- **Legacy mode:** port `F2xx` (`cpu_a[15:8] == 0xF2`).

Upon `OUT` to the syscall port, hardware sets `supervisor_mode = 1`, clears `supervisor_exit_pending`, latches `A` into `reg_syscall_function`, and asserts `int_hold = 1` to block interrupts until the kernel switches stacks and clears bit 3 of `GLOBAL_CTRL`.

**Protocol:**

- Function code: register `A`.
- Arguments: `BC` (1st), `DE` (2nd), `HL` (3rd).
- Return: `A` (status) or `HL` (result).
- Register preservation: the Supervisor handler saves and restores all
  registers except those used to return values.

**Wrapper (Native):**

```asm
syscall:
    OUT (F2h), A    ; MAGIC INSTRUCTION
    RET             ; returns here after syscall
```

**Wrapper (Legacy):**

```asm
syscall_legacy:
    OUT (F200h), A  ; MAGIC INSTRUCTION
    RET
```

### 5.4 Exiting Supervisor mode

Exiting Supervisor is a synchronized hardware process that allows the kernel to execute its return instruction before switching the memory map to User mode:

1. **Arming:** Kernel writes `0` to bit 0 of `GLOBAL_CTRL` (`F0h`).
2. **Pending & IRQ Hold:** Hardware sets `supervisor_exit_pending = 1`. In Native mode (`data[1] == 1`), hardware also asserts `int_hold = 1` so an incoming interrupt cannot prematurely trigger the exit on an ISR `RET`.
3. **Completion trigger:**
   - **Returning to Native User mode (`native_mode == 1`):** Hardware monitors `M1` instruction fetches and switches `supervisor_mode <= 0` (and clears `int_hold <= 0`) when the CPU fetches the `RET` opcode (`0xC9`). Because `0xC9` is fetched during `M1`, the opcode itself is read from Supervisor memory, while the subsequent stack pop (return address) and next instruction fetch occur in User mode.
   - **Switching to Legacy User mode (`native_mode == 0`):** Hardware switches `supervisor_mode <= 0` on the very next `M1` cycle.

**✔ By design (RTL):** Implemented in `mmu_native.sv` (`m1_detected && m_wb_ack_i && m_wb_dat_i == 8'hC9` for Native; `m1_detected && !reg_ctrl_native_mode` for Legacy).

### 5.5 Active slot selection

The active slot depends on the current privilege mode and the 16 KB page:

```
current_slot = (supervisor_mode == 1) ? SUPER_SLOT[cpu_page] : USER_SLOT[cpu_page]
```

where `cpu_page = cpu_a[15:14]` for memory, `cpu_a[1:0]` for I/O.

**✔ By design (RTL):** `current_slot = reg_super_slot[cpu_page*2 +: 2]`
(in Supervisor), `reg_user_slot[cpu_page*2 +: 2]` (in User).

---

## 6. Mapper algorithm

### 6.1 Bank register write

```
mapper_index = {current_slot, cpu_page}
reg_bank[mapper_index] = data
```

**✔ By design (RTL):** `MAPPER_0_ADDR: reg_bank[{current_slot_reg, 2'b00}] <= cpu_write_data_reg`,
etc.

### 6.2 Access security policy

`port_access_grant = supervisor_mode || !mmio_userlock`

| Mode | `mmio_userlock` | Allowed ports (Native mode) |
| --- | --- | --- |
| User | 1 | Blocked: `00–7F`, `E0–EF`, `F0–F1`, `F3`, `F8–FF`; Allowed: `F2` (syscall), `F4–F7` (timer read-only) |
| User | 0 | All allowed |
| Supervisor | — | All allowed (`mmio_userlock` ignored) |

**✔ By design (RTL):** `port_access_grant = supervisor_mode || !reg_ctrl_user_lock`, plus read-only bypass `is_tmr_read` for `F4h–F7h`.

### 6.3 `SYS_MMIO_ACCESS_REQUEST` (function code `0xFE`)

- **Scope:** OS Kernel software convention (no dedicated hardware logic required in RTL).
- **Purpose:** Request permission for direct MMIO/MMU port access from User mode.
- **Input:** `A = 0xFE`, `BC = 0x0001`.
- **Output:** `A = result` (`0` = allowed, `1` = denied).
- **Behavior:** The kernel syscall handler verifies the caller's permissions/signature and, if granted, clears bit 4 (`mmio_userlock = 0`) in `GLOBAL_CTRL` (`F0h`) before returning to User mode.

---

## 7. Reset state

The reset values of all MMU registers are:

| Register | Port | Reset Value | Description |
|---|---|---|---|
| `GLOBAL_CTRL` | `F0h` | `0001_0011b` (`13h`) | `mmio_userlock=1`, `int_hold=0`, `trap_enabled=0`, `native_mode=1`, `supervisor_mode=1` |
| `MMIO_PAGE` | `F1h` | `00h` | MMIO window points to `0xFF0000–0xFF007F` |
| `SYSCALL` | `F2h` | `00h` | Last syscall function code = `00h` |
| `CLOCK_CTRL` | `F3h` | `0000_0010b` (`02h`) | Bus clock divide by 4 |
| `TIMER` | `F4h–F7h` | `00000000h` | Free-running 1 MHz counter cleared |
| `SUPER_SLOT` | `FAh` | `FFh` | All 4 Supervisor pages mapped to Slot 3 |
| `USER_SLOT` | `FBh` | `00h` | All 4 User pages mapped to Slot 0 |
| `BANK_0..3` / `MMU_EXT` | `FCh–FFh` / `E0h–EFh` | `00h` | All 16 bank registers initialized to bank `00h` |

**✔ By design (RTL):** Verified against `mmu_native.sv` reset block.

---

## 8. State machine

```
S(t+1) =
    if trap_condition ∨ is_syscall_trigger then
        {1, S(t).native_mode, S(t).mmio_userlock}
    else if supervisor_exit_pending ∧ S(t).native_mode ∧ M1_fetch(0xC9) then
        {0, 1, S(t).mmio_userlock}
    else if supervisor_exit_pending ∧ ¬S(t).native_mode ∧ next_M1_cycle then
        {0, 0, S(t).mmio_userlock}
    else if io_write_to_F0h then
        {data[0] ? 1 : S(t).supervisor_mode, data[1], data[4]}
    else
        S(t)
```

*(Note: Writing `data[0] = 0` to `F0h` sets `supervisor_exit_pending = 1` rather than clearing `supervisor_mode` immediately.)*

**✔ By design (RTL):** Implemented in `mmu_native.sv`.

---

## 9. Legacy Mode Notes (`mmu_legacy.sv`)

When `native_mode = 0` and `supervisor_mode = 0`, `mmu_legacy.sv` provides Amstrad CPC 6128 and Aleste 520EX compatibility:
- Standard CPC Gate Array (`7Fxxh`) and Upper ROM (`DFxxh`) banking.
- Aleste 520EX extensions (`mapmod_i` MSX-style mapper and PROM D62 ROM remapping) are supported in `mmu_legacy.sv` strictly for 520EX backward compatibility and are inactive in Native mode.
- Writes to `F2xxh` bypass `mmu_legacy.sv` and are caught by `mmu_native.sv` to enter Supervisor Native mode via `SYSCALL`.

---

## 10. Code examples

### 10.1 Init after reset

```asm
start:
    ; System starts in Supervisor + Native mode (lock=1, super_slot=FFh)
    LD A, 0
    OUT (FAh), A           ; SUPER_SLOT = 0 (all pages -> slot 0)
    OUT (FBh), A           ; USER_SLOT = 0 (all pages -> slot 0)
    LD A, 00000010b        ; Clock divider = 2 (divide by 4)
    OUT (F3h), A           ; CLOCK_CTRL
    LD A, 00010010b        ; supervisor=0 (arm exit), native=1, mmio_userlock=1
    OUT (F0h), A           ; GLOBAL_CTRL
    RET                    ; Executes RET in Supervisor, returns to User Native mode
```

### 10.2 Request MMIO access

```asm
request_mmio_access:
    LD A, 0FEh             ; SYS_MMIO_ACCESS_REQUEST
    LD BC, 0001h           ; MMIO request flag
    CALL syscall
    OR A                   ; check result
    RET NZ                 ; error if A != 0
    ; Kernel cleared mmio_userlock; MMIO access is now permitted
    RET
```

### 10.3 Trap handler

```asm
    ; Configure handler in Supervisor mode
    LD A, 00010111b        ; supervisor=1, native=1, trap_enabled=1, lock=1
    OUT (F0h), A           ; GLOBAL_CTRL
    ; M1 fetches at 0038h/0066h now trigger a hardware trap to Supervisor
```

### 10.4 Save/restore mapper state

```asm
save_mapper_state:
    ; Save all 16 mapper registers directly through MMU_EXT (E0h-EFh)
    LD HL, save_buffer
    LD BC, 10E0h           ; B = 16 registers, C = port E0h
.save_loop:
    INI                    ; reads port (C) into (HL), HL++, B--
    INC C                  ; next MMU_EXT port (E0h -> EFh)
    JR NZ, .save_loop
    RET
```

---

*End of document.*
