# Instruction Set Architecture (ISA)

Instructions are 32-bit, fixed-format. The instruction class is determined by field (J, I). Within a class, field `REG_OP` (ALU / CTRL op) determines the operation.

## Instruction Format

The format is fixed; all fields have strict positions. This simplifies decoding: all fields are available combinationally from `insn`.

![INSTRUCTION · 32 BIT](gen/insn.svg)

*Figure 1 — INSTRUCTION · 32 BIT*

**Table 1 — INSTRUCTION · 32 BIT**

| Format | Selector | Description |
| --- | --- | --- |
| <a id="reg-reg"></a>**REG-REG** | `J=0 I=0` | — |
| <a id="reg-imm11"></a>**REG-IMM11** | `J=1 I=1` | — |
| <a id="ldi16"></a>**LDI16** | `J=0 I=1` | — |
| <a id="control"></a>**CONTROL** | `J=1 I=0 R=0` | — |
| <a id="control_rjump"></a>**CONTROL RJUMP** | `J=1 I=0 R=1` | — |

**REG-REG** (`J=0 I=0`)

| Field | Bits | Width | Fixed | Description |
| --- | --- | --- | --- | --- |
| <a id="L"></a>**L** | [31] | 1 | — | Loop flag |
| <a id="J"></a>**J** | [30] | 1 | 0 | Format selector, high |
| <a id="I"></a>**I** | [29] | 1 | 0 | Format selector, low |
| <a id="COND"></a>**COND** | [28:25] | 4 | — | [`conditions`](gen/conditions.md) |
| <a id="WRITE"></a>**WRITE** | [24] | 1 | — | 1 = write result; 0 = do not write, disables only write back |
| <a id="F"></a>**F** | [23] | 1 | — | 1 = update flags |
| <a id="DST_CODE"></a>**DST_CODE** | [22:17] | 6 | — | Destination operand (6 bits) |
| <a id="ALU_OP"></a>**ALU_OP** | [16:12] | 5 | — | [`alu_ops`](gen/alu_ops.md) |
| <a id="SRC"></a>**SRC** | [11:6] | 6 | — | [`operand_map`](gen/operand_map.md) |
| <a id="RSV"></a>**RSV** | [5:0] | 6 | — | Reserved |

**REG-IMM11** (`J=1 I=1`)

| Field | Bits | Width | Fixed | Description |
| --- | --- | --- | --- | --- |
| <a id="L"></a>**L** | [31] | 1 | — | Loop flag |
| <a id="J"></a>**J** | [30] | 1 | 1 | Format selector, high |
| <a id="I"></a>**I** | [29] | 1 | 1 | Format selector, low |
| <a id="COND"></a>**COND** | [28:25] | 4 | — | [`conditions`](gen/conditions.md) |
| <a id="WRITE"></a>**WRITE** | [24] | 1 | — | 1 = write result; 0 = do not write, disables only write back |
| <a id="F"></a>**F** | [23] | 1 | — | 1 = update flags |
| <a id="DST_CODE"></a>**DST_CODE** | [22:17] | 6 | — | Destination operand (6 bits) |
| <a id="ALUOP"></a>**ALUOP** | [16:12] | 5 | — | [`alu_ops`](gen/alu_ops.md) |
| <a id="SX"></a>**SX** | [11] | 1 | — | 1 = sign-extend, 0 = zero-extend |
| <a id="IMM"></a>**IMM** | [10:0] | 11 | — | 11-bit immediate |

**LDI16** (`J=0 I=1`)

| Field | Bits | Width | Fixed | Description |
| --- | --- | --- | --- | --- |
| <a id="L"></a>**L** | [31] | 1 | — | Loop flag |
| <a id="J"></a>**J** | [30] | 1 | 0 | Format selector, high |
| <a id="I"></a>**I** | [29] | 1 | 1 | Format selector, low |
| <a id="COND"></a>**COND** | [28:25] | 4 | — | [`conditions`](gen/conditions.md) |
| <a id="WRITE"></a>**WRITE** | [24] | 1 | — | Unused for LDI, must be 1 |
| <a id="F"></a>**F** | [23] | 1 | — | Unused for LDI, must be 0 |
| <a id="DST_CODE"></a>**DST_CODE** | [22:17] | 6 | — | Destination operand (6 bits) |
| <a id="RSV"></a>**RSV** | [16] | 1 | — | Reserved |
| <a id="IMM16"></a>**IMM16** | [15:0] | 16 | — | 16-bit constant |

**CONTROL** (`J=1 I=0 R=0`)

| Field | Bits | Width | Fixed | Description |
| --- | --- | --- | --- | --- |
| <a id="L"></a>**L** | [31] | 1 | — | Loop flag |
| <a id="J"></a>**J** | [30] | 1 | 1 | Format selector, high |
| <a id="I"></a>**I** | [29] | 1 | 0 | Format selector, low |
| <a id="COND"></a>**COND** | [28:25] | 4 | — | [`conditions`](gen/conditions.md) |
| <a id="WRITE"></a>**WRITE** | [24] | 1 | — | Unused for CTRL, must be 0 |
| <a id="F"></a>**F** | [23] | 1 | — | Unused for CTRL (must be 0) |
| <a id="DST_CODE"></a>**DST_CODE** | [22:17] | 6 | — | Destination operand (6 bits) |
| <a id="R"></a>**R** | [16] | 1 | 0 | Jump/Call by register |
| <a id="CTRL_OP"></a>**CTRL_OP** | [15:12] | 4 | — | [`ctrl_ops`](gen/ctrl_ops.md) |
| <a id="ADDR"></a>**ADDR** | [11:0] | 12 | — | Target address (JMP/CALL), halt/IRQ code, channel (FLUSH) |

**CONTROL RJUMP** (`J=1 I=0 R=1`)

| Field | Bits | Width | Fixed | Description |
| --- | --- | --- | --- | --- |
| <a id="L"></a>**L** | [31] | 1 | — | Loop flag |
| <a id="J"></a>**J** | [30] | 1 | 1 | Format selector, high |
| <a id="I"></a>**I** | [29] | 1 | 0 | Format selector, low |
| <a id="COND"></a>**COND** | [28:25] | 4 | — | [`conditions`](gen/conditions.md) |
| <a id="WRITE"></a>**WRITE** | [24] | 1 | — | Unused for CTRL, must be 0 |
| <a id="F"></a>**F** | [23] | 1 | — | Unused for CTRL (must be 0) |
| <a id="DST_CODE"></a>**DST_CODE** | [22:17] | 6 | — | Destination operand (6 bits) |
| <a id="R"></a>**R** | [16] | 1 | 1 | Jump/Call 0-by immediate, 1-by src register |
| <a id="CTRLOP"></a>**CTRLOP** | [15:12] | 4 | — | [`ctrl_ops`](gen/ctrl_ops.md) |
| <a id="SRC"></a>**SRC** | [11:6] | 6 | — | [`operand_map`](gen/operand_map.md) |
| <a id="RSV"></a>**RSV** | [5:0] | 6 | — | Reserved |


## Instruction Kinds

![J=0 I=0 REG-REG](gen/insn_reg.svg)

*Figure 2 — J=0 I=0 REG-REG*

**Table 2 — J=0 I=0 REG-REG**

| Field | Bits | Width | Description |
| --- | --- | --- | --- |
| <a id="L"></a>**L** | [31] | 1 | Loop flag |
| <a id="J"></a>**J** | [30] | 1 | = 0 |
| <a id="I"></a>**I** | [29] | 1 | = 0 |
| <a id="COND"></a>**COND** | [28:25] | 4 | Condition [`conditions`](gen/conditions.md) |
| <a id="WRITE"></a>**WRITE** | [24] | 1 | 1 = write result; 0 = do not write (flags still update if F=1) |
| <a id="F"></a>**F** | [23] | 1 | 1 = update flags |
| <a id="DST_CODE"></a>**DST_CODE** | [22:17] | 6 | Destination operand (6 bits) [`operand_map`](gen/operand_map.md) |
| <a id="ALU_OP"></a>**ALU_OP** | [16:12] | 5 | ALU operation [`alu_ops`](gen/alu_ops.md) |
| <a id="SRC"></a>**SRC** | [11:6] | 6 | Second operand (6 bits) [`operand_map`](gen/operand_map.md) |
| <a id="RSV"></a>**RSV** | [5:0] | 6 | Reserved, must be 0 |


![J=1 I=1 REG-IMM11](gen/insn_imm11.svg)

*Figure 3 — J=1 I=1 REG-IMM11*

**Table 3 — J=1 I=1 REG-IMM11**

| Field | Bits | Width | Description |
| --- | --- | --- | --- |
| <a id="L"></a>**L** | [31] | 1 | Loop flag |
| <a id="J"></a>**J** | [30] | 1 | = 1 |
| <a id="I"></a>**I** | [29] | 1 | = 1 |
| <a id="COND"></a>**COND** | [28:25] | 4 | Condition [`conditions`](gen/conditions.md) |
| <a id="WRITE"></a>**WRITE** | [24] | 1 | 1 = write result; 0 = do not write |
| <a id="F"></a>**F** | [23] | 1 | Update flags |
| <a id="DST_CODE"></a>**DST_CODE** | [22:17] | 6 | Destination operand (6 bits) [`operand_map`](gen/operand_map.md) |
| <a id="ALU_OP"></a>**ALU_OP** | [16:12] | 5 | ALU operation [`alu_ops`](gen/alu_ops.md) |
| <a id="SX"></a>**SX** | [11] | 1 | 1 = sign-extend IMM11, 0 = zero-extend |
| <a id="IMM"></a>**IMM** | [10:0] | 11 | 11-bit immediate, operand B |


![J=1 I=0 CONTROL (R=0: JMP/CALL/RET/HALT/IRQ/FLUSH)](gen/insn_ctrl_jmp.svg)

*Figure 4 — J=1 I=0 CONTROL (R=0: JMP/CALL/RET/HALT/IRQ/FLUSH)*

**Table 4 — J=1 I=0 CONTROL (R=0: JMP/CALL/RET/HALT/IRQ/FLUSH)**

| Field | Bits | Width | Description |
| --- | --- | --- | --- |
| <a id="L"></a>**L** | [31] | 1 | Loop flag |
| <a id="J"></a>**J** | [30] | 1 | = 1 |
| <a id="I"></a>**I** | [29] | 1 | = 0 |
| <a id="COND"></a>**COND** | [28:25] | 4 | Condition [`conditions`](gen/conditions.md) |
| <a id="WRITE"></a>**WRITE** | [24] | 1 | Unused for CTRL, must be 0 |
| <a id="F"></a>**F** | [23] | 1 | Unused for CTRL (must be 0) |
| <a id="DST_CODE"></a>**DST_CODE** | [22:17] | 6 | Unused for CTRL [`operand_map`](gen/operand_map.md) |
| <a id="R"></a>**R** | [16] | 1 | Jump/Call: 0 = by immediate, 1 = by source register |
| <a id="CTRL_OP"></a>**CTRL_OP** | [15:12] | 4 | Control operation [`ctrl_ops`](gen/ctrl_ops.md) |
| <a id="ADDR"></a>**ADDR** | [11:0] | 12 | Target address (JMP/CALL), halt/IRQ code, channel (FLUSH) |


![J=1 I=0 CONTROL RJUMP (R=1: JMPR)](gen/insn_ctrl_jmpr.svg)

*Figure 5 — J=1 I=0 CONTROL RJUMP (R=1: JMPR)*

**Table 5 — J=1 I=0 CONTROL RJUMP (R=1: JMPR)**

| Field | Bits | Width | Description |
| --- | --- | --- | --- |
| <a id="L"></a>**L** | [31] | 1 | Loop flag |
| <a id="J"></a>**J** | [30] | 1 | = 1 |
| <a id="I"></a>**I** | [29] | 1 | = 0 |
| <a id="COND"></a>**COND** | [28:25] | 4 | Condition [`conditions`](gen/conditions.md) |
| <a id="WRITE"></a>**WRITE** | [24] | 1 | Unused for CTRL, must be 0 |
| <a id="F"></a>**F** | [23] | 1 | Unused for CTRL (must be 0) |
| <a id="DST_CODE"></a>**DST_CODE** | [22:17] | 6 | Unused for CTRL [`operand_map`](gen/operand_map.md) |
| <a id="R"></a>**R** | [16] | 1 | = 1 (register jump) |
| <a id="CTRL_OP"></a>**CTRL_OP** | [15:12] | 4 | = JMPR (register indirect jump) [`ctrl_ops`](gen/ctrl_ops.md) |
| <a id="SRC"></a>**SRC** | [11:6] | 6 | Source operand code (0..63) [`operand_map`](gen/operand_map.md) |
| <a id="RSV"></a>**RSV** | [5:0] | 6 | Unused, must be 0 |


*Fig. 9. Instruction format.*

## ALU Instructions

ALU instructions (formats reg-reg, LDI16 and reg-imm11; control class excluded) perform logical, arithmetic, shift and multiply operations. The result is written to `DST` if `WRITE = 1` (bit `[24]`; LDI16 always writes). Flags (`Z`, `N`, `C`, `V`) are updated according to `F` and the opcode.

**Table 6 — ALU OP (5 bits, class = op[4:3], fn = op[2:1], flag = op[0])**

| Value | Name | Description |
| --- | --- | --- |
| 0 | <a id="MOV"></a>**MOV** | cls=00, fn=00, inv=0: d = s |
| 1 | <a id="MVN"></a>**MVN** | cls=00, fn=00, inv=1: d = ~s |
| 2 | <a id="AND"></a>**AND** | cls=00, fn=01, inv=0: d = d & s |
| 3 | <a id="BIC"></a>**BIC** | cls=00, fn=01, inv=1: d = d & ~s |
| 4 | <a id="OR"></a>**OR** | cls=00, fn=10, inv=0: d = d \| s |
| 5 | <a id="ORN"></a>**ORN** | cls=00, fn=10, inv=1: d = d \| ~s |
| 6 | <a id="XOR"></a>**XOR** | cls=00, fn=11, inv=0: d = d ^ s |
| 7 | <a id="XNOR"></a>**XNOR** | cls=00, fn=11, inv=1: d = d ^ ~s |
| 8 | <a id="ADD"></a>**ADD** | cls=01, fn=00, sub=0, cin_sel=0: d = d + s |
| 10 | <a id="ADC"></a>**ADC** | cls=01, fn=01, sub=0, cin_sel=1: d = d + s + C |
| 13 | <a id="SUB"></a>**SUB** | cls=01, fn=10, sub=1, cin_sel=0: d = d - s; C = not borrow |
| 15 | <a id="SBC"></a>**SBC** | cls=01, fn=11, sub=1, cin_sel=1: d = d - s - (1-C) |
| 16 | <a id="ROR"></a>**ROR** | cls=10, fn=00: 16-bit rotate right by s[3:0] |
| 18 | <a id="SHR"></a>**SHR** | cls=10, fn=01: logical shift right |
| 20 | <a id="SAR"></a>**SAR** | cls=10, fn=10: arithmetic shift right |
| 24 | <a id="MUL"></a>**MUL** | cls=11, fn=00: d = (d * s)[15:0] signed; high 16 to MHI |

<sub>Notes:<br>1) Writing to ZERO discards the result. NOP = MOV ZERO, ZERO.<br>2) TST/CMP are encoded in the assembler with WRITE=0; dedicated opcodes 28/30 are equivalent to AND/SUB with WRITE=0.</sub>


*Fig. 10. ALU opcode map.*

## CTRL Instructions

CTRL instructions (class `10`) control execution flow. `JMP`, `CALL`, `RET` change `PC`; `JMPR` is the register-indirect form of `JMP` (`REG = 1`). `HALT` stops the processor. `IRQ` raises an interrupt event with an 8-bit code. `FLUSH` writes back one selected channel and stalls the sequencer until the flush completes (not a background operation).

**Table 7 — CTRL OP (J=1, I=0)**

| Value | Name | Description |
| --- | --- | --- |
| 0 | <a id="NOP"></a>**NOP** | Nothing |
| 1 | <a id="JMP"></a>**JMP** | PC = ADDR (11 bits) |
| 2 | <a id="CALL"></a>**CALL** | SHADOW[15:12] = flags, SHADOW[11:0] = PC+1; PC = ADDR |
| 3 | <a id="RET"></a>**RET** | PC = SHADOW[11:0]; flags not restored |
| 4 | <a id="HALT"></a>**HALT** | ADDR=0 -> IDLE; ADDR!=0 -> ERROR(code) |
| 5 | <a id="IRQ"></a>**IRQ** | Raise IRQ, code = ADDR |
| 6 | <a id="FLUSH"></a>**FLUSH** | Flush cache channel ADDR[1:0] |
| 7 | <a id="RESERVED"></a>**RESERVED** | Nothing |


*Fig. 11. CTRL opcode map.*

## Conditions

Conditions (`COND`) determine whether an instruction executes. If the condition is false, the instruction does not change state: no register write, no port access, no flag update. The hardware loop update (`L` bit) still runs, so `PC` and `LOOP_CNT` can change on a false-condition word.

**Table 8 — COND (4 bits, ARM-style)**

| Value | Name | Description |
| --- | --- | --- |
| 0 | <a id="AL"></a>**AL** | Always |
| 1 | <a id="EQ"></a>**EQ** | Z=1 |
| 2 | <a id="NE"></a>**NE** | Z=0 |
| 3 | <a id="CS"></a>**CS** | C=1 (unsigned >=) |
| 4 | <a id="CC"></a>**CC** | C=0 (unsigned <) |
| 5 | <a id="MI"></a>**MI** | N=1 |
| 6 | <a id="PL"></a>**PL** | N=0 |
| 7 | <a id="VS"></a>**VS** | V=1 |
| 8 | <a id="VC"></a>**VC** | V=0 |
| 9 | <a id="HI"></a>**HI** | C=1 and Z=0 |
| 10 | <a id="LS"></a>**LS** | C=0 or Z=1 |
| 11 | <a id="GE"></a>**GE** | N=V |
| 12 | <a id="LT"></a>**LT** | N!=V |
| 13 | <a id="GT"></a>**GT** | Z=0 and N=V |
| 14 | <a id="LE"></a>**LE** | Z=1 or N!=V |
| 15 | <a id="NV"></a>**NV** | Never (default=false) |


*Fig. 12. Condition code map.*