**Logical Windows (16-bit Z80 address space)**

| Range | Name | Size | Purpose |
| --- | --- | --- | --- |
| `0x0000`–`0x3FFF` | <a id="Window_0__Page_0_"></a>**Window 0 (Page 0)** | 16 KiB | 16 KB window mapped via BANK_0 (ECh / FCh) |
| `0x4000`–`0x7FFF` | <a id="Window_1__Page_1_"></a>**Window 1 (Page 1)** | 16 KiB | 16 KB window mapped via BANK_1 (EDh / FDh) |
| `0x8000`–`0xBFFF` | <a id="Window_2__Page_2_"></a>**Window 2 (Page 2)** | 16 KiB | 16 KB window mapped via BANK_2 (EEh / FEh) |
| `0xC000`–`0xFFFF` | <a id="Window_3__Page_3_"></a>**Window 3 (Page 3)** | 16 KiB | 16 KB window mapped via BANK_3 (EFh / FFh) |
