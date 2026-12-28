**Native Mode Port Map**

| Value | Name | Description |
| --- | --- | --- |
| 0..127 | <a id="MMIO_window"></a>**MMIO window** | 128 bytes: access to MMIO_LO selected by EAh (Supervisor) or FAh (User) |
| 128..223 | <a id="External_I_O"></a>**External I/O** | 96 bytes: forwarded to Wishbone bus |
| 224..255 | <a id="MMU___Timer"></a>**MMU & Timer** | 32 bytes: MMU v4b / Mapper v3 control (E0-F3, F8-FF) and System Timer Rev 6 (F4-F6) |
