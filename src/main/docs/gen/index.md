# Specification index

## bitfield

- [EXTPORT (FABF) — 520EX Extension](L_520EX_EXTPORT.md) — `L_520EX_EXTPORT`
- [Gate Array R0 — Palette Index](L_GA_R0.md) — `L_GA_R0`
- [Gate Array R2 — Mode, ROM Enable, LEDs](L_GA_R2.md) — `L_GA_R2`
- [MMR — RAM Memory Mapping](L_MMR.md) — `L_MMR`
- [8255 PPI Port A — PSG Data Bus](L_PPI_PORTA.md) — `L_PPI_PORTA`
- [8255 PPI Port B — VSYNC, Cassette, Printer](L_PPI_PORTB.md) — `L_PPI_PORTB`
- [8255 PPI Port C — PSG Control, Cassette, Keyboard](L_PPI_PORTC.md) — `L_PPI_PORTC`
- [RMR — Control, ROM Mapping, Graphics Mode](L_RMR.md) — `L_RMR`
- [PRIO[ch] · 8 bits](ameb_dma_prio.md) — `ameb_dma_prio`
- [I2C_CMD · 8 bits (a write starts the operation)](ameb_i2c_cmd.md) — `ameb_i2c_cmd`
- [I2C_CTRL · 8 bits](ameb_i2c_ctrl.md) — `ameb_i2c_ctrl`
- [I2C_STATUS · 8 bits](ameb_i2c_status.md) — `ameb_i2c_status`
- [SLOTn_CTRL · 8 bits](ameb_slot_ctrl.md) — `ameb_slot_ctrl`
- [SLOTn_STAT · 8 bits](ameb_slot_stat.md) — `ameb_slot_stat`
- [SPIn_CMD · 8 bits (write-only; START launches a job)](ameb_spi_cmd.md) — `ameb_spi_cmd`
- [SPIn_CTRL · 8 bits](ameb_spi_ctrl.md) — `ameb_spi_ctrl`
- [SPIn_STATUS · 8 bits](ameb_spi_status.md) — `ameb_spi_status`
- [GLOBAL_CTRL (F0h)](mmu_global_ctrl.md) — `mmu_global_ctrl`
- [Timer F6 bit layout](timer_f6_bits.md) — `timer_f6_bits`

## enum

- [Gate Array register select (D7, D6)](L_GA_REGS.md) — `L_GA_REGS`
- [PPI Manufacturer Bits (Port B bits 3–1)](L_PPI_MFG.md) — `L_PPI_MFG`
- [PSG function select (BDIR, BC1)](L_PSG_SELECT.md) — `L_PSG_SELECT`
- [SysDMA arbitration rules](ameb_dma_arb.md) — `ameb_dma_arb`
- [SysDMA channel allocation](ameb_dma_channels.md) — `ameb_dma_channels`
- [Open items](ameb_open_items.md) — `ameb_open_items`
- [Connector zones and placement rules](ameb_slot_zones.md) — `ameb_slot_zones`
- [SysDMA bus load of one duplex SPI slot](ameb_spi_load.md) — `ameb_spi_load`
- [SPI transfer modes (SPI_CMD.MODE)](ameb_spi_modes.md) — `ameb_spi_modes`
- [Blitter Modes (CTRL[2:1])](dma_blitter_modes.md) — `dma_blitter_modes`
- [SysDMA Transfer Modes](dma_sysdma_modes.md) — `dma_sysdma_modes`
- [CRTC 6845 Ports](io_crtc_ports.md) — `io_crtc_ports`
- [FDC 765 Ports](io_fdc_ports.md) — `io_fdc_ports`
- [Gate Array Register Select (7Fxx)](io_ga_regs.md) — `io_ga_regs`
- [Legacy Software CAN](io_legacy_can.md) — `io_legacy_can`
- [Legacy Software CANNOT](io_legacy_cannot.md) — `io_legacy_cannot`
- [Legacy Device Sub-registers](io_legacy_devices.md) — `io_legacy_devices`
- [MMIO_LO Page Map](io_mmio_pages.md) — `io_mmio_pages`
- [MMIO Regions](io_mmio_regions.md) — `io_mmio_regions`
- [Native Mode Port Map](io_native_ports.md) — `io_native_ports`
- [PPI 8255 Ports](io_ppi_ports.md) — `io_ppi_ports`
- [native_mode (GLOBAL_CTRL[1])](native_mode_vals.md) — `native_mode_vals`
- [PIC COMMAND opcodes (bit7 = 0)](pic_command_ops_v2.md) — `pic_command_ops_v2`
- [supervisor_mode (GLOBAL_CTRL[0])](supervisor_mode_vals.md) — `supervisor_mode_vals`

## regmap

- [SysDMA extension registers (ASSUMPTION: offset 0x50 is free)](ameb_dma_ext.md) — `ameb_dma_ext`
- [I2C controller registers (one controller, four-slot multiplexer)](ameb_i2c.md) — `ameb_i2c`
- [Slot control registers](ameb_slots.md) — `ameb_slots`
- [SPI controller registers (four instances, one per slot)](ameb_spi.md) — `ameb_spi`
- [Blitter Register Map (lx_dma.sv)](dma_blitter_map.md) — `dma_blitter_map`
- [SysDMA Register Map (wb_dma.sv)](dma_sysdma_map.md) — `dma_sysdma_map`
- [MMU Registers (Ports E0–FF)](io_mmu_ports.md) — `io_mmu_ports`
- [Internal Mapper Registers (16 × 8-bit)](mmu_mapper_regs.md) — `mmu_mapper_regs`
- [Control Registers (Ports F0–FF, E0–EF)](mmu_ports.md) — `mmu_ports`
- [PIC Register Map (wb_z80_pic.sv)](pic_regmap.md) — `pic_regmap`
- [PIC Register Map (lx_sys.sv)](pic_regmap_v2.md) — `pic_regmap_v2`
- [System Timer Port Map (lx_sys.sv)](timer_regmap.md) — `timer_regmap`

## memmap

- [AMEB I/O port map (draft)](ameb_io.md) — `ameb_io`
- [Logical Slots](io_slots.md) — `io_slots`
- [Logical Slots (16-bit Z80 address space)](mmu_slots.md) — `mmu_slots`
- [C-Banks Layout (Fixed)](os_cbanks.md) — `os_cbanks`
- [C-Banks Kernel Layout](os_cbanks_kernel.md) — `os_cbanks_kernel`

## timing

- [I2C: START, address byte write, ACK, STOP](ameb_i2c_byte_write.md) — `ameb_i2c_byte_write`
- [Slot power-up sequence](ameb_slot_power_seq.md) — `ameb_slot_power_seq`
- [SPI mode 0: one byte exchange (per slot)](ameb_spi_mode0.md) — `ameb_spi_mode0`
- [SPI packet made of two jobs (CS_N stays low between them)](ameb_spi_packet.md) — `ameb_spi_packet`
- [Audio TDM: start of a frame (16 slots x 32 bits)](ameb_tdm_frame.md) — `ameb_tdm_frame`

## fsm

- [Slot power-up sequence](ameb_slot_power.md) — `ameb_slot_power`
- [SPI job controller](ameb_spi_job.md) — `ameb_spi_job`

## pins

- [AMEB slot connector (PCIe x1, 36 contacts; key between positions 11 and 12)](ameb_connector.md) — `ameb_connector`

## const

- [AMEB parameters](ameb_params.md) — `ameb_params`
- [Connector contact budget](ameb_pin_groups.md) — `ameb_pin_groups`

## connector

- [PCIe x1 — Connector's edge](ameb_pcie_edge.md) — `ameb_pcie_edge`

