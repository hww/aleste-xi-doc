**pixel_blender: combinational read; a write is one masked cache access**

![pixel_blender: combinational read; a write is one masked cache access](timing_pixel_blender.svg)

<sub>Notes:<br>1) Unpacks/packs pixels directly from raw frac_i using fmt_pkg masks (sh = ~frac_i & s_mask).<br>2) Write: rmw_dat_o = (pixel << sh) & mask, rmw_msk_o = pix_mask << sh; the cache merges the pixel into its word. ack_o = ack_i.<br>3) Write-protected formats (1bpp, 2bpp, reserved) are acknowledged after one cycle without a cache access.<br>4) dat_o carries read data only, so it never depends on the pixel being written (no ALU -> blender -> operand loop).</sub>

<a id="ack_i"></a><a id="ack_o"></a><a id="clk"></a><a id="cyc_stb"></a><a id="rmw_msk_o"></a><a id="rmw_req_o"></a><a id="we_i"></a>
