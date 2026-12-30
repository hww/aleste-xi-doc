**gpu_cache: write miss on a dirty entry (post + allocate in one cycle), then a write hit**

![gpu_cache: write miss on a dirty entry (post + allocate in one cycle), then a write hit](timing_gpu_cache_write.svg)

<sub>Notes:<br>1) Cycle 1: the old dirty word goes to the write buffer and the new pixel takes the entry in the same cycle. No memory read.<br>2) The buffer drains on its own (wb_sel_o = dirty bytes); the channel goes on with write hits meanwhile.</sub>

<a id="ack_o"></a><a id="ch_hit_o"></a><a id="ch_stb_i"></a><a id="ch_we_i"></a><a id="clk"></a><a id="state"></a><a id="wb_ack_i"></a><a id="wb_cyc_o"></a><a id="wb_we_o"></a><a id="wbuf_v"></a>
