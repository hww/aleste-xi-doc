**MMIO_LO Page Map (0xFF0000 + page * 128)**

| Value | Name | Description |
| --- | --- | --- |
| 0 | <a id="Page_0"></a>**Page 0** | PIC v2 interrupt controller (0x00-0x0C) and MC146818 RTC (0x60-0x61) |
| 2 | <a id="Page_2"></a>**Page 2** | 12-bit Color Palette (0x00-0x06) and MC6845/LX CRTC (0x20-0x21) |
| 3 | <a id="Page_3"></a>**Page 3** | LX-GPU coprocessor control and status (0x00-0x07) |
| 6 | <a id="Page_6"></a>**Page 6** | LX-DMA 2D blitter engine (0x00-0x10: copy, fill, transparent blit) |
| 7 | <a id="Page_7"></a>**Page 7** | Magic Sound 2 (MS2) 4-channel PCM audio & sample timer (0x00-0x5F) |
| 8 | <a id="Page_8"></a>**Page 8** | LX PS/2 Keyboard event FIFO (0x00-0x04) and CPC/520EX key matrix (0x10-0x1A) |
| 9 | <a id="Page_9"></a>**Page 9** | u765 Floppy Disk Controller (0x00 status, 0x01 data, 0x02 motor) |
