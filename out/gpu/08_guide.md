# LX-GPU: How a Programmer Makes the Graphics Coprocessor Work

## Introduction: Why a Separate Chip for Drawing at All

Inside Aleste LX sits a Z80 processor that can add numbers, test conditions, and jump to addresses. All well and good, but there is one problem: drawing graphics on screen with the Z80 alone is like trying to paint a picture by counting every grain of sand by hand. The screen is 320×200 pixels, and if each pixel is one byte, then one frame requires walking through 64 thousand bytes. And you want at least 30 frames per second. A 16 MHz Z80 simply cannot keep up: it would do nothing but copy bytes into video memory, and there would be no time or energy left for game logic.

That is why Aleste LX has the **LX-GPU** — a small separate processor specially trained to draw. It does not replace the Z80; it works alongside it. The Z80 says, "draw these hundred sprites at these coordinates," and the GPU figures out how to do it quickly and correctly.

The central idea is that **the GPU is not a rigid chip that can do only one operation**. It is a full-fledged programmable processor with its own instruction set, its own program memory, and its own logic. It is simply a processor tuned for one task — working with pixels. And it is the programmer who decides what this processor will do at any given moment: draw sprites, fill the background, rotate an image, or do something else we have not thought of yet.

---

## Part 1. What the GPU Itself Can Do: The Core and Its Instructions

### 1.1. The Core Is a Small but Real Processor

Inside the LX-GPU is a compute core. It is 16-bit, meaning it works with numbers from 0 to 65535 (or −32768 to 32767 for signed numbers) in a single operation. The core has:

- **32 general-purpose registers** (R0…R31) — like 32 pockets, each holding one 16-bit number. For example, R5 can hold an X coordinate, R6 a Y coordinate, R7 the address of a sprite texture.
- **An arithmetic-logic unit (ALU)** — the part that actually computes. It can add, subtract, multiply, perform logical operations (AND, OR, XOR), and shift bits right.
- **Flags** — four bits that remember the result of the last operation: whether the result was zero (Z), whether it was negative (N), whether there was a carry (C), whether there was an overflow (V). Flags let the core make decisions: "if the result is not zero, jump there."
- **A loop counter** — a special register that lets a single instruction repeat a block of code a given number of times without spending cycles on decrement and conditional branch.

![Microcore architecture](images/lx-gpu-architecture.webp)

### 1.2. One Instruction — 32 Bits, Four Formats

Each GPU instruction is exactly 32 bits, i.e. one 32-bit word. The format is fixed: bits are in their places, which greatly simplifies decoding.

![INSTRUCTION · 32 BIT](gen/insn.svg)

*Figure 1 — INSTRUCTION · 32 BIT*


Two bits at the start of the word (J and I) tell which of four classes the instruction belongs to:

1. **REG-REG** (J=0, I=0) — an operation between two registers. For example, "add R3 and R7, put the result in R5." The word has an ALU_OP field (which operation), a DST_CODE field (where to write), a SRC field (where to take the second operand), plus COND (under what condition to execute), WRITE (whether to write the result), and F (whether to update flags).
2. **REG-IMM11** (J=1, I=1) — an operation between a register and a small constant. Instead of a second register, the word holds an 11-bit number (from −1024 to 1023 or from 0 to 2047, depending on the SX bit — signed or unsigned extension). For example, "add 100 to R2."
3. **LDI16** (J=0, I=1) — load a 16-bit constant into a register. The IMM16 field holds the number itself, DST_CODE — where to put it. This is the simplest and most frequent instruction: "put 0x0400 into R4."
4. **CONTROL** (J=1, I=0) — control instructions: jumps (JMP), subroutine calls (CALL), returns (RET), halt (HALT), interrupt (IRQ), cache flush (FLUSH). Instead of ALU_OP they have CTRL_OP, and instead of the second operand — a 12-bit address (ADDR) or a register number (if R=1, this is an indirect jump JMPR).

> **Note.** For the exact instruction names and bit fields, see the GPU ISA document; this text describes only the principle of splitting into four classes by bits J and I.

### 1.3. Flags and Conditions — How the Core Makes Decisions

After each instruction with bit F=1, the core updates flags Z, N, C, V. And every instruction has a COND field — 4 bits that say, "execute this instruction only if the condition is true." The conditions are standard, as in ARM processors: "if equal," "if not equal," "if greater," "if less," "if carry," and so on. If the condition is false, the instruction does nothing — it does not write to a register, does not touch ports, does not update flags. This allows compact code without extra branches.

For example, to test whether a pixel is zero (i.e. transparent), you can do: `OR R2, R2` (this sets flag Z if R2 is zero), and the next instruction — `JMP.EQ skip` (jump if Z=1). That is exactly how the classic transparency check works.

### 1.4. Loops: One Instruction Instead of Ten

A normal assembly loop looks like this: "decrement the counter, check whether it is zero, if not zero — jump back." That is three instructions per iteration, each costing a cycle. In the LX-GPU there is an L (loop) bit in every instruction. If L=1, then after executing the instruction the core itself decrements the loop counter (LOOP_CNT) and, if it is not yet zero, jumps to the address stored in LOOP_TGT. So the whole loop is one instruction with an L prefix. This is a huge cycle saving, and that is why in the screen-fill example the loop is exactly one line of code.

Important: the L bit is forbidden on control instructions (CONTROL), because a loop makes no sense there. The assembler checks this.

### 1.5. Multiplication and Upper Bits

The ALU has a MUL operation. It multiplies two 16-bit numbers and produces a 32-bit result. The low 16 bits go to the destination register, and the high 16 bits go to a special system register MHI. This is needed for fixed-point arithmetic: for example, when scaling a sprite, coordinates are stored as 16 bits of integer part and 16 bits of fractional part, and multiplication lets you multiply such numbers while preserving precision.

### 1.6. Shifts and How to Get a Left Shift

The LX-GPU instruction set has only **right** shifts: ROR (rotate right), SHR (logical shift right), and SAR (arithmetic shift right). There is no separate opcode for a left shift (SHL/ROL) — but that is not a problem, because a left shift is easily obtained from the existing operations.

- **ROR** is a cyclic rotation. Rotating right by 15 is equivalent to rotating left by 1, rotating right by 8 swaps bytes. So ROR with the right number gives a full left rotate.
- **SHR** is a logical shift right. If you need a logical multiply by a power of two (left shift without carry), you can get it via ROR followed by a mask, or via repeated `ADD R, R` (adding a number to itself is a left shift by 1).
- **SAR** is an arithmetic shift right, for signed numbers.

Shifts work with a number from 0 to 15. If you try to shift by 16 or more, the number "wraps" modulo 16 — i.e. a shift by 16 equals a shift by 0, a shift by 17 equals a shift by 1, and so on. This is normative behavior, and it must be taken into account when writing microcode. Also, these shifts do not update the carry flag C — unlike many other processors.

---

## Part 2. Pixel Channels: How the GPU Works with Memory Without Knowing the Pixel Width

### 2.1. The Problem: Pixels Have Different "Thickness"

In graphics, a pixel can occupy a different number of bits. In 1 bpp mode (black and white) one pixel is one bit, and one 16-bit word holds 16 pixels. In 2 bpp — 8 pixels per word. In 4 bpp — 4 pixels. In 8 bpp — 2 pixels. In 16 bpp — 1 pixel per word. If the GPU programmer had to compute for himself which bit of which word holds the needed pixel, that would be very tedious and slow work: shifts, masks, checks. And most importantly — the same algorithm (e.g. drawing a sprite) would have to be written separately for each format.

The LX-GPU solves this elegantly: **the programmer works not with addresses and bits, but with the ordinal number of the pixel on screen**. This number is called the index. The core says, "read pixel number 12345" or "write pixel number 54321." And a special hardware block — the **pixel channel** — itself translates this number into a word address in memory and a position inside the word, itself unpacks or packs the bits, and itself advances the pointer by the needed step.

### 2.2. How a Channel Is Built

A channel is a set of four registers (actually one MODE_PAGE register and three registers IDX, IDXH, STEP, but to the programmer it looks like four ports):

![CHANNEL MODE_PAGE (11 bits: MODE[2:0] + PAGE[7:0])](gen/channel_mode_page.svg)

*Figure 2 — CHANNEL MODE_PAGE (11 bits: MODE[2:0] + PAGE[7:0])*


- **MODE_PAGE** — holds two parameters: the pixel format (MODE) and the memory page number (PAGE). The format says how many bits per pixel (1, 2, 4, 8, or 16 bpp), and the page is the upper 8 bits of the 24-bit address. All memory is divided into 256 pages of 128 KB each, and the page is selected by this register.
- **IDX and IDXH** — a 19-bit pixel index. The low 15 bits (IDX) are the word number in the page, and the low 4 bits (IDXH) are the pixel position inside the word. Together they form the full pixel number.
- **STEP** — the step by which the index is incremented after each read or write. The step is also 19-bit, i.e. it can be fractional. For example, if the step is 1, we go through pixels sequentially. If the step is 2, we skip every second pixel (needed for scaling). If the step is negative, we go backward (needed for mirroring).

When the core reads from the DATA port (a special port connected to the channel), the channel takes the current index, translates it into a word address, checks whether this word is in the channel cache (see below), unpacks the needed pixel, and gives it to the core. After that the index is automatically incremented by STEP. When the core writes to the DATA port, the reverse happens: the channel packs the pixel into a word, writes it to the cache (and to memory if the cache is dirty), and again increments the index.

> **Do not confuse.** `MODE` in `MODE_PAGE` is the **internal channel format** (1 = 8 bpp, etc.). The framebuffer format that the Z80 passes in `GpuClientArgs.fb_fmt` is `P3dFbFormat` (`p3d_abi.h`): `P3D_FB_FMT_8BPP = 0`, `P3D_FB_FMT_16BPP = 1`, `P3D_FB_FMT_4BPP = 2`, `P3D_FB_FMT_2BPP = 3`, `P3D_FB_FMT_1BPP = 4`. These are different things: `MODE` selects the channel format, `fb_fmt` is the framebuffer format in the ABI.

### 2.3. The Cache: Why the Channel Hardly Touches Shared Memory

Each channel has its own cache. It stores a **tag** (word address), **data** (16-bit word), a **page number**, and two service bits — **valid** (data is valid) and **dirty** (data has been modified and not yet written to memory).

How it works. When a channel accesses a pixel, it first translates the pixel index into a word address. Then it compares this address with the tag stored in the cache. If the tag matches — it is a **hit**: the word is already in the cache, the channel takes it from there without touching shared memory. If the tag does not match — it is a **miss** (or **false**): the channel loads the needed word from memory into the cache, replacing the old contents (and if the old word was dirty, it is first written back to memory), and only then works with the pixel.

This describes reading. Writing is simpler: the word is not read from memory before writing. The channel immediately occupies a cache entry and remembers which nibbles of the word were changed; the old dirty word goes to the shared write buffer and is written to memory in the background while the channel does not wait. Details are in the GPU Cache section.

Why this is needed. Imagine drawing a sprite in 8 bpp mode. One word holds two pixels. When we read the first pixel, the channel loads the word from memory into the cache and unpacks the needed byte. When we read the second pixel, it turns out to be in the same word, the tag matches — hit, and the channel takes it straight from the cache. And since we walk along the row sequentially, almost every second pixel hits the cache. In 4 bpp mode 4 out of 4 pixels hit the cache, in 2 bpp — 8 out of 8, in 1 bpp — 16 out of 16. That is, the fewer bits per pixel, the less often the channel goes to shared memory.

**FLUSH is needed not after every word, but only at the end of the whole operation.** When we draw a line or a sprite, we walk through pixels, and the cache tag changes as we go. At the end of the operation it may turn out that the last (or next-to-last) pixel remained in the cache but has not yet been written to memory — it is dirty. If we simply stop, that pixel is lost. Therefore, at the end of the drawing function, **one FLUSH** is done for the specific channel — it writes all dirty words from the cache to memory and clears the dirty flag. That is exactly how it is written in the examples: `FLUSH 2` at the end of sprite drawing, `FLUSH 1` at the end of filling. One FLUSH per whole operation, not per word.

### 2.4. What Channels Exist and What They Do

The LX-GPU has **four channels**: CH0, CH1, CH2, CH3. They have **no fixed purpose** — they are universal memory access streams, and the programmer decides what each of them will do. The only convention concerns CH0: after a START operation this channel is automatically configured to read 16-bit words from the memory cell the Z80 specified. Through it the bootloader reads and loads the program itself into ROM. But once the program is running, it can reconfigure CH0 to anything.

How channels are usually used (this is an example, not a rigid rule):

- **CH0** — sprite data stream: coordinates, colors, rotations, scales. The program reads this stream word by word and parses the parameters.
- **CH1** — input graphics stream: sprite images, textures.
- **CH2** — the buffer the screen is rendered into.
- **CH3** — anything: stencil buffer, clipping buffer, deformation buffer (where screen coordinate offsets come from), a second source for a two-source-to-one-result operation, and so on.

But nobody forces you to do exactly that. You can, for example, hardcode coordinates and addresses right in the microprogram, and use all four channels to blend four layers or to process audio samples. You can use the same channel for both reading and writing if you need transparency (read the old pixel, check whether it is non-zero, and write the new one). Everything is determined by how the program configures the channel registers and in what order it reads and writes DATA. No rigid roles — just four fast smart streams and complete freedom for the programmer.

### 2.5. Why This Is Convenient

The main advantage of this scheme: **the same algorithm works with any pixel format**. The programmer writes a loop that reads a pixel from one channel (e.g. CH1), does something with it, and writes to another channel (e.g. CH2). And this loop works equally well for 1 bpp and for 16 bpp. All the work of unpacking, packing, masking, and caching is taken over by the channel hardware. The core does not even know how many bits per pixel — it simply says "pixel number N" and gets or writes a value.

That is why the documentation says: "Screen coordinates inside, addresses outside invisible. The CPU says 'draw at (x, y)'; the port turns the pixel index into a word address."

---

## Part 3. How the Z80 Launches the GPU: Packets, Bootloader, and Registers

### 3.1. Two Processors, One Memory

The Z80 and the LX-GPU work with the same RAM. This is important: the GPU does not have its own separate video memory in the sense that a classic VDP has. It reads and writes shared memory, and a special bus arbiter decides who gets access at any moment. The display controller has the highest priority (so the picture does not tear), and the Z80 and GPU share the remaining time. Thanks to the channel cache, the GPU accesses memory less often, and the Z80 barely feels the contention.

At the same time, **the framebuffers are separate banks** (SBANK 2 — visible, SBANK 3 — hidden), although in the same address space. Scene tables are recommended to be placed in **SBANK 1**. The Z80 passes the back-buffer bank number in `SysArgs.fb_page` (`p3d_abi.h`), and the table bank number in `SysArgs.table_page`.

### 3.2. A Packet Is a Header and, Possibly, Arguments

For the GPU to do something, the Z80 must prepare a **packet** in memory. It is important to distinguish two kinds of packets here.

**The boot packet** (for loading microcode into ROM) is **three 16-bit header words**, immediately followed by the microcode itself (32-bit instructions split into pairs of 16-bit words: low first, then high):

- **First word** — size: how many 16-bit words of microcode to load (`load_words`).
- **Second word** — address: where in the GPU's internal program memory (ROM) to put this microcode (`load_addr`).
- **Third word** — start address from which to execute the program (`entry_addr`).

The bootloader reads the first word, learns the size, reads the second word, learns the address, and then simply copies the needed number of words from memory into ROM and jumps to `entry_addr`. No packet types, no kind, no END/CODE/RUN — only "how many," "where," and "start from where."

If you need to just run already-loaded microcode without copying it again, it is enough to put zero in the first word (`load_words = 0`). The bootloader sees there is nothing to copy and immediately jumps to `entry_addr` (the third word).

**The shader call packet** is the same three-word header plus `GpuArgs` (24 bytes = 12 words), see `GpuShaderPacket` in `p3d_abi.h`:

```c
typedef struct {
    uint16_t load_words;   // 8 (for GpuClientArgs) or 12 (for GpuArgs)
    uint16_t load_addr;    // 0x0FE0 — argument window in ROM
    uint16_t entry_addr;   // 0x0020 + shader_id
    GpuArgs  args;         // 24 bytes = 12 words
} GpuShaderPacket;
```

When calling a shader, `load_words = 8`, `load_addr = 0x0FE0`, `entry_addr = 0x0020 + shader_id`: the bootloader copies `GpuClientArgs` (16 bytes = 8 words) into the window `0x0FE0..0x0FE7` and jumps to the shader vector. `SysArgs` (8 bytes = 4 words) is filled separately (Screen Manager) at `0x0FE8..0x0FEB`. The full `GpuArgs` occupies `0x0FE0..0x0FEB` (12 words = 24 bytes).

### 3.3. The Bootloader Is a Microprogram That Always Sits in ROM

The GPU has a ROM of 4096 words (i.e. 4096 32-bit instructions). Program memory map:

- **0x0000–0x001F** — bootloader (32 words);
- **0x0020–0x003F** — shader vector table (32 words; vector 0 is `SH_NOP`/`epilogue_done`, vectors 1–31 are entry points);
- **0x0040–0x0FDF** — core library and user shaders;
- **0x0FE0–0x0FFF** — argument window (32 words; `GpuArgs` occupies 0x0FE0..0x0FEB).

The bootloader is protected: if a program tries to write to ROM at an address below `load_limit` (the `GpuFwDesc.load_limit` field, usually `0x0020`), the GPU halts with an error. This is done so that a corrupted packet cannot destroy the bootloader. The vector table (0x0020–0x003F) may also be protected, depending on the `load_limit` value.

When the Z80 wants to launch the GPU, it does the following:

1. **Puts the packet in memory.** For example, at address 0x940000. The packet contains the header and, if needed, microcode or `GpuArgs`.
2. **Writes the packet address into the GPU registers.** The GPU has host-side registers: a start address (24 bits), a COMMAND register (0x03), and a STATUS register (0x04).
3. **Raises the start bit.** This can be done via the COMMAND register. On this signal the hardware itself configures CH0 to the packet address: PAGE = address[23:16], IDX = address[15:1] (word index in the page), MODE = 16 bpp (one word = one pixel), STEP = +1. And runs the bootloader from ROM address 0.

Then the bootloader reads the packet words via `MOV Rn, DATA0` (DATA0 is the CH0 port). Each read automatically advances the pointer to the next word. The first word gives the size, the second gives the address. The bootloader writes the address to ROMA, and then in a loop copies the instructions: reads the low word, writes it to ROML, reads the high word, writes it to ROMH. Writing to ROMH stores the 32-bit word in ROM and increments ROMA. When all words are copied, the bootloader does a JMP to `entry_addr` and hands control to the microprogram.

### 3.4. What Else You Need to Know About Packets

The packet contains no service information other than the header (size, load address, start address) and, for a shader call, `GpuArgs`. No checksums, no bounds checks, no relocation. The host is responsible for the size being correct, the address not encroaching on the protected area (below `load_limit`, usually 0x0020) and not going beyond ROM. If you try to write microcode to an address below `load_limit`, the hardware blocks the write and halts the GPU with an error — this is the only built-in protection.

### 3.5. How a Microprogram Finishes

A microprogram launched by the bootloader must finish itself with the following sequence:

```
FLUSH 0xF     ; write back all dirty words (bit i of the mask = channel i)
IRQ   code    ; optional: raise an interrupt with a code
JMP   0x0020  ; jump to vector 0 (SH_NOP / epilogue_done)
```

Important: FLUSH must come **before** IRQ and the jump to vector 0. If a dirty word is not written back, it is lost when the host reads memory. This is one of the typical mistakes. Also, FLUSH is done **once at the end of the whole operation** for each channel that wrote to memory — not after every word. The examples show this: `FLUSH 2` at the end of sprite drawing (channel CH2 is the destination), `FLUSH 1` at the end of filling (channel CH1). If the microprogram wrote to several channels, at the end a FLUSH is done for each of them, e.g. `FLUSH 0xF` — flush all four channels.

Vector 0 (`0x0020`) is `SH_NOP`/`epilogue_done`: a safe return point that the microprogram jumps to after finishing. It is the jump to it (not "just HALT") that signals to the host that the operation is complete.

---

## Part 4. From Theory to Practice: What a Real Program Looks Like

### 4.1. Example 1: Filling the Screen with One Color

Suppose the Z80 wants to fill 256 bytes with the value 0x5A at address 0x800000 in 8 bpp mode. Here is the microprogram for the GPU (file fill.asm):

```asm
.org 0x20                        ; ROM address (0..31 are occupied by the bootloader)

        ; 1. Configure channel 1 (where we write)
        LDI     R5, #0x0180      ; high byte 01 = 8 bpp mode (internal channel MODE), low byte 80 = page 80h
        MOV     PAGE1, R5        ; write mode and page to channel 1
        LDI     R5, #1
        MOV     STEP1, R5        ; step = +1 pixel after each write
        MOV     IDXH1, #0        ; high part of the index = 0
        MOV     IDX1, #0         ; start from the beginning of the page

        ; 2. Prepare the color and the hardware loop
        LDI     R2, #0x005A      ; what we fill with (byte 5Ah)
        LDI     R1, #256         ; how many pixels to fill
        LDI     R3, #0x002B      ; address of the fill_loop instruction
        MOV     LOOP_TGT, R3     ; loop target
        MOV     LOOP_CNT, R1     ; repeat counter

        ; 3. The loop itself is ONE instruction!
fill_loop:
        L MOV   DATA1, R2        ; write a byte to channel 1, the pointer advances by itself,
                                 ; and the L prefix runs the loop 256 times

        ; 4. Finish
        FLUSH   1                ; flush channel 1 cache to memory
        HALT                     ; stop
```

Note: the whole fill loop is one line `L MOV DATA1, R2`. No decrement of the counter and no conditional branch inside the loop — the hardware loop counter with the L flag does that. And once again: `01` in `MODE_PAGE` is the **internal channel `MODE`** (1 = 8 bpp), not `GpuClientArgs.fb_fmt` (`P3dFbFormat`: 0 = 8 bpp).

### 4.2. Example 2: Drawing a 16×16 Sprite with Transparency

Now a more complex example. There is a 16×16 pixel sprite at address 0x0400, and a 320×200 screen with base 0x0800. We need to draw the sprite at coordinates (100, 100), treating pixels with value 0 as transparent (color key).

```asm
.org 0x20
        ; --- Channel 0: source (16x16 sprite at 0x0400) ---
        LDI     R5, #0x0100      ; FMT=1 (8bpp), PAGE=0
        MOV     PAGE0, R5
        LDI     R5, #1           ; STEP0 = 1 pixel
        MOV     STEP0, R5
        MOV     IDXH0, #0
        LDI     R4, #0x0400      ; IDX0 = 0x0400
        MOV     IDX0, R4

        ; --- Channel 1: screen 320x200 (base 0x0800) ---
        LDI     R5, #0x0100      ; FMT=1 (8bpp), PAGE=0
        MOV     PAGE1, R5
        LDI     R5, #1           ; STEP1 = 1 pixel
        MOV     STEP1, R5
        MOV     IDXH1, #0

        ; --- Set up coordinates and the hardware loop ---
        LDI     R3, #0x8564      ; (X=100, Y=100) -> 0x0800 + 100*320 + 100
        LDI     R6, #320         ; screen width
        LDI     R1, #16          ; outer counter: 16 rows
        LDI     R0, #16          ; sprite width: 16 pixels
        LDI     R4, #0x0034      ; address of col_loop
        MOV     LOOP_TGT, R4

row_loop:
        MOV     R7, R3           ; R7 = current pixel index in the row
        MOV     LOOP_CNT, R0     ; run the hardware loop for 16 pixels

col_loop:
        MOV     R2, DATA0        ; read a sprite pixel
        OR      R2, R2           ; check for transparency (0)
        JMP.EQ  skip_pixel       ; if 0 — skip the write
        MOV     IDX1, R7         ; set the destination index
        MOV     DATA1, R2        ; write the opaque pixel
skip_pixel:
      L ADD     R7, #1           ; end of loop body (L prefix!) -> back to 0x034

        ADD     R3, R6           ; next screen row (R3 += 320)
        SUB     R1, #1           ; decrement the row counter
        JMP.NE  row_loop         ; repeat 16 rows

        FLUSH   1                ; flush channel 1 (destination) cache to RAM
        HALT
```

Several important points are visible here:

- **No manual address arithmetic.** Neither DATA0 (where we read from) nor ROMA (where we write to) needs to be manually incremented in the loop — both ports advance by themselves on access. `IDX1` is the **pixel index**, not a word address; the channel itself translates it into an address.
- **Self-protection.** If the packet header specifies an address below `load_limit` (usually 0x0020), the hardware instantly blocks the write to ROMH and halts the GPU with an error.
- **Transparency via color key.** A pixel with value 0 is not written, and the old color remains on screen. This is the classic technique, which works without any alpha blending.

### 4.3. Example 3: Scaling and Rotating a Sprite

All geometry is done on the core in 32-bit fixed-point arithmetic (16 bits of integer part + 16 bits of fractional part). It looks like this:

1. **Math on the core (ADD / ADC / MUL):**
   - Add the fractional parts of the coordinates: `ADD R_frac, R_step_frac !f`.
   - Add the integer parts with carry: `ADC R_int, R_step_int`.
   - Compute the linear pixel index in the frame: multiply the integer Y coordinate by the screen width and add X (`MUL` + `ADD`).
2. **Hardware magic in the channel (IDX → DATA):**
   - The program simply puts the ready-made pixel ordinal into the channel register (`MOV IDX0, R_index` for CH0, `MOV IDX1, R_index` for CH1, etc.) and reads/writes the color (`MOV R_pix, DATA0` for CH0, `MOV R_pix, DATA1` for CH1, etc.).
   - After that the algorithm does not care at all how many bits per pixel are in this buffer — 1, 2, 4, 8, or 16.
   - The channel address generator itself translates the pixel number into the address of a 16-bit word in RAM and computes the bit mask of the needed pixel inside that word.
   - If this word is already in the channel cache (and during a sequential walk along a row that almost always happens), the channel does not even go to shared memory — it instantly unpacks or inserts the pixel right in the cache.

That is why the same rotation or scaling code works with a texture of any bit depth without a single change in the algorithm: the program deals exclusively with geometry and color, while the channel hardware takes care of bit packing, masking, and caching.

### 4.4. The "Data as Code" Trick: LDI + RET

There is one more elegant trick that lets you do without parsing structures at all. The idea is that the LDI16 instruction has a 16-bit constant in the low bits and an opcode in the high bits. If the Z80 changes only the low 16 bits and leaves the high bits unchanged, it can "update" sprite parameters simply by writing new numbers to memory.

It looks like this. The Z80 forms in memory, for each sprite, a tiny block of several LDI instructions terminated by a RET:

```asm
sprite_0:
    LDI R0, #120        ; X = 120 (the Z80 changes only the low 16 bits of this word)
    LDI R1, #85         ; Y = 85
    LDI R2, #0x0400     ; address of the sprite graphics
    RET                 ; return to the main drawing loop
```

In each frame the Z80 does not touch the high words with opcodes — it simply updates the low 16-bit halves with coordinates and sends the whole buffer as one packet into the GPU's internal program memory (ROM). The main program does `CALL sprite_0` → the registers instantly load the needed parameters at one cycle per value → `RET` returns control to the blitter, which immediately draws the sprite, then calls `CALL sprite_1`, and so on.

What this gives:

- **No parsing or unpacking of structures** — the data "loads itself" into the needed registers at maximum pipeline speed.
- **Full unloading of the external bus and channels** — CH0 is not busy reading the object list and is freed for textures or masks, and there are no accesses to shared RAM for parameters at all.

Of course, for huge object lists a classic streaming channel is more convenient, but for dynamic sprite scenes this trick works almost for free and gives a noticeable speedup.

---

## Part 5. Why Batch Processing Is a Salvation for an 8-Bit Processor

When designing a graphics accelerator for an 8-bit computer, there is a temptation to follow the classic "library" path: make a set of functions — "draw a sprite," "draw a line," "print a character" — and call them from the Z80. In practice, for the Z80 such an approach becomes a bottleneck.

Imagine a dynamic game or interface where each frame needs a hundred sprites, a font, and several primitives. If the Z80 has to poke the GPU for every single object, it starts spending precious time not on game logic but on service "noise":

- prepare arguments;
- save its context and registers;
- load parameters into the accelerator ports;
- wait for a small operation to finish and restore the context;
- and repeat this cycle hundreds of times per second.

For an 8-bit processor, constant context switching and small synchronizations per primitive are colossal overhead that eats up the entire gain from hardware acceleration.

**The LX-GPU solution: batch processing.** The LX-GPU has a fundamentally different interaction model — separation into a program stream and a data stream:

1. **The Z80 works as a task dispatcher, not as a nanny for every pixel.** Instead of hundreds of small calls, the Z80 calmly forms in shared memory the tables (`TableDesc` + elements: `Sprite`, `Layer`, `Particle`, etc.) describing the scene: coordinates, sizes, texture addresses, rotation angles.
2. **One launch instead of a hundred.** When the tables are ready, the Z80 writes `GpuArgs` (24 bytes) once per frame (or 2–3 times for different phases — background, sprites, interface) and presses "Start" (`CMD_START`), passing `table`, `first`, `count` — which slice of the table to process.
3. **No context switching.** Then the microprogram inside the LX-GPU itself, in a tight hardware loop, runs through the slice of the table (`SH_SPRITES`, `SH_LAYERS`, etc.), configures the channels, and draws all 100 objects in one pass — without a single Z80 interrupt and without returning control between sprites.

> **Note.** In the current firmware `SH_BUILD_DRAW_LIST` (vector 11) is a stub. The Z80 forms tables directly; there is no separate "display list" that the GPU would build itself yet. `GpuArgs` specifies `table` (directory index of the table), `first` and `count` (slice of elements).

**Freedom of choice: speed or quality.** This model gives the developer one more important advantage — a flexible trade-off between performance and image complexity/quality:

- You can keep a compact permanent library of 3–5 main microprograms inside the 4096 words of ROM and simply feed them table data each frame.
- Or you can load specialized microcode for a specific scene: if the scene has many simple tiles — run the fastest "unrolled" copy loop; if you need to draw a beautiful interface or a vector scene — load a microprogram that draws anti-aliased lines, smooth gradients, or affine distortions. Yes, such an algorithm will do more computation per pixel and run slower than a simple blitter, but the architecture allows implementing it purely in software without a single change in hardware.

In the end the Z80 is completely freed from graphics routine and does what it was created for — game logic, physics, and sound — while the GPU grinds through graphics in batches.

---

## Part 6. What an Ideal Game Frame Looks Like on the LX-GPU

In fact, the most efficient operating scenario for this GPU is exactly the same proven pipeline that was used in software emulation of MSX games on Aleste:

1. **Two screen buffers (Double Buffering).** While the display controller calmly shows the finished first buffer on screen, the LX-GPU in the background draws the next frame into the second buffer, and at the start of the new frame they simply swap roles. The Z80 passes the back-buffer bank number in `SysArgs.fb_page` (`p3d_abi.h`).
2. **Full frame assembly from scratch.** In each frame the microprogram first quickly fills the whole screen with tiles (background) as a stream, and then overlays sprites and objects on top. Thanks to the high speed of block copying and the 16-bit bus with cache, rebuilding the whole screen from scratch turns out to be simpler, faster, and cleaner than fussing with restoring the background under each moving sprite.

**The cost of effects: from "free" to complex.** This model clearly shows the philosophy of balancing speed and complexity:

- **Tile background and ordinary sprites** — the basic, fastest mode: channels step through memory by themselves and pack pixels, the core works at peak bus throughput.
- **Integer scaling (2×, 3×, 4×)** — practically free: we do not need complex fractional math. It is enough to simply repeat the pixel write the needed number of times or set the corresponding integer step (STEP), and the image grows without losing speed.
- **Fractional scaling and rotations (affine transforms)** — we pay in core cycles: here we have to add fractional coordinates in fixed point for each output pixel (ADD / ADC), multiply the coordinate by the texture width (MUL), and manually substitute the new index into the channel (IDX). Per-pixel performance drops proportionally to the amount of computation.
- **Clipping (cutting at screen or window edges)** — we pay with extra checks: there is no hardware coordinate limiter in the channels, so if an object partially goes beyond the buffer bounds, the microcode must itself check whether the coordinates fall within the working area (or pre-crop the sprite rectangle before starting the drawing loop so as not to spend checks on every pixel).

---

## Part 7. Why a 16 MHz Z80 Needed the LX-GPU

People often ask: why did the Z80 need a separate programmable graphics coprocessor at all? The answer comes down to two things.

1. **256 colors per pixel (8 bpp) is an unbearable burden for a bare Z80.** The platform's main working mode was intended to be an honest 256-color mode (1 byte = 1 pixel). For a 320×200 screen that is 64,000 bytes per frame (fits in one 64 KB bank; 320×240 at 8 bpp is 76,800 bytes — no longer fits, see the open issues in the architecture document). Even at 16 MHz the Z80 is physically incapable of redrawing such volumes alone, overlaying transparent sprites, and at the same time running game logic and sound. A 16-bit coprocessor with a cache and automatic pixel stepping is not a luxury here but the only way to "feed" 256-color graphics at a comfortable FPS.
2. **Freedom instead of rails — but at an honest cost in resources.** The main cornerstone of the project is the retro spirit and an honest engineering compromise. We did not want to turn the computer into a modern console and fill the entire FPGA with a giant 3D accelerator, losing the feel of an 8-bit machine. Instead we deliberately shrank the core to a minimum (~3% of the chip), imposing a hard limit on hardware complexity, but giving all the computational freedom to the programmer:
   - **No hardcoded limits:** instead of a fixed number of hardware sprites — an open programmable machine where the effect is limited only by your imagination and the cycle budget per frame.
   - **The true spirit of retro programming:** as in the golden age of 8/16-bit, here again you have to count cycles, invent clever algorithms, trade quality for speed, and squeeze out of modest hardware what it seemingly cannot do.

---

## Part 8. LX-GPU vs. Classic MSX VDP: A Paradigm Shift

In a classic MSX video processor (VDP) everything is rigid:

- It has its own isolated video memory (VRAM), where sprite tables, pattern tables, and color tables sit in strictly designated places.
- A hardware automaton itself goes into these tables, rigidly interprets the bytes by a template, and outputs sprites on screen (no more than 4 or 8 per line, fixed size 8×8 or 16×16).
- The Z80 processor is forced each frame to push new coordinates and sprite numbers into this closed video memory through slow I/O ports.

In the LX-GPU everything is different:

1. **Tables live in ordinary shared memory.** No closed VRAM and no slow transfer through ports. The Z80 changes coordinates, colors, sizes, and sprite numbers right in its ordinary RAM — exactly as with any program variables.
2. **Sprites are drawn in software, but by the LX-GPU itself.** The Z80 simply puts the tables (`TableDesc` + `Sprite`/`Layer`/`FrameDesc`) into memory and gives a short command "Do it" (`GpuArgs` + `CMD_START`). Then the microprogram inside the LX-GPU itself reads the table slice, takes the graphics, and draws it into the framebuffer.
3. **A conscious compromise in favor of freedom and compactness.** Perhaps in a synthetic peak such software blitting is slightly inferior to a rigid hardware grinder on uniform small sprites. But in exchange the programmer gets complete freedom:
   - Sprites of any size up to 256×256 (`FrameDesc.w/h` — `uint16_t`) and no limit on the number per line.
   - Rotations, scaling, translucency, deformation — all of these are just new algorithms in microcode, not silicon limitations.
   - And with all that, the processor itself occupies a tiny amount of FPGA resources (~3% of the chip).

---

## Conclusion

The LX-GPU is not "another video chip" but a small programmable processor that does exactly what microcode tells it. The Z80 prepares a packet (header: size, load address, start address; for a shader call — plus `GpuArgs`), puts the microcode in memory, pulls START — and then the GPU itself deals with channels, cache, pixels, and geometry. The Z80 programmer is completely freed from graphics routine and does what the 8-bit processor was created for: logic, physics, and sound. And all the power and all the freedom of graphics is in the microcode, which can be changed for each task.

That is why the LX-GPU is simple on the outside but incredibly flexible on the inside.