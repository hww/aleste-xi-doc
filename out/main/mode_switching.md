# LX Mode Switching Mechanisms (MMU v4b)

**Status:** reference (aligned with `MMU v4b` / `Mapper v3` RTL).

---

## 0. Overview

Aleste LX provides four mechanisms for switching between **User** and **Supervisor** privilege modes:

1. **System call (`OUT (0F2h), A`)** — explicit kernel syscall entry (optionally restricted to a single PC via `GATE` at `E2h–E3h`).
2. **User driver hook (`RST 20h` / `0020h`)** — 1-byte trap used by the 1 KB user-space driver trampoline (`0xFAC0..0xFF3F`); hardware latches `PC + 1` in `RST_SRC` (`E0h–E1h`).
3. **Hardware interrupt / NMI trap (`0038h` / `0066h`)** — automatic entry to Supervisor when `trap_enabled = 1` (`F0h` bit 2).
4. **Synchronized exit from Supervisor (`OUT (0F1h), 0` + `RET` / `RETN`)** — arms exit via `EXIT_STATUS` (`F1h`) and completes atomically on the `M1` cycle of `RET` or `RETN`.

### Markers

| Marker | Meaning |
|---|---|
| **✔ By design** | Intentional `MMU v4b` architectural decision. |
| **ℹ History:** | Note explaining how `MMU v4b` superseded earlier `MMU v3` (`F0h` bit-0 writes) drafts. |

---

## 1. Control & status registers

### 1.1 `GLOBAL_CTRL` (`F0h`)

![GLOBAL_CTRL (F0h)](gen/mmu_global_ctrl.svg)

**Table 1 — GLOBAL_CTRL (F0h)**

| Field | Bits | Width | Description |
| --- | --- | --- | --- |
| <a id="RSV"></a>**RSV** | [7:5] | 3 | Reserved |
| <a id="mmio_userlock"></a>**mmio_userlock** | [4] | 1 | 0 = unlocked, 1 = locked. Blocks User access to MMIO (00-7Fh) and MMU ports (E0-FF) except F2h (SYSCALL) and F4h-F6h (Timer read). |
| <a id="int_masked"></a>**int_masked** | [3] | 1 | Read-only in v4b: effective interrupt mask (1 when sup_depth != 0 \|\| usr_depth != 0). Controlled via E8h/E9h and F8h/F9h. |
| <a id="trap_enabled"></a>**trap_enabled** | [2] | 1 | 0 = disabled, 1 = enabled. Enables hardware entry into Supervisor mode on M1 at 0020h (RST 20h), 0038h (IM 1), or 0066h (NMI). |
| <a id="native_mode"></a>**native_mode** | [1] | 1 | 0 = Legacy (CPC 6128 / 520EX), 1 = Native (LX). Ignored in Supervisor mode. [`native_mode_vals`](gen/native_mode_vals.md) |
| <a id="supervisor_mode"></a>**supervisor_mode** | [0] | 1 | Read-only in v4a/v4b: 0 = User, 1 = Supervisor. Exit is armed via F1h (bit 3 = 0) and completes on RET/RETN. [`supervisor_mode_vals`](gen/supervisor_mode_vals.md) |


**Table 2 — GLOBAL_CTRL (F0h)**

| Field | Bits | Width | Description |
| --- | --- | --- | --- |
| <a id="RSV"></a>**RSV** | [7:5] | 3 | Reserved |
| <a id="mmio_userlock"></a>**mmio_userlock** | [4] | 1 | 0 = unlocked, 1 = locked. Blocks User access to MMIO (00-7Fh) and MMU ports (E0-FF) except F2h (SYSCALL) and F4h-F6h (Timer read). |
| <a id="int_masked"></a>**int_masked** | [3] | 1 | Read-only in v4b: effective interrupt mask (1 when sup_depth != 0 \|\| usr_depth != 0). Controlled via E8h/E9h and F8h/F9h. |
| <a id="trap_enabled"></a>**trap_enabled** | [2] | 1 | 0 = disabled, 1 = enabled. Enables hardware entry into Supervisor mode on M1 at 0020h (RST 20h), 0038h (IM 1), or 0066h (NMI). |
| <a id="native_mode"></a>**native_mode** | [1] | 1 | 0 = Legacy (CPC 6128 / 520EX), 1 = Native (LX). Ignored in Supervisor mode. [`native_mode_vals`](gen/native_mode_vals.md) |
| <a id="supervisor_mode"></a>**supervisor_mode** | [0] | 1 | Read-only in v4a/v4b: 0 = User, 1 = Supervisor. Exit is armed via F1h (bit 3 = 0) and completes on RET/RETN. [`supervisor_mode_vals`](gen/supervisor_mode_vals.md) |


**✔ By design (`MMU v4b`):**
- **Bit 0 (`supervisor_mode`) is read-only.** Software can no longer enter Supervisor by writing `1` to `F0h`, nor exit directly by writing `0` to `F0h`. Exit is armed through `EXIT_STATUS` (`F1h`).
- **Bit 3 (`int_masked`) is read-only.** Reflects whether either `sup_depth` (`E8h`) or `usr_depth` (`F8h`) is non-zero.
- **Bit 4 (`mmio_userlock`)** blocks all MMIO (`00h–7Fh`) and MMU (`E0h–FFh`) ports in User mode except `F2h` (`SYSCALL`) and `F4h–F6h` (read-only timer snapshot).

### 1.2 `EXIT_STATUS` (`F1h`)

![EXIT_STATUS (F1h)](gen/mmu_exit_status.svg)

**Table 3 — EXIT_STATUS (F1h)**

| Field | Bits | Width | Description |
| --- | --- | --- | --- |
| <a id="RSV"></a>**RSV** | [7:4] | 4 | Reserved |
| <a id="depth_error"></a>**depth_error** | [3] | 1 | R: 1 = INT_OFF/INT_ON depth counter overflow/underflow (< 0 or > 255, triggers NMI). W: 1 = clear depth_error without arming exit; 0 = arm exit. |
| <a id="prev_super"></a>**prev_super** | [2] | 1 | R: 1 = NMI or INT was taken while already in Supervisor mode. |
| <a id="exit_armed"></a>**exit_armed** | [1] | 1 | R: 1 = exit to User armed; completes on next RET (0xC9) or RETN (0xED 0x45) M1 fetch. W (bit 3 = 0): arm exit. |
| <a id="supervisor"></a>**supervisor** | [0] | 1 | R: current privilege mode (1 = Supervisor, 0 = User). W: ignored. |


- **Arming exit:** `XOR A; OUT (0F1h), A` (any byte with `bit 3 == 0`) sets `exit_armed = 1`.
- **Clearing `depth_error`:** `LD A, 0x08; OUT (0F1h), A` (`bit 3 == 1`) clears `depth_error` without arming an exit.

### 1.3 Constants

```asm
; MMU v4b ports
PORT_RST_SRC_LO   equ 0xE0    ; R: latched RST 20h return address (low)
PORT_RST_SRC_HI   equ 0xE1    ; R: latched RST 20h return address (high)
PORT_GATE_LO      equ 0xE2    ; RW: allowed OUT (F2h),A syscall PC (low)
PORT_GATE_HI      equ 0xE3    ; RW: allowed OUT (F2h),A syscall PC (high)
PORT_MMU_VERSION  equ 0xE7    ; R: 0x04 (MMU v4a/v4b)
PORT_INT_OFF      equ 0xE8    ; RW: supervisor INT_OFF (depth + 1)
PORT_INT_ON       equ 0xE9    ; W:  supervisor INT_ON  (depth - 1)
PORT_SUPER_MMIO   equ 0xEA    ; RW: supervisor MMIO page
PORT_SUPER_SLOT   equ 0xEB    ; RW: supervisor slot selector
PORT_SYS_MODE     equ 0xF0    ; RW: GLOBAL_CTRL
PORT_EXIT         equ 0xF1    ; RW: EXIT_STATUS (bit 3 = 0 arms exit)
PORT_SYSCALL      equ 0xF2    ; W:  syscall entry
PORT_USER_INT_OFF equ 0xF8    ; RW: user INT_OFF (depth + 1)
PORT_USER_INT_ON  equ 0xF9    ; W:  user INT_ON  (depth - 1)
PORT_USER_MMIO    equ 0xFA    ; RW: user MMIO page
PORT_USER_SLOT    equ 0xFB    ; RW: user slot selector

; GLOBAL_CTRL flags
GCTRL_SUPERVISOR  equ 0x01    ; RO
GCTRL_NATIVE      equ 0x02
GCTRL_TRAP_EN     equ 0x04
GCTRL_INT_MASKED  equ 0x08    ; RO
GCTRL_USER_LOCK   equ 0x10

SYS_MODE_USER     equ 0x06    ; Native + traps enabled, ports unlocked (or 0x16 locked)
```

---

## 2. Entry mechanisms (User → Supervisor)

Every hardware transition from User to Supervisor automatically increments `sup_depth` (`+1`), masking `INT` until the kernel switches to its own stack and executes `OUT (0E9h), A`.

### 2.1 Syscall via `OUT (0F2h), A` and `GATE` (`E2h–E3h`)

1. The kernel configures `GATE` (`E2h–E3h`) with the exact address of the `OUT (0F2h), A` instruction inside the user environment's gateway (`0xFFFB` in `env.asm`), or `0x0000` to allow syscalls from any address.
2. User code loads the function code in `A` and arguments in registers and calls the gateway (`CALL 0xFFFB`).
3. When `OUT (0F2h), A` executes at `PC == GATE`:
   - Hardware switches `supervisor = 1` (activating `SUPER_SLOT` / `SUPER_BANK_0..3`).
   - Hardware increments `sup_depth` (`0 -> 1`), masking maskable interrupts while `SP` still points to the User stack.
   - Execution continues at the next instruction (`0xFFFC` in the Supervisor map), which jumps to `env_syscall_impl`.
4. Once `env_syscall_impl` saves `env_usp` and loads `SP = env_kstack_top`, it executes `OUT (0E9h), A` (`sup_depth: 1 -> 0`) so the syscall body runs with the user's interrupt state preserved.

### 2.2 Driver Trampoline Trap via `RST 20h` (`0020h`) and `RST_SRC` (`E0h–E1h`)

For zero-overhead driver ABI compatibility between Supervisor and User modes, `MMU v4b` traps `RST 20h` (`0xE7`) when fetched in User mode (`trap_enabled = 1`):

1. In the User memory map, the top 1 KB (`0xFAC0..0xFF3F`) contains 5-byte `VHOOK_USER` slots (`E7 C9 00 00 00` = `RST 20h; RET`) aligned 1:1 with the Supervisor's `DRV_VTABLE`.
2. User code calls a standard driver symbol (e.g., `CALL __display_mode_count`).
3. At the slot address `S`, the CPU fetches `0xE7` (`RST 20h`):
   - Hardware latches `RST_SRC = S + 1` into ports `E0h–E1h`.
   - Hardware switches `supervisor = 1` and increments `sup_depth` (`0 -> 1`).
   - The CPU pushes `S + 1` onto the User stack and fetches `0020h` (`JP env_rst_hook`) in Supervisor Window 0.
4. `env_rst_hook` switches to the kernel stack, reads `slot = RST_SRC - 1`, unmasks (`OUT (0E9h), A`), invokes the 5-byte driver slot `S` in Supervisor mode (`VHOOK_DIRECT` or `VHOOK_OVL` via `RST 28h`), re-masks (`OUT (0E8h), A`), arms exit (`OUT (0F1h), 0`), restores User `SP`, and executes `RET`.
5. `RET` returns to `S + 1` in User mode, where `0xC9` (`RET`) immediately returns to the User caller with all result registers (`A, F, BC, DE, HL`) intact.

### 2.3 Hardware Interrupt (`0038h`) and NMI (`0066h`)

- **Maskable `INT` (`0038h`):** Accepted only when `IFF1 == 1` and `int_masked == 0` (`sup_depth == 0 && usr_depth == 0`). If the CPU was in User mode and `trap_enabled = 1`, the CPU pushes the return `PC` onto the User stack, switches `supervisor = 1`, increments `sup_depth` (`0 -> 1`), and fetches `0038h` from Supervisor Window 0. If already in Supervisor mode, `sup_depth` is **not** incremented and `EXIT_STATUS` bit 2 (`prev_super`) is set to `1`.
- **NMI (`0066h`):** Non-maskable; switches from User to Supervisor (`sup_depth += 1`) when `trap_enabled = 1`, or sets `prev_super = 1` if already in Supervisor.

---

## 3. Exit protocol (Supervisor → User)

```asm
; Complete exit sequence in Supervisor mode (used by syscall, RST 20h hook, ISR, and enter_user):
    out  (0xE8), a          ; 1. sup_depth + 1: mask interrupts before switching to User SP
    xor  a
    out  (0xF1), a          ; 2. EXIT_STATUS (bit 3 = 0): arm exit (exit_armed = 1)
    ld   sp, (env_usp)      ; 3. Restore User stack pointer
    ret                     ; 4. M1 fetch of 0xC9 (or RETN: 0xED 0x45):
                            ;    - switches supervisor = 0 (activates USER_SLOT / USER_BANK)
                            ;    - decrements sup_depth - 1 (back to 0)
                            ;    - pops return address from User stack
```

**✔ By design (`MMU v4b`):**
- Both `RET` (`0xC9`, when not preceded by `0xCB` or `0xED`) and `RETN` (`0xED 0x45`) complete an armed exit.
- No `EI` is needed before `RET`: `sup_depth` drops to `0` on the `M1` cycle of `RET`, immediately enabling pending interrupts once the CPU is safely back in User mode with the User stack active.

---

## 4. Nested critical sections (`INT_OFF` / `INT_ON`)

Instead of `DI` / `EI` (which overwrite `IFF1` and break nesting), Supervisor code uses hardware depth counters:

```asm
    out  (0xE8), a          ; CRIT_ENTER: sup_depth++ (masks INT; preserves AF and IFF1)
    ; ... critical section (can nest up to 255 levels) ...
    out  (0xE9), a          ; CRIT_EXIT:  sup_depth-- (unmasks INT when sup_depth == 0 && usr_depth == 0)
```

If a bug causes `sup_depth` or `usr_depth` to underflow (`< 0`) or overflow (`> 255`), hardware sets `EXIT_STATUS` bit 3 (`depth_error = 1`) and triggers an **NMI**. The NMI handler clears the latched error via `LD A, 0x08; OUT (0F1h), A`.

---

*End of document.*
