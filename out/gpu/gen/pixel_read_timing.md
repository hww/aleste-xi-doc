**Pixel Read Timing**

![Pixel Read Timing](pixel_read_timing.svg)

<sub>Notes:<br>1) On read, pixel_blender unpacks combinatorially from frac_i and passes ack_o = cache_ack_o.<br>2) When cache_ack_o=1, x_busy drops, regfile latches R2 and pixel_engine advances IDX on posedge.</sub>

<a id="blend_ack_o"></a><a id="cache_ack_o"></a><a id="cache_state"></a><a id="ch_hit_o"></a><a id="ch_stb_i"></a><a id="clk"></a><a id="fu_pc"></a><a id="t_rf_wr_en"></a><a id="wb_ack_i"></a><a id="wb_cyc_o"></a><a id="x_busy"></a><a id="x_ins_r"></a>
