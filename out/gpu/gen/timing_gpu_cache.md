**gpu_cache: read hit (1 cyc ack), read miss (ST_IDLE -> ST_FILL -> ST_IDLE)**

![gpu_cache: read hit (1 cyc ack), read miss (ST_IDLE -> ST_FILL -> ST_IDLE)](timing_gpu_cache.svg)

<sub>Notes:<br>1) Write-back, one word per channel. Dirty words leave the entry on a miss, a page change or FLUSH.<br>2) A fill starts only when the posted write buffer is empty, so a read always sees the latest write.</sub>

<a id="ack_o"></a><a id="ch_hit_o"></a><a id="ch_stb_i"></a><a id="clk"></a><a id="state"></a><a id="wb_ack_i"></a><a id="wb_cyc_o"></a>
