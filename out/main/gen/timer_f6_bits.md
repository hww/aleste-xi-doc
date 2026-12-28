**Timer F6h Bit Layout**

| Field | Bits | Width | Description |
| --- | --- | --- | --- |
| <a id="RSV"></a>**RSV** | [7:5] | 3 | Reserved |
| <a id="FIRED"></a>**FIRED** | [4] | 1 | R: interrupt request for current target has been sent to PIC ch 6; cleared on next F5h commit. W: ignored |
| <a id="DUE"></a>**DUE** | [3] | 1 | R: live comparator output (ARMED & ~delta[15]). W: ignored |
| <a id="WINDOW"></a>**WINDOW** | [2] | 1 | R: COMPARE write in progress (F4h written, F5h not yet; auto-clears after 32 us; blocks INT, not NMI). W: ignored |
| <a id="ARMED"></a>**ARMED** | [1] | 1 | R: target timestamp has been committed via F5h. W: ignored |
| <a id="ENABLE"></a>**ENABLE** | [0] | 1 | R: comparison enabled. W: 1 = enable, 0 = disable (Supervisor only) |
