**Rev. D: Global & Mixer Registers Map**

| Offset | Name | Description |
| --- | --- | --- |
| `0x00` | <a id="CTRL"></a>**CTRL** | — |
| `0x01` | <a id="STATUS"></a>**STATUS** | — |
| `0x02` | <a id="TIMER_LO"></a>**TIMER_LO** | — |
| `0x03` | <a id="TIMER_HI"></a>**TIMER_HI** | — |
| `0x04` | <a id="IRQ_CTRL"></a>**IRQ_CTRL** | — |
| `0x05` | <a id="IRQ_STAT"></a>**IRQ_STAT** | — |
| `0x10` | <a id="VOL_L"></a>**VOL_L** | — |
| `0x11` | <a id="VOL_R"></a>**VOL_R** | — |
| `0x12` | <a id="HP_VOL_L"></a>**HP_VOL_L** | — |
| `0x13` | <a id="HP_VOL_R"></a>**HP_VOL_R** | — |
| `0x14` | <a id="EXT_GAIN_CH0"></a>**EXT_GAIN_CH0** | — |
| `0x15` | <a id="EXT_GAIN_CH1"></a>**EXT_GAIN_CH1** | — |
| `0x16` | <a id="EXT_GAIN_CH2"></a>**EXT_GAIN_CH2** | — |
| `0x17` | <a id="EXT_GAIN_CH3"></a>**EXT_GAIN_CH3** | — |
| `0x18` | <a id="FX_SEND_GAIN_CH0"></a>**FX_SEND_GAIN_CH0** | — |
| `0x19` | <a id="FX_SEND_GAIN_CH1"></a>**FX_SEND_GAIN_CH1** | — |
| `0x1A` | <a id="FX_SEND_GAIN_CH2"></a>**FX_SEND_GAIN_CH2** | — |
| `0x1B` | <a id="FX_SEND_GAIN_CH3"></a>**FX_SEND_GAIN_CH3** | — |
| `0x1C` | <a id="FX_RETURN_L"></a>**FX_RETURN_L** | — |
| `0x1D` | <a id="FX_RETURN_R"></a>**FX_RETURN_R** | — |
| `0x20` | <a id="CHANNEL_0"></a>**CHANNEL 0** | — |
| `0x30` | <a id="CHANNEL_1"></a>**CHANNEL 1** | — |
| `0x40` | <a id="CHANNEL_2"></a>**CHANNEL 2** | — |
| `0x50` | <a id="CHANNEL_3"></a>**CHANNEL 3** | — |

**CTRL** (`0x00`)

| Field | Bits | Width | Description |
| --- | --- | --- | --- |
| <a id="ENABLE"></a>**ENABLE** | [0] | 1 | Enable MS2 |

**STATUS** (`0x01`)

| Field | Bits | Width | Description |
| --- | --- | --- | --- |
| <a id="PLAYING_CH"></a>**PLAYING_CH** | [7:4] | 4 | Playing per channel (read) |
| <a id="EOF_CH"></a>**EOF_CH** | [3:0] | 4 | EOF per channel (read) |
| <a id="CLR_EOF"></a>**CLR_EOF** | [3:0] | 4 | Clear EOF (write) |

**TIMER_LO** (`0x02`)

| Field | Bits | Width | Description |
| --- | --- | --- | --- |
| <a id="TMR_LO"></a>**TMR_LO** | [7:0] | 8 | Timer period low (48 kHz samples) |

**TIMER_HI** (`0x03`)

| Field | Bits | Width | Description |
| --- | --- | --- | --- |
| <a id="TMR_HI"></a>**TMR_HI** | [7:0] | 8 | Timer period high (0 = stopped) |

**IRQ_CTRL** (`0x04`)

| Field | Bits | Width | Description |
| --- | --- | --- | --- |
| <a id="TMR_IRQ"></a>**TMR_IRQ** | [1] | 1 | Timer IRQ enable |
| <a id="EOF_IRQ"></a>**EOF_IRQ** | [0] | 1 | EOF IRQ enable |

**IRQ_STAT** (`0x05`)

| Field | Bits | Width | Description |
| --- | --- | --- | --- |
| <a id="TMR_PEND"></a>**TMR_PEND** | [1] | 1 | Timer pending (W1C) |
| <a id="EOF_PEND"></a>**EOF_PEND** | [0] | 1 | EOF pending (W1C) |

**VOL_L** (`0x10`)

| Field | Bits | Width | Description |
| --- | --- | --- | --- |
| <a id="VOL_L"></a>**VOL_L** | [7:0] | 8 | Global mixer left volume (default 0xFF) |

**VOL_R** (`0x11`)

| Field | Bits | Width | Description |
| --- | --- | --- | --- |
| <a id="VOL_R"></a>**VOL_R** | [7:0] | 8 | Global mixer right volume (default 0xFF) |

**HP_VOL_L** (`0x12`)

| Field | Bits | Width | Description |
| --- | --- | --- | --- |
| <a id="HP_VOL_L"></a>**HP_VOL_L** | [7:0] | 8 | Headphone left volume (default 0xFF) |

**HP_VOL_R** (`0x13`)

| Field | Bits | Width | Description |
| --- | --- | --- | --- |
| <a id="HP_VOL_R"></a>**HP_VOL_R** | [7:0] | 8 | Headphone right volume (default 0xFF) |

**EXT_GAIN_CH0** (`0x14`)

| Field | Bits | Width | Description |
| --- | --- | --- | --- |
| <a id="EXT_GAIN_CH0"></a>**EXT_GAIN_CH0** | [7:0] | 8 | External TX gain ch0 (default 0xFF) |

**EXT_GAIN_CH1** (`0x15`)

| Field | Bits | Width | Description |
| --- | --- | --- | --- |
| <a id="EXT_GAIN_CH1"></a>**EXT_GAIN_CH1** | [7:0] | 8 | External TX gain ch1 (default 0xFF) |

**EXT_GAIN_CH2** (`0x16`)

| Field | Bits | Width | Description |
| --- | --- | --- | --- |
| <a id="EXT_GAIN_CH2"></a>**EXT_GAIN_CH2** | [7:0] | 8 | External TX gain ch2 (default 0xFF) |

**EXT_GAIN_CH3** (`0x17`)

| Field | Bits | Width | Description |
| --- | --- | --- | --- |
| <a id="EXT_GAIN_CH3"></a>**EXT_GAIN_CH3** | [7:0] | 8 | External TX gain ch3 (default 0xFF) |

**FX_SEND_GAIN_CH0** (`0x18`)

| Field | Bits | Width | Description |
| --- | --- | --- | --- |
| <a id="FX_SEND_GAIN_CH0"></a>**FX_SEND_GAIN_CH0** | [7:0] | 8 | FX send gain ch0 (default 0x00) |

**FX_SEND_GAIN_CH1** (`0x19`)

| Field | Bits | Width | Description |
| --- | --- | --- | --- |
| <a id="FX_SEND_GAIN_CH1"></a>**FX_SEND_GAIN_CH1** | [7:0] | 8 | FX send gain ch1 (default 0x00) |

**FX_SEND_GAIN_CH2** (`0x1A`)

| Field | Bits | Width | Description |
| --- | --- | --- | --- |
| <a id="FX_SEND_GAIN_CH2"></a>**FX_SEND_GAIN_CH2** | [7:0] | 8 | FX send gain ch2 (default 0x00) |

**FX_SEND_GAIN_CH3** (`0x1B`)

| Field | Bits | Width | Description |
| --- | --- | --- | --- |
| <a id="FX_SEND_GAIN_CH3"></a>**FX_SEND_GAIN_CH3** | [7:0] | 8 | FX send gain ch3 (default 0x00) |

**FX_RETURN_L** (`0x1C`)

| Field | Bits | Width | Description |
| --- | --- | --- | --- |
| <a id="FX_RETURN_L"></a>**FX_RETURN_L** | [7:0] | 8 | MCU FX return left volume (default 0xFF) |

**FX_RETURN_R** (`0x1D`)

| Field | Bits | Width | Description |
| --- | --- | --- | --- |
| <a id="FX_RETURN_R"></a>**FX_RETURN_R** | [7:0] | 8 | MCU FX return right volume (default 0xFF) |

**CHANNEL 0** (`0x20`)

| Field | Bits | Width | Description |
| --- | --- | --- | --- |
| <a id="CH0_BASE"></a>**CH0_BASE** | [7:0] | 8 | Channel 0 register block (0x20..0x2F) |

**CHANNEL 1** (`0x30`)

| Field | Bits | Width | Description |
| --- | --- | --- | --- |
| <a id="CH1_BASE"></a>**CH1_BASE** | [7:0] | 8 | Channel 1 register block (0x30..0x3F) |

**CHANNEL 2** (`0x40`)

| Field | Bits | Width | Description |
| --- | --- | --- | --- |
| <a id="CH2_BASE"></a>**CH2_BASE** | [7:0] | 8 | Channel 2 register block (0x40..0x4F) |

**CHANNEL 3** (`0x50`)

| Field | Bits | Width | Description |
| --- | --- | --- | --- |
| <a id="CH3_BASE"></a>**CH3_BASE** | [7:0] | 8 | Channel 3 register block (0x50..0x5F) |
