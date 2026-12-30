# LX MMU: Memory Management, Privilege Modes, and Syscalls

> More info about physical video/GPU memory layout is in [GPU Memory](../gpu/04_memory.md).
> For the System Timer at ports `F4h–F6h`, see the [Alesta LX Hardware System Timer](17-systime-r6.md) specification.

## 0. How to read this document

This document is the unified reference for the Memory Management Unit (`MMU v4b` / `Mapper v3`) of Aleste LX. It brings together physical address translation, dual Supervisor/User register sets, privilege mode switching, syscall gates (`OUT (F2h)` and `RST 20h`), and hardware interrupt-mask depth counters in one place.

**RTL (`gen_rtl`, `mmu_native.sv` and `mmu_legacy.sv`) is authoritative.** All register tables, bitmaps, and reset values are generated automatically from `mmu.yaml`.

### Markers

| Marker | Meaning |
|---|---|
| **✔ By design** | Intentional RTL decision, finalized as the LX standard. |
| **ℹ History:** | Note explaining how `MMU v4a/v4b` superseded earlier `MMU v3` drafts. |

---

## 1. Architecture overview

The Aleste LX extends the 16-bit Z80 address space (`64 KB`) to a 24-bit physical address space (`16 MB`) across four `16 KB` windows (`W0–W3`).

- **Two privilege levels:** `Supervisor` (kernel and BIOS drivers) and `User` (applications).
- **Two independent register sets (`Mapper v3`):** Supervisor and User each own a dedicated slot selector (`EBh` vs `FBh`), four 16 KB segment registers (`ECh–EFh` vs `FCh–FFh`), MMIO page register (`EAh` vs `FAh`), and `INT_OFF`/`INT_ON` depth counter (`E8h–E9h` vs `F8h–F9h`). Switching privilege levels switches the active set in hardware with zero register copying.
- **Two compatibility modes:** `Native` (LX mode) and `Legacy` (Amstrad CPC 6128 / Aleste 520EX compatibility).

```text
S = {supervisor_mode, native_mode, trap_enabled, int_masked, mmio_userlock}
```

---

## 2. Operating modes

**Table 1 — supervisor_mode (GLOBAL_CTRL[0])**

| Value | Name | Description |
| --- | --- | --- |
| 0 | <a id="User"></a>**User** | Application code; uses USER_SLOT / USER_BANK_0..3; restricted port access |
| 1 | <a id="Supervisor"></a>**Supervisor** | Kernel/driver code; uses SUPER_SLOT / SUPER_BANK_0..3; full resource access |


**Table 2 — native_mode (GLOBAL_CTRL[1])**

| Value | Name | Description |
| --- | --- | --- |
| 0 | <a id="Legacy"></a>**Legacy** | CPC 6128 / Aleste 520EX compatibility; ignored in Supervisor mode |
| 1 | <a id="Native"></a>**Native** | Extended LX mode with dual-set slot/bank MMU |


In **Supervisor mode**, `native_mode` is ignored and Native memory/device mapping is always active. After hardware reset, the CPU starts in **Supervisor + Native** mode (`GLOBAL_CTRL = 0x13`).

---

## 3. Address translation

### 3.1 Logical windows

![Logical Windows (16-bit Z80 address space)](gen/mmu_slots.svg)

*Figure 1 — Logical Windows (16-bit Z80 address space)*

**Table 3 — Logical Windows (16-bit Z80 address space)**

| Range | Name | Size | Purpose |
| --- | --- | --- | --- |
| `0x0000`–`0x3FFF` | <a id="Window_0__Page_0_"></a>**Window 0 (Page 0)** | 16 KiB | 16 KB window mapped via BANK_0 (ECh / FCh) |
| `0x4000`–`0x7FFF` | <a id="Window_1__Page_1_"></a>**Window 1 (Page 1)** | 16 KiB | 16 KB window mapped via BANK_1 (EDh / FDh) |
| `0x8000`–`0xBFFF` | <a id="Window_2__Page_2_"></a>**Window 2 (Page 2)** | 16 KiB | 16 KB window mapped via BANK_2 (EEh / FEh) |
| `0xC000`–`0xFFFF` | <a id="Window_3__Page_3_"></a>**Window 3 (Page 3)** | 16 KiB | 16 KB window mapped via BANK_3 (EFh / FFh) |


### 3.2 24-bit physical address formation

For any memory access at 16-bit logical address `addr`:

1. `window = addr[15:14]` (`0..3`).
2. `slot = supervisor_mode ? SUPER_SLOT[window*2 +: 2] : USER_SLOT[window*2 +: 2]` (`0..3`, selecting a 4 MB physical slot; `slot = 3` is `0xC00000..0xFFFFFF`, where `0xFF0000..0xFFFFFF` is decoded as MMIO and never accesses SDRAM).
3. `segment = supervisor_mode ? SUPER_BANK[window] : USER_BANK[window]` (`0..255`, selecting a 16 KB segment inside that 4 MB slot).
4. `physical_address = {slot[1:0], segment[7:0], addr[13:0]}` (`2 + 8 + 14 = 24 bits`).

**✔ By design (RTL):** `m_wb_adr_o = {current_slot, mapper_bank, cpu_a[13:0]}` in `mmu_native.sv`.

---

## 4. Control registers (`E0h–FFh`)

All MMU registers, access permissions, and hardware reset values are generated from `mmu.yaml`:

**Table 4 — Control Registers (Ports E0-FF, MMU v4b)**

| Offset | Name | Access | Reset | Description |
| --- | --- | --- | --- | --- |
| `0xE0` | <a id="RST_SRC_LO"></a>**RST_SRC_LO** | ro | 0x00 | Low byte of latched return address (RST_addr + 1) from last User RST 20h trap |
| `0xE1` | <a id="RST_SRC_HI"></a>**RST_SRC_HI** | ro | 0x00 | High byte of latched return address from last User RST 20h trap |
| `0xE2` | <a id="GATE_LO"></a>**GATE_LO** | rw | 0x00 | Low byte of allowed OUT (F2h),A syscall address (0x0000 = allow from anywhere) |
| `0xE3` | <a id="GATE_HI"></a>**GATE_HI** | rw | 0x00 | High byte of allowed OUT (F2h),A syscall address |
| `0xE7` | <a id="MMU_VERSION"></a>**MMU_VERSION** | ro | 0x04 | Hardware MMU revision identifier (0x04 = MMU v4a/v4b) |
| `0xE8` | <a id="SUPER_INT_OFF"></a>**SUPER_INT_OFF** | rw | 0x00 | R: supervisor INT_OFF depth counter. W: increment depth (+1, masks INT) |
| `0xE9` | <a id="SUPER_INT_ON"></a>**SUPER_INT_ON** | wo | — | W: decrement supervisor INT_OFF depth (-1; unmasks INT when both depths == 0) |
| `0xEA` | <a id="SUPER_MMIO_PAGE"></a>**SUPER_MMIO_PAGE** | rw | 0x00 | 7-bit MMIO_LO page (0..127) active in Supervisor mode |
| `0xEB` | <a id="SUPER_SLOT"></a>**SUPER_SLOT** | rw | 0xFF | Supervisor 2-bit physical slot selector per window (bits [1:0]=W0 .. [7:6]=W3) |
| `0xEC` | <a id="SUPER_BANK_0"></a>**SUPER_BANK_0** | rw | 0x00 | Supervisor 16 KB segment for Window 0 (0000-3FFFh) |
| `0xED` | <a id="SUPER_BANK_1"></a>**SUPER_BANK_1** | rw | 0x01 | Supervisor 16 KB segment for Window 1 (4000-7FFFh) |
| `0xEE` | <a id="SUPER_BANK_2"></a>**SUPER_BANK_2** | rw | 0x02 | Supervisor 16 KB segment for Window 2 (8000-BFFFh) |
| `0xEF` | <a id="SUPER_BANK_3"></a>**SUPER_BANK_3** | rw | 0x03 | Supervisor 16 KB segment for Window 3 (C000-FFFFh) |
| `0xF0` | <a id="GLOBAL_CTRL"></a>**GLOBAL_CTRL** | rw | 0x13 | Master control: b0=super(RO), b1=native, b2=trap_en, b3=int_masked(RO), b4=user_lock |
| `0xF1` | <a id="EXIT_STATUS"></a>**EXIT_STATUS** | rw | 0x01 | R: b0=super, b1=exit_armed, b2=prev_super, b3=depth_error. W: b3=0 arms exit; b3=1 clears error |
| `0xF2` | <a id="SYSCALL"></a>**SYSCALL** | wo | — | User -> Supervisor syscall entry trigger (must match GATE if GATE != 0) |
| `0xF3` | <a id="CLOCK_CTRL"></a>**CLOCK_CTRL** | rw | 0x02 | CPU clock divider (Supervisor only; 0x02 = divide by 4) |
| `0xF4` | <a id="TIMER_F4"></a>**TIMER_F4** | rw | 0x00 | System Timer Rev 6: R = RT_LO (latches snapshot), W = CMP_LO & open WINDOW (see timer_regmap) |
| `0xF5` | <a id="TIMER_F5"></a>**TIMER_F5** | rw | 0x00 | System Timer Rev 6: R = RT_HI, W = commit COMPARE & close WINDOW (see timer_regmap) |
| `0xF6` | <a id="TIMER_F6"></a>**TIMER_F6** | rw | 0x00 | System Timer Rev 6: R = status (ENABLE/ARMED/WINDOW/DUE/FIRED), W = ENABLE (see timer_regmap) |
| `0xF8` | <a id="USER_INT_OFF"></a>**USER_INT_OFF** | rw | 0x00 | R: user INT_OFF depth counter. W: increment user depth (+1; requires ports unlocked) |
| `0xF9` | <a id="USER_INT_ON"></a>**USER_INT_ON** | wo | — | W: decrement user depth (-1; requires ports unlocked) |
| `0xFA` | <a id="USER_MMIO_PAGE"></a>**USER_MMIO_PAGE** | rw | 0x00 | 7-bit MMIO_LO page (0..127) active in User mode |
| `0xFB` | <a id="USER_SLOT"></a>**USER_SLOT** | rw | 0xFF | User 2-bit physical slot selector per window (bits [1:0]=W0 .. [7:6]=W3) |
| `0xFC` | <a id="USER_BANK_0"></a>**USER_BANK_0** | rw | 0x00 | User 16 KB segment for Window 0 (0000-3FFFh) |
| `0xFD` | <a id="USER_BANK_1"></a>**USER_BANK_1** | rw | 0x01 | User 16 KB segment for Window 1 (4000-7FFFh) |
| `0xFE` | <a id="USER_BANK_2"></a>**USER_BANK_2** | rw | 0x02 | User 16 KB segment for Window 2 (8000-BFFFh) |
| `0xFF` | <a id="USER_BANK_3"></a>**USER_BANK_3** | rw | 0x03 | User 16 KB segment for Window 3 (C000-FFFFh) |


> **ℹ History (`MMU v3` → `MMU v4b`):**
> - Supervisor and User sets were split into `EAh–EFh` (Supervisor) and `FAh–FFh` (User).
> - `F1h` became `EXIT_STATUS` (bit 0 of `F0h` is now read-only).
> - `E2h–E3h` (`GATE`) and `E0h–E1h` (`RST_SRC`) were added for secure syscalls and 1-byte `RST 20h` driver traps.
> - `E8h–E9h` and `F8h–F9h` (`INT_OFF`/`INT_ON` depth counters) replaced single-bit `int_hold` on bit 3 of `F0h`.

### 4.1 `GLOBAL_CTRL` (`F0h`)

![GLOBAL_CTRL (F0h)](gen/mmu_global_ctrl.svg)

*Figure 2 — GLOBAL_CTRL (F0h)*

**Table 5 — GLOBAL_CTRL (F0h)**

| Field | Bits | Width | Description |
| --- | --- | --- | --- |
| <a id="RSV"></a>**RSV** | [7:5] | 3 | Reserved |
| <a id="mmio_userlock"></a>**mmio_userlock** | [4] | 1 | 0 = unlocked, 1 = locked. Blocks User access to MMIO (00-7Fh) and MMU ports (E0-FF) except F2h (SYSCALL) and F4h-F6h (Timer read). |
| <a id="int_masked"></a>**int_masked** | [3] | 1 | Read-only in v4b: effective interrupt mask (1 when sup_depth != 0 \|\| usr_depth != 0). Controlled via E8h/E9h and F8h/F9h. |
| <a id="trap_enabled"></a>**trap_enabled** | [2] | 1 | 0 = disabled, 1 = enabled. Enables hardware entry into Supervisor mode on M1 at 0020h (RST 20h), 0038h (IM 1), or 0066h (NMI). |
| <a id="native_mode"></a>**native_mode** | [1] | 1 | 0 = Legacy (CPC 6128 / 520EX), 1 = Native (LX). Ignored in Supervisor mode. [`native_mode_vals`](gen/native_mode_vals.md) |
| <a id="supervisor_mode"></a>**supervisor_mode** | [0] | 1 | Read-only in v4a/v4b: 0 = User, 1 = Supervisor. Exit is armed via F1h (bit 3 = 0) and completes on RET/RETN. [`supervisor_mode_vals`](gen/supervisor_mode_vals.md) |


**Table 6 — GLOBAL_CTRL (F0h)**

| Field | Bits | Width | Description |
| --- | --- | --- | --- |
| <a id="RSV"></a>**RSV** | [7:5] | 3 | Reserved |
| <a id="mmio_userlock"></a>**mmio_userlock** | [4] | 1 | 0 = unlocked, 1 = locked. Blocks User access to MMIO (00-7Fh) and MMU ports (E0-FF) except F2h (SYSCALL) and F4h-F6h (Timer read). |
| <a id="int_masked"></a>**int_masked** | [3] | 1 | Read-only in v4b: effective interrupt mask (1 when sup_depth != 0 \|\| usr_depth != 0). Controlled via E8h/E9h and F8h/F9h. |
| <a id="trap_enabled"></a>**trap_enabled** | [2] | 1 | 0 = disabled, 1 = enabled. Enables hardware entry into Supervisor mode on M1 at 0020h (RST 20h), 0038h (IM 1), or 0066h (NMI). |
| <a id="native_mode"></a>**native_mode** | [1] | 1 | 0 = Legacy (CPC 6128 / 520EX), 1 = Native (LX). Ignored in Supervisor mode. [`native_mode_vals`](gen/native_mode_vals.md) |
| <a id="supervisor_mode"></a>**supervisor_mode** | [0] | 1 | Read-only in v4a/v4b: 0 = User, 1 = Supervisor. Exit is armed via F1h (bit 3 = 0) and completes on RET/RETN. [`supervisor_mode_vals`](gen/supervisor_mode_vals.md) |


### 4.2 `EXIT_STATUS` (`F1h`)

![EXIT_STATUS (F1h)](gen/mmu_exit_status.svg)

*Figure 3 — EXIT_STATUS (F1h)*

**Table 7 — EXIT_STATUS (F1h)**

| Field | Bits | Width | Description |
| --- | --- | --- | --- |
| <a id="RSV"></a>**RSV** | [7:4] | 4 | Reserved |
| <a id="depth_error"></a>**depth_error** | [3] | 1 | R: 1 = INT_OFF/INT_ON depth counter overflow/underflow (< 0 or > 255, triggers NMI). W: 1 = clear depth_error without arming exit; 0 = arm exit. |
| <a id="prev_super"></a>**prev_super** | [2] | 1 | R: 1 = NMI or INT was taken while already in Supervisor mode. |
| <a id="exit_armed"></a>**exit_armed** | [1] | 1 | R: 1 = exit to User armed; completes on next RET (0xC9) or RETN (0xED 0x45) M1 fetch. W (bit 3 = 0): arm exit. |
| <a id="supervisor"></a>**supervisor** | [0] | 1 | R: current privilege mode (1 = Supervisor, 0 = User). W: ignored. |


**Table 8 — EXIT_STATUS (F1h)**

| Field | Bits | Width | Description |
| --- | --- | --- | --- |
| <a id="RSV"></a>**RSV** | [7:4] | 4 | Reserved |
| <a id="depth_error"></a>**depth_error** | [3] | 1 | R: 1 = INT_OFF/INT_ON depth counter overflow/underflow (< 0 or > 255, triggers NMI). W: 1 = clear depth_error without arming exit; 0 = arm exit. |
| <a id="prev_super"></a>**prev_super** | [2] | 1 | R: 1 = NMI or INT was taken while already in Supervisor mode. |
| <a id="exit_armed"></a>**exit_armed** | [1] | 1 | R: 1 = exit to User armed; completes on next RET (0xC9) or RETN (0xED 0x45) M1 fetch. W (bit 3 = 0): arm exit. |
| <a id="supervisor"></a>**supervisor** | [0] | 1 | R: current privilege mode (1 = Supervisor, 0 = User). W: ignored. |


### 4.3 `MMIO_PAGE` (`EAh` Supervisor / `FAh` User)

Each privilege mode selects its own 7-bit `MMIO_PAGE` (`0..127`) for I/O ports `00h–7Fh`:

```text
physical_address = 0xFF0000 + (active_mmio_page << 7) + port[6:0]
```

### 4.4 Security policy (`mmio_userlock`)

When `supervisor_mode == 0` and `mmio_userlock == 1` (`F0h` bit 4):
- **Blocked:** all `MMIO_LO` ports (`00h–7Fh`) and all MMU registers (`E0h–FFh`) except `F2h` and `F4h–F6h`.
- **Allowed:** `F2h` (`SYSCALL`, routed through `is_syscall_access`) and `F4h–F6h` (read-only System Timer snapshot; writes are ignored with zero side effects).

---

## 5. Privilege mode switching & syscalls

Every hardware transition from User to Supervisor automatically increments `sup_depth` (`+1` on `E8h`), masking maskable `INT` until the kernel switches to its own stack and executes `OUT (0E9h), A`.

### 5.1 User → Supervisor entry paths

| Mechanism | Trigger | Hardware actions on entry |
|---|---|---|
| **Syscall (`OUT (0F2h), A`)** | User mode, `GATE == 0` or `M1_PC == GATE` | `supervisor = 1`, `sup_depth += 1` (interrupts masked); next instruction executes in Supervisor map |
| **User Driver Hook (`RST 20h`)** | User mode, `trap_enabled == 1` (`0020h`) | `RST_SRC = PC + 1` (`E0h–E1h`), `supervisor = 1`, `sup_depth += 1`, fetch `0020h` in Supervisor Window 0 |
| **Maskable `INT` (`0038h`)** | `IFF1 == 1`, `int_masked == 0`, `trap_enabled == 1` | CPU pushes PC on User stack, `supervisor = 1`, `sup_depth += 1`, fetch `0038h` in Supervisor Window 0 |
| **NMI (`0066h`)** | NMI edge, `trap_enabled == 1` | If User: `supervisor = 1`, `sup_depth += 1`. If Supervisor: sets `EXIT_STATUS[2]` (`prev_super = 1`) |

### 5.2 Syscall with `GATE` (`OUT (0F2h), A` + `E2h–E3h`)

1. **Trusted gateway:** The kernel writes the exact address of the `OUT (0F2h), A` instruction in the user gateway (e.g. `0xFFFB`) into `GATE` (`E2h–E3h`). When `GATE != 0x0000`, `OUT (0F2h), A` from any other User address is ignored.
2. **Entry:** User code places the function code in `A`, arguments in `BC/DE/HL`, and calls the gateway. On `OUT (0F2h), A`, hardware switches to `SUPER_SLOT` / `SUPER_BANK_0..3`, increments `sup_depth` (`0 -> 1`), and fetches the next instruction (`0xFFFC`) from Supervisor memory.
3. **In Legacy mode (`native_mode = 0`):** Writes to `F2xxh` (`cpu_a[15:8] == 0xF2`) enter Supervisor Native mode.

### 5.3 Driver trampoline trap (`RST 20h` + `RST_SRC` at `E0h–E1h`)

1. In the User map, the top 1 KB (`0xFAC0..0xFF3F`) holds 5-byte `VHOOK_USER` slots (`E7 C9 00 00 00` = `RST 20h; RET`) aligned 1:1 with Supervisor `DRV_VTABLE`.
2. User code calls a standard driver ABI symbol (e.g. `CALL __display_mode_count`).
3. Fetching `0xE7` (`RST 20h`) at slot address `S` in User mode latches `RST_SRC = S + 1` (`E0h–E1h`), sets `supervisor = 1`, increments `sup_depth` (`0 -> 1`), pushes `S + 1` onto the User stack, and enters `0020h` (`JP env_rst_hook`) in Supervisor Window 0.
4. `env_rst_hook` reads `slot = RST_SRC - 1`, unmasks (`OUT (0E9h), A`), invokes the matching 5-byte slot `S` in `DRV_VTABLE` (`VHOOK_DIRECT` or `VHOOK_OVL` via `RST 28h`), and returns to `S + 1` in User mode, where `0xC9` (`RET`) returns directly to the caller with all result registers (`A, F, BC, DE, HL`) intact.

### 5.4 Synchronized Supervisor → User exit (`F1h` + `RET` / `RETN`)

Exiting Supervisor is a 4-step M1-synchronized sequence:

```asm
    out  (0xE8), a          ; 1. sup_depth + 1: mask interrupts before switching to User SP
    xor  a
    out  (0xF1), a          ; 2. EXIT_STATUS (bit 3 = 0): arm exit (exit_armed = 1)
    ld   sp, (env_usp)      ; 3. Restore User stack pointer
    ret                     ; 4. M1 fetch of RET (0xC9) or RETN (0xED 0x45):
                            ;    - switches supervisor = 0 (activates USER_SLOT / USER_BANK)
                            ;    - decrements sup_depth - 1 (back to 0)
                            ;    - pops return address from User stack
```

**✔ By design (RTL):**
- Both `RET` (`0xC9`, not preceded by `0xCB` or `0xED`) and `RETN` (`0xED 0x45`) trigger the switch on their `M1` fetch.
- Because `sup_depth` remains `1` until the `M1` cycle of `RET`, no interrupt can arrive on the wrong stack between `OUT (0F1h)` and `RET`. No `EI` is needed before `RET`.

---

## 6. Nested critical sections (`INT_OFF` / `INT_ON`)

Instead of `DI` / `EI` (which overwrite `IFF1` and break nesting), code uses hardware depth counters:

```asm
    out  (0xE8), a          ; CRIT_ENTER: sup_depth++ (masks INT; preserves AF and IFF1)
    ; ... critical section (up to 255 nested levels) ...
    out  (0xE9), a          ; CRIT_EXIT:  sup_depth-- (unmasks INT when sup_depth == 0 && usr_depth == 0)
```

If either `sup_depth` (`E8h`) or `usr_depth` (`F8h`) underflows (`< 0`) or overflows (`> 255`), hardware clamps the counter, sets `EXIT_STATUS[3]` (`depth_error = 1`), and raises an **NMI**. The NMI handler clears the latched error via `LD A, 0x08; OUT (0F1h), A` (writing `bit 3 = 1` does not arm an exit).

---

## 7. Legacy mode notes (`mmu_legacy.sv`)

When `native_mode = 0` and `supervisor_mode = 0`, `mmu_legacy.sv` provides Amstrad CPC 6128 and Aleste 520EX compatibility (`7Fxxh` Gate Array, `DFxxh` Upper ROM, and 520EX `mapmod_i` / PROM D62). Writes to `F2xxh` bypass `mmu_legacy.sv` and are caught by `mmu_native.sv` to enter Supervisor Native mode via `SYSCALL`.

*End of document.*
