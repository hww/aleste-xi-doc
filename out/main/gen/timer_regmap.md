**System Timer Port Map (Rev 6, lx_sys.sv)**

| Offset | Name | Access | Reset | Description |
| --- | --- | --- | --- | --- |
| `0xF4` | <a id="RT_LO___CMP_LO"></a>**RT_LO / CMP_LO** | rw | 0x00 | — |
| `0xF5` | <a id="RT_HI___CMP_HI"></a>**RT_HI / CMP_HI** | rw | 0x00 | — |
| `0xF6` | <a id="STATUS___CONTROL"></a>**STATUS / CONTROL** | rw | 0x00 | — |

**RT_LO / CMP_LO** (`0xF4`)

| Field | Bits | Width | Description |
| --- | --- | --- | --- |
| <a id="RT_LO"></a>**RT_LO** | [7:0] | 8 | R: latches the full 16-bit RT into the snapshot of the current privilege mode (Supervisor or User); returns its low byte |
| <a id="CMP_LO"></a>**CMP_LO** | [7:0] | 8 | W: buffer low byte of COMPARE, set WINDOW = 1 (blocks INT, not NMI), and reset 32 us timeout (Supervisor only) |

**RT_HI / CMP_HI** (`0xF5`)

| Field | Bits | Width | Description |
| --- | --- | --- | --- |
| <a id="RT_HI"></a>**RT_HI** | [7:0] | 8 | R: returns high byte of the current mode's RT_SNAPSHOT (does not re-latch RT or open WINDOW) |
| <a id="CMP_HI"></a>**CMP_HI** | [7:0] | 8 | W: commit high byte; full 16-bit COMPARE is written atomically; sets ARMED = 1, ENABLE = 1, clears FIRED = 0 and WINDOW = 0 (Supervisor only) |

**STATUS / CONTROL** (`0xF6`)

| Field | Bits | Width | Description |
| --- | --- | --- | --- |
| <a id="RSV"></a>**RSV** | [7:5] | 3 | Reserved |
| <a id="FIRED"></a>**FIRED** | [4] | 1 | R: interrupt request for current target has been sent to PIC ch 6; cleared on next F5h commit. W: ignored |
| <a id="DUE"></a>**DUE** | [3] | 1 | R: live comparator output (ARMED & ~delta[15]). W: ignored |
| <a id="WINDOW"></a>**WINDOW** | [2] | 1 | R: COMPARE write in progress (F4h written, F5h not yet; auto-clears after 32 us; blocks INT, not NMI). W: ignored |
| <a id="ARMED"></a>**ARMED** | [1] | 1 | R: target timestamp has been committed via F5h. W: ignored |
| <a id="ENABLE"></a>**ENABLE** | [0] | 1 | R: comparison enabled. W: 1 = enable, 0 = disable (Supervisor only) |
