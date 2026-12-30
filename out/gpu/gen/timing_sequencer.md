**fetch_unit: 3-stage pipeline F -> D -> X (1 cyc/insn, 1 bubble on D-branch/L-loop)**

![fetch_unit: 3-stage pipeline F -> D -> X (1 cyc/insn, 1 bubble on D-branch/L-loop)](timing_sequencer.svg)

<sub>Notes:<br>1) D-stage redirect (JMP/CALL/RET imm, L-loop) sets kill_r=1 for 1 bubble; X-stage JMP by reg costs 2 bubbles.<br>2) hold_o stalls D for 1 cycle when D reads flags, SHADOW or LOOP modified by X.</sub>

<a id="adv_i"></a><a id="clk"></a><a id="d_taken"></a><a id="d_valid_o"></a><a id="ir_i"></a><a id="pc_o"></a><a id="x_ins_r"></a>
