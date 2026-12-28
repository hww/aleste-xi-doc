# XiAleste and Aleste LX — Architecture Documentation

This repository contains the architectural documentation of the XiAleste and Aleste LX computer platforms.

It describes the evolution of the Aleste architecture, the design principles behind the platform, and the hardware and software interfaces that define its operation.

## Architecture Overview

Aleste LX explores a design-first approach to retrocomputer development, combining the familiar programming model of an 8-bit processor with a more advanced FPGA-based hardware architecture.

- **CPU-centric design.** The Z80 remains responsible for application logic and general-purpose computation, assisted by specialized hardware accelerators.
- **Extended memory architecture (`MMU v4b` / `Mapper v3`).** Extends the 64 KB Z80 logical space to 24-bit physical addressing (16 MB) with independent Supervisor and User register sets.
- **Protected execution & zero-overhead ABI.** Hardware privilege transitions (`OUT (F2h)` + `GATE`, `RST 20h` + `RST_SRC`, `0038h`/`0066h`) and a 5-byte `DRV_VTABLE` mirrored by a 1 KB user trampoline.
- **Virtual and physical platforms.** Supported consistently by the cycle-accurate emulator and the FPGA RTL implementation.

## Platform & Core Hardware (`out/main/`)

- [History](./out/main/01-history.md) *(Explanation)*
- [Terminology](./out/main/02-terminology.md) *(Reference)*
- [Architecture Overview](./out/main/03-overview.md) *(Explanation)*
- [Legacy: CPC 6128 and Aleste 520EX](./out/main/04-legacy.md) *(Reference)*
- [I/O: Native and Legacy I/O Map](./out/main/05-io.md) *(Reference)*
- [RTL: Reference](./out/main/06-rtl-reference.md) *(Reference)*
- [MMU: Memory Management, Privilege Modes, and Syscalls (`MMU v4b`)](./out/main/07-lx-mmu.md) *(Reference)*
- [PIC: Interrupt Controller (R2)](./out/main/12-pic-r2.md) *(Reference)*
- [DMA: System DMA & Blitter](./out/main/13-dma.md) *(Reference)*
  - [DMA: System DMA](./out/main/13-sysdma.md)
  - [DMA: Blitter](./out/main/13-blitter.md)
- [AMEB: Aleste Modular Expansion Bus](./out/main/14-ameb.md) *(Reference)*
- [TIME: Hardware System Timer (Rev 6)](./out/main/17-systime-r6.md) *(Reference)*

## BIOS & System Software (`out/bios/`)

- [BIOS & System Software Overview](./out/bios/README.md)
- [BIOS: Driver Architecture Specification (v1.4 — 5-byte VTable & 1 KB User Trampoline)](./out/bios/02-driver-architecture.md) *(Reference)*
- [OS: Multitasking & Preemptive Scheduler](./out/bios/03-multitasking.md) *(Explanation / Draft)*

## Graphics, Video & Input (`out/gfx/`, `out/gpu/`, `out/p3de/`)

- [GFX: Video Subsystem (CRTC, Video Buffer, 12-bit Palette) — Programmer's Documentation](./out/gfx/README.md)
- [GPU: LX Graphics Processing Unit — Programmer's Documentation](./out/gpu/README.md)
- [P3DE: Display, Screen Manager, Input & `libp3d` Engine](./out/p3de/index.md)

## Sound (`out/sm/`)

- [SM2: Magic Sound 2 (rev. D — Current)](./out/sm/lx_ms2_rev_d.md) *(Reference)*

## Archive (`archive/`)

Superseded hardware revisions (`pic-r1`, `systime-r5`, `channels_v1`, `ms2_rev_a/c`) and historical design discussion logs (`10-syscall-details.md`, `11-ipc.md`, `16-bios-example.md`) are preserved in `./archive/` outside the active build tree.

## Documentation Build System

The final Markdown files are generated from the sources in `src/` by `bitloom.py`, driven by `make`.

Requirements: Python 3, PyYAML (`pip install pyyaml`), and GNU Make.

```sh
make -j4        # build all projects
make check      # build all projects and verify every cross-link
make gpu        # build a single project (main, bios, gfx, gpu, p3de, sm)
make clean      # remove generated build outputs
```

### Directory Structure

```text
├── Makefile
├── bitloom.py
├── check_links.py
├── plugins/              # Global plugins
├── archive/              # Superseded revisions & historical design notes
├── src/
│   └── <project>/        # main, bios, gfx, gpu, p3de, sm
│       ├── *.md          # Markdown sources
│       ├── images/       # Hand-made images
│       ├── spec/         # YAML specifications (single source of truth)
│       └── bitloom.yaml  # Optional: lang: en | ru
└── out/
    └── <project>/        # Compiled documents
        ├── *.md
        ├── gen/          # Generated diagrams and tables
        └── images/
```
