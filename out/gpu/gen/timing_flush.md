**FLUSH: blocking X-stage until ST_WRITEBACK completes and flush_ack_o strobes**

![FLUSH: blocking X-stage until ST_WRITEBACK completes and flush_ack_o strobes](timing_flush.svg)

<sub>Notes:<br>1) t_ch_flush_req stalls X (x_busy=1) until flush_ack_o=1.<br>2) If the channel is clean or invalid, flush_noop_c invalidates it and asserts flush_ack_o immediately.<br>3) FLUSH also waits until the posted write buffer is empty: after flush_ack_o everything written so far is in memory.</sub>

<a id="cache_state"></a><a id="clk"></a><a id="flush_ack_o"></a><a id="flush_en_i"></a><a id="flush_sel_i"></a><a id="fu_pc"></a><a id="wb_ack_i"></a><a id="wb_cyc_o"></a><a id="wb_we_o"></a><a id="x_busy"></a><a id="x_ins_r"></a>
