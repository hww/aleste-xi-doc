**top: DATA write (cache hit: one masked access -> ack)**

![top: DATA write (cache hit: one masked access -> ack)](timing_top_data.svg)

<sub>Notes:<br>1) t_ch_data_req stalls X (x_busy=1) until channel_unit asserts ch_data_ack (= blend_ack = cache ack).<br>2) A write miss is acknowledged just as fast: the entry is allocated without reading memory.</sub>

<a id="cache_ack"></a><a id="cache_stb"></a><a id="cache_we"></a><a id="ch_data_ack"></a><a id="clk"></a><a id="fu_pc"></a><a id="x_busy"></a><a id="x_ins_r"></a>
