**C-Banks Layout (Fixed)**

![C-Banks Layout (Fixed)](memory_map_slot3.svg)

<sub>Notes:<br>1) Color indicates the physical SDRAM internal bank: BA[1:0] = PAGE[1:0] = addr[17:16].<br>2) The MMIO range is decoded on the bus and never reaches the SDRAM. In legacy mode, I/O also goes to FF0000 + port. Everything else in slot 3 is free RAM, for example for GPU surfaces, MS2 samples or a future RAM disk.</sub>

<a id="AUDIO1"></a><a id="AUDIO2"></a><a id="DRIVER_OVERLAYS"></a><a id="KERNEL"></a><a id="LX_DOS"></a><a id="USER_SPACE"></a><a id="VIDEO1"></a><a id="VIDEO2"></a><a id="VIDEO_AUX1"></a><a id="VIDEO_AUX2"></a><a id="VIDEO_AUX3"></a><a id="VIDEO_TABLES"></a>
