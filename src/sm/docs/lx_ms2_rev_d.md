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

{{auto:ms2d_global_map}}

### 3.2 Channel registers
Base addresses: channel 0 = `0x20`, channel 1 = `0x30`, channel 2 = `0x40`, channel 3 = `0x50`. Each channel has 16 registers.

{{auto:ms2d_channel_map}}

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

