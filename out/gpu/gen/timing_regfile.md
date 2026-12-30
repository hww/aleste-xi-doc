**regfile: write mem[wa] on posedge; synchronous read on rd_en_i with write-through bypass**

![regfile: write mem[wa] on posedge; synchronous read on rd_en_i with write-through bypass](timing_regfile.svg)

<sub>Notes:<br>1) Two EBR copies with write-through bypass (byp_a/byp_b) when wr_addr_i == op_addr_i on rd_en_i=1.<br>2) When rd_en_i (adv) is 0 during a stall, operand outputs hold their captured values.</sub>

<a id="clk"></a><a id="mem_R5"></a><a id="opa_data_o"></a><a id="ra"></a><a id="rd_en_i"></a><a id="wa"></a><a id="wdata"></a><a id="we"></a>
