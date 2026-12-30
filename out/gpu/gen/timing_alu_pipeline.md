**ALU instruction in F -> D -> X pipeline (D reads regfile, X computes & writes back)**

![ALU instruction in F -> D -> X pipeline (D reads regfile, X computes & writes back)](timing_alu_pipeline.svg)

<sub>Note. D addresses regfile from rom_fetch_data; X executes ALU combinationally and commits on posedge.</sub>

<a id="alu_result"></a><a id="clk"></a><a id="fu_pc"></a><a id="ir_i"></a><a id="mem_R5"></a><a id="rf_opa"></a><a id="rf_opb"></a><a id="t_rf_wr_en"></a><a id="x_ins_r"></a>
