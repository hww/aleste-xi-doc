**EXIT_STATUS (F1h)**

| Field | Bits | Width | Description |
| --- | --- | --- | --- |
| <a id="RSV"></a>**RSV** | [7:4] | 4 | Reserved |
| <a id="depth_error"></a>**depth_error** | [3] | 1 | R: 1 = INT_OFF/INT_ON depth counter overflow/underflow (< 0 or > 255, triggers NMI). W: 1 = clear depth_error without arming exit; 0 = arm exit. |
| <a id="prev_super"></a>**prev_super** | [2] | 1 | R: 1 = NMI or INT was taken while already in Supervisor mode. |
| <a id="exit_armed"></a>**exit_armed** | [1] | 1 | R: 1 = exit to User armed; completes on next RET (0xC9) or RETN (0xED 0x45) M1 fetch. W (bit 3 = 0): arm exit. |
| <a id="supervisor"></a>**supervisor** | [0] | 1 | R: current privilege mode (1 = Supervisor, 0 = User). W: ignored. |
