**GLOBAL_CTRL (F0h)**

| Field | Bits | Width | Description |
| --- | --- | --- | --- |
| <a id="RSV"></a>**RSV** | [7:5] | 3 | Reserved |
| <a id="mmio_userlock"></a>**mmio_userlock** | [4] | 1 | 0 = unlocked, 1 = locked. Blocks User access to MMIO (00-7Fh) and MMU ports (E0-FF) except F2h (SYSCALL) and F4h-F6h (Timer read). |
| <a id="int_masked"></a>**int_masked** | [3] | 1 | Read-only in v4b: effective interrupt mask (1 when sup_depth != 0 \|\| usr_depth != 0). Controlled via E8h/E9h and F8h/F9h. |
| <a id="trap_enabled"></a>**trap_enabled** | [2] | 1 | 0 = disabled, 1 = enabled. Enables hardware entry into Supervisor mode on M1 at 0020h (RST 20h), 0038h (IM 1), or 0066h (NMI). |
| <a id="native_mode"></a>**native_mode** | [1] | 1 | 0 = Legacy (CPC 6128 / 520EX), 1 = Native (LX). Ignored in Supervisor mode. [`native_mode_vals`](native_mode_vals.md) |
| <a id="supervisor_mode"></a>**supervisor_mode** | [0] | 1 | Read-only in v4a/v4b: 0 = User, 1 = Supervisor. Exit is armed via F1h (bit 3 = 0) and completes on RET/RETN. [`supervisor_mode_vals`](supervisor_mode_vals.md) |
