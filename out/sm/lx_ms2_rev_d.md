# LX Magic Sound 2 (rev. D)

**Status:** working implementation (Carlos). **Produces sound on real hardware.**
**See also:** `lx_magic_sound_rev_a.md` (planned baseline), `lx_rtl_reference.md` (addresses).

**RTL:** `lx_ms2.sv`, `lx_ms2_sai.sv`, `lx_ms2_top.sv` (48 kHz, 8/16 bit, page 7).
**Address:** page 7 (`FF0380–FF03FF`). See `lx_rtl_reference.md`.

---

## 0. How to read this document

This is the **working implementation** (rev. D). It produces sound on real hardware.

It differs from the **planned baseline** (rev. A) and earlier revisions. Where baseline specs and rev. D differ, **rev. D is what exists**.

### Markers

| Marker | Meaning |
|---|---|
| **✔ By design** | An intentional decision in rev. D. |
| **✔ Improved by rev. D** | Rev. D is better than rev. A / earlier revisions. |
| **✔ Simplified by rev. D** | Rev. D is simpler (compromise, not worse). |
| **⚠ Not in rev. D** | Present in rev. A, not implemented in rev. D. Desirable to return. |

---

## 1. Motivation

The original Magic Sound (1990s) had four "birth defects":

1. **Sample length limited to 64 KB.**
2. **Volume ~6 bits per channel.**
3. **No stereo.**
4. **Loop restart required the CPU.**

Magic Sound 2 (rev. D) addresses these limitations and adds external SAI / FX / CV routing:

- 24-bit address space (16 MB).
- 8-bit volume per channel (left and right), global mixer volume (`0x10–0x11`), headphone volume (`0x12–0x13`), external TX gains (`0x14–0x17`), FX send gains (`0x18–0x1B`), and MCU FX return volumes (`0x1C–0x1D`).
- Stereo output plus SAI serial interface (`lx_ms2_sai`).
- Automatic loop (`LOOP`), no CPU.

---

## 2. Architecture

### 2.1 Channels
- **4 channels** (`c_play[4]`, `c_start[4]`, `c_end[4]`, `c_lpos[4]`, `c_step[4]`, `c_vol_l[4]`, `c_vol_r[4]`, `c_ext[4]`).
- Channel source can be DMA sample memory or external RX (`CH_CTRL[4] = EXT_ENABLE`).

**DSP Core — Audio Signal Flow**

![DSP Core — Audio Signal Flow](./images/channel.png)

**Hardware — SAI and Converter Mapping**

![DSP Core — Audio Signal Flow](./images/mixer.png)

**Hardware — Schematic circuit**

![DSP Core — Audio Signal Flow](./images/sch.png)

### 2.2 Sample format
- **8 or 16 bits**, selectable per channel (`CH_CTRL[2]`).
- Signed. 16-bit samples are little-endian.

### 2.3 Frequency
- **48 kHz** sample rate (`RATE_HZ = 48_000`), driven by `frame_i` when `EXT_TICK = 1` or internal divider when `EXT_TICK = 0`.

### 2.4 Wishbone
- **Slave:** 8-bit (CPU side).
- **Master:** **8-bit** (`dma_dat_i[7:0]`) — for memory reads.

### 2.5 Output & Mixer
- **Core outputs:** `out_l`, `out_r` (main mix: dry + FX return), `hp_l_o`, `hp_r_o` (headphone mix), `tx_ext_o` (4 voices to DAC A), `fx_l_o` / `fx_r_o` (FX send to MCU), and `cv_o` (8 smoothed CV channels to DAC B).
- **Register grouping:** common control (`0x00`), status (`0x01`), timer (`0x02–0x03`), and IRQ (`0x04–0x05`) sit at the top; mixer gains (`VOL_L/R`, `HP_VOL_L/R`, `EXT_GAIN_CH0..3`, `FX_SEND_GAIN_CH0..3`, `FX_RETURN_L/R`) are grouped in `0x10–0x1D`.

### 2.6 Loop
- **One point:** `LOOP` (24 bits) — where to return when `END` is reached. Automatic loop, no CPU.

### 2.7 Step
- **8.16 fixed-point** (24 bits).
- `010000h = 48 kHz` (1.0 in 8.16).

### 2.8 Timer
- `TIMER_LO` (`0x02`) / `TIMER_HI` (`0x03`) (16 bits) — period in 48 kHz samples (`0` = stopped).
- `160 = 300 Hz`, `960 = 50 Hz`.

### 2.9 Interrupts
- IRQ on EOF (`CH_CTRL[3]`, `IRQ_CTRL[0]`, status in `IRQ_STAT[0]`).
- Timer IRQ (`IRQ_CTRL[1]`, status in `IRQ_STAT[1]`).
- **No DMA error NMI** (not implemented).

### 2.10 DMA error handling
> **⚠ Not in rev. D.** When DMA encounters an error or timeout, the sound card must latch the error, enter an error state, and signal it (IRQ/NMI). Currently `dma_err_i` aborts the read cleanly without latching an error flag or asserting an error interrupt.

---

## 3. Registers

### 3.1 Global & Mixer registers

![Rev. D: Global & Mixer Registers Map](gen/ms2d_global_map.svg)

*Figure 1 — Rev. D: Global & Mixer Registers Map*

**Table 1 — Rev. D: Global & Mixer Registers Map**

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


### 3.2 Channel registers
Base addresses: channel 0 = `0x20`, channel 1 = `0x30`, channel 2 = `0x40`, channel 3 = `0x50`. Each channel has 16 registers.

![Rev. D: Channel Registers Map (Base 0x20/0x30/0x40/0x50)](gen/ms2d_channel_map.svg)

*Figure 2 — Rev. D: Channel Registers Map (Base 0x20/0x30/0x40/0x50)*

**Table 2 — Rev. D: Channel Registers Map (Base 0x20/0x30/0x40/0x50)**

| Offset | Name | Description |
| --- | --- | --- |
| `0x00` | <a id="CTRL"></a>**CTRL** | — |
| `0x01` | <a id="START_0"></a>**START_0** | — |
| `0x02` | <a id="START_1"></a>**START_1** | — |
| `0x03` | <a id="START_2"></a>**START_2** | — |
| `0x04` | <a id="END_0"></a>**END_0** | — |
| `0x05` | <a id="END_1"></a>**END_1** | — |
| `0x06` | <a id="END_2"></a>**END_2** | — |
| `0x07` | <a id="LOOP_0"></a>**LOOP_0** | — |
| `0x08` | <a id="LOOP_1"></a>**LOOP_1** | — |
| `0x09` | <a id="LOOP_2"></a>**LOOP_2** | — |
| `0x0A` | <a id="VOL_L"></a>**VOL_L** | — |
| `0x0B` | <a id="VOL_R"></a>**VOL_R** | — |
| `0x0C` | <a id="STEP_0"></a>**STEP_0** | — |
| `0x0D` | <a id="STEP_1"></a>**STEP_1** | — |
| `0x0E` | <a id="STEP_2"></a>**STEP_2** | — |
| `0x0F` | <a id="STATUS"></a>**STATUS** | — |

**CTRL** (`0x00`)

| Field | Bits | Width | Description |
| --- | --- | --- | --- |
| <a id="EXT_ENABLE"></a>**EXT_ENABLE** | [4] | 1 | Use external RX input as channel source |
| <a id="IRQ"></a>**IRQ** | [3] | 1 | IRQ on EOF |
| <a id="16BIT"></a>**16BIT** | [2] | 1 | 16-bit samples |
| <a id="LOOP"></a>**LOOP** | [1] | 1 | Loop |
| <a id="PLAY"></a>**PLAY** | [0] | 1 | Play |

**START_0** (`0x01`)

| Field | Bits | Width | Description |
| --- | --- | --- | --- |
| <a id="ADDR_0"></a>**ADDR_0** | [7:0] | 8 | Start address [7:0] |

**START_1** (`0x02`)

| Field | Bits | Width | Description |
| --- | --- | --- | --- |
| <a id="ADDR_1"></a>**ADDR_1** | [7:0] | 8 | Start address [15:8] |

**START_2** (`0x03`)

| Field | Bits | Width | Description |
| --- | --- | --- | --- |
| <a id="ADDR_2"></a>**ADDR_2** | [7:0] | 8 | Start address [23:16] (commits START) |

**END_0** (`0x04`)

| Field | Bits | Width | Description |
| --- | --- | --- | --- |
| <a id="ADDR_0"></a>**ADDR_0** | [7:0] | 8 | End address [7:0] |

**END_1** (`0x05`)

| Field | Bits | Width | Description |
| --- | --- | --- | --- |
| <a id="ADDR_1"></a>**ADDR_1** | [7:0] | 8 | End address [15:8] |

**END_2** (`0x06`)

| Field | Bits | Width | Description |
| --- | --- | --- | --- |
| <a id="ADDR_2"></a>**ADDR_2** | [7:0] | 8 | End address [23:16] (commits END) |

**LOOP_0** (`0x07`)

| Field | Bits | Width | Description |
| --- | --- | --- | --- |
| <a id="ADDR_0"></a>**ADDR_0** | [7:0] | 8 | Loop address [7:0] |

**LOOP_1** (`0x08`)

| Field | Bits | Width | Description |
| --- | --- | --- | --- |
| <a id="ADDR_1"></a>**ADDR_1** | [7:0] | 8 | Loop address [15:8] |

**LOOP_2** (`0x09`)

| Field | Bits | Width | Description |
| --- | --- | --- | --- |
| <a id="ADDR_2"></a>**ADDR_2** | [7:0] | 8 | Loop address [23:16] (commits LOOP) |

**VOL_L** (`0x0A`)

| Field | Bits | Width | Description |
| --- | --- | --- | --- |
| <a id="VOL_L"></a>**VOL_L** | [7:0] | 8 | Channel left volume (default 0xFF) |

**VOL_R** (`0x0B`)

| Field | Bits | Width | Description |
| --- | --- | --- | --- |
| <a id="VOL_R"></a>**VOL_R** | [7:0] | 8 | Channel right volume (default 0xFF) |

**STEP_0** (`0x0C`)

| Field | Bits | Width | Description |
| --- | --- | --- | --- |
| <a id="FRAC_0"></a>**FRAC_0** | [7:0] | 8 | Step fraction [7:0] |

**STEP_1** (`0x0D`)

| Field | Bits | Width | Description |
| --- | --- | --- | --- |
| <a id="FRAC_1"></a>**FRAC_1** | [7:0] | 8 | Step fraction [15:8] |

**STEP_2** (`0x0E`)

| Field | Bits | Width | Description |
| --- | --- | --- | --- |
| <a id="INT"></a>**INT** | [7:0] | 8 | Step integer (commits STEP) |

**STATUS** (`0x0F`)

| Field | Bits | Width | Description |
| --- | --- | --- | --- |
| <a id="POS_HI"></a>**POS_HI** | [7:4] | 4 | Position high nibble [39:36] |
| <a id="EOF"></a>**EOF** | [1] | 1 | EOF |
| <a id="PLAYING"></a>**PLAYING** | [0] | 1 | Playing |


---

## 4. Programming example

```asm
; Channel 0: play a 44000 Hz sample with loop
ld a, %00001011       ; play + loop + IRQ on EOF (8-bit samples)
ld (0x20), a          ; CH_CTRL

; Start address = 0x100000
ld a, 0x00
ld (0x21), a
ld a, 0x00
ld (0x22), a
ld a, 0x10
ld (0x23), a

; End address = 0x100FFF
ld a, 0xFF
ld (0x24), a
ld a, 0x0F
ld (0x25), a
ld a, 0x10
ld (0x26), a

; Loop = 0x100000
ld a, 0x00
ld (0x27), a
ld a, 0x00
ld (0x28), a
ld a, 0x10
ld (0x29), a

; Volume L / R = max
ld a, 0xFF
ld (0x2A), a
ld a, 0xFF
ld (0x2B), a

; Step = 44000/48000 ≈ 0.91667 (8.16) = 0xEAAB
ld a, 0xAB
ld (0x2C), a
ld a, 0xEA
ld (0x2D), a
ld a, 0x00
ld (0x2E), a

```

---

## 5. What differs from rev. A

### ✔ Improved by rev. D

| Aspect | Rev. A | Rev. D |
| --- | --- | --- |
| Sample format | 16-bit only | **8/16-bit selectable** |
| Wishbone master | 16-bit | **8-bit** (for 8-bit system) |
| Volume location | `CH_CTRL[7:4]/[3:0]` (4+4, scaled) | **`+A`/`+B` (8-bit each) + mixer block `0x10–0x1D**` |

### ✔ Simplified by rev. D

| Aspect | Rev. A | Rev. D |
| --- | --- | --- |
| Frequency | 96 kHz | 48 kHz (neutral) |
| Ping-pong | yes | **no** |
| Loop | `LOOP_START` + `LOOP_END` | **`LOOP` (1 point)** |
| Step | 16.16 | **8.16** |
| Timer | `TIMER_VAL` + `TIMER_CTRL` | **`TIMER_LO` (`0x02`) / `TIMER_HI` (`0x03`)** |
| Status | error / DMA / EOF / timer | **EOF / playing per channel (`0x01`)** |

### ⚠ Not in rev. D

| Feature | Why desirable |
| --- | --- |
| **DMA error handling** | Latch error state and signal IRQ/NMI on DMA error/timeout. |
| `LOOP_START` / `LOOP_END` | 2-point loop is more flexible than 1-point. |
| `PINGPONG` | Ping-pong is useful for some samples. |
| `DMA_ERR_CLR` | Clear DMA error flags. |
| `TIMER_CTRL` | Separate timer control register. |

---

## 6. Open questions

1. **DMA error handling** — desirable to return. This is a stability element, not a feature. *TBD.*
2. **8 channels** — option, not required. *TBD.*
3. **Ping-pong** — option. *TBD.*
4. **`LOOP_START` / `LOOP_END**` — option. *TBD.*

---

*End of document.*

