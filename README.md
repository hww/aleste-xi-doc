# XiAleste and Aleste LX — Architecture Documentation

This repository contains the architectural documentation of the XiAleste and Aleste LX computer platforms.

It describes the evolution of the Aleste architecture, the design principles behind the platform, and the hardware and software interfaces that define its operation.

The documentation covers the processor environment, memory management, system buses, hardware controllers, BIOS, system calls, and inter-process communication.

The goal is to provide a coherent description of the platform as a whole: its architecture, the relationships between its components, and the interfaces available to system software and applications.

## Architecture Overview

Aleste LX explores a design-first approach to retrocomputer development, combining the familiar programming model of an 8-bit processor with a more advanced FPGA-based hardware architecture.

The platform is built around several fundamental principles:

- **CPU-centric design.** The main processor remains responsible for application logic and general-purpose computation. Rather than replacing the CPU with autonomous specialised processors, hardware accelerators assist it with specific operations that are inefficient to perform in software.
- **Hardware-assisted software.** Specialised hardware provides efficient low-level operations, allowing software to remain flexible while overcoming the performance limitations of an 8-bit processor.
- **Structured hardware architecture.** Internal components communicate through defined interfaces and system buses, allowing the architecture to evolve without tightly coupling individual subsystems.
- **Extended memory architecture.** Memory management and address translation extend the capabilities of the processor beyond its native logical address space.
- **Protected execution.** Supervisor and user execution modes provide a foundation for controlled access to system resources.
- **Software-defined hardware access.** The BIOS and driver architecture provide stable interfaces between applications and hardware implementations.
- **Virtual and physical platforms.** The architecture is intended to be supported consistently by the emulator and the FPGA implementation.

The platform combines the flexibility of software with specialised hardware assistance. The processor determines what needs to be done, while dedicated hardware helps it perform selected operations efficiently.

## Aleste LX

- [History](./out/main/01-history.md)
- [Terminology](./out/main/02-terminology.md)
- [Architecture Overview](./out/main/03-overview.md)
- [Legacy: CPC 6128 and Aleste 520EX](./out/main/04-legacy.md)
- [I/O: Native and Legacy I/O Map](./out/main/05-io.md)
- [RTL: Reference](./out/main/06-rtl-reference.md)
- [MMU: Native and Legacy Memory Management](./out/main/07-mmu.md)
- [MMU: API](./out/main/08-mmu-api.md)
- [SYSCALL: Mode Switching Mechanisms](./out/main/09-syscall.md)
- [SYSCALL: Interrupts, Syscalls, Drivers, and Takeover Mode](./out/main/10-syscall-details.md)
- [IPC: Mailbox — Legacy RTL Reference](./out/main/11-ipc.md)
- [PIC Controller](./out/main/12-pic-r2.md)
- [DMA](./out/main/13-dma.md) [WORK IN PROGRESS]
  - [DMA: System DMA](./out/main/13-sysdma.md)
  - [DMA: Blitter](./out/main/13-blitter.md)
- [AMEB: Modular Expansion Bus](./out/main/14-ameb.md)
- [BIOS: Driver Architecture Specification](./out/main/15-bios-spec.md)
- [BIOS: Minimal Supervisor — Example](./out/main/16-bios-example.md)
- [TIME: Hardware System Timer](./out/main/17-systime-r6.md)
- [OS: Multitasking](./out/main/18-multitasking.md) [NOT IMPLEMENTED]

### Magic Sound 2

- [SM2: Magic Sound 2 (rev. A)](./out/sm/lx_ms2_rev_a.md)
- [SM2: Magic Sound 2 (rev. C)](./out/sm/lx_ms2_rev_c.md)
- [SM2: Magic Sound 2 (rev. D)](./out/sm/lx_ms2_rev_d.md)

### Graphics and Video

- [GFX: Video Subsystem — Programmer's Documentation](./out/gfx/README.md)
- [GPU: LX Graphics Processing Unit — Programmer's Documentation](./out/gpu/README.md)
- [GFX: P3D Engine](./out/p3de/index.md)

## Documentation Build System

The final Markdown files are not edited directly. They are generated from the sources in `src/` by the `buildex.py` script, driven by `make`. This provides automatic diagram generation, table insertion, and consistent cross-referencing.

Requirements: Python 3, PyYAML (`pip install pyyaml`), and GNU Make.

```sh
make -j4        # build all projects
make gpu        # build one project
make -j4 -k     # keep going if a document fails
make clean      # remove the build results
```

### Directory Structure

```text
├── Makefile
├── buildex.py
├── plugins/              # Global plugins
├── src/
│   └── <project>/        # gfx, gpu, main, p3de, sm
│       ├── *.md          # Markdown sources
│       ├── images/       # Hand-made images
│       ├── spec/         # YAML specifications
│       └── buildex.yaml  # Optional: lang: en | ru
└── out/
    └── <project>/        # Compiled documents
        ├── *.md
        ├── gen/          # Generated diagrams and tables
        └── images/
```

### How It Works

1. **Specifications** (`spec/*.yaml`) describe bitfields, timing diagrams, register maps, and tables. They are the single source of truth for hardware details.
2. **Sources** (`*.md`) reference them with directives:
   - `{{figure:NAME}}`, `{{table:NAME}}`, `{{ref:NAME}}` — a diagram, a table, or a link;
   - `![](gen/alu.svg)` — a generated image;
   - `[include](gen/registers.md)` — a generated table;
   - `![](images/foo.webp)` — a hand-made image.
3. **Build** — the results are written to `out/<project>/`, together with the generated files and images. Rebuilding affects only the documents whose inputs have changed.

Generated files exist only in `out/`, so check diagrams and tables in the compiled documents rather than in the source preview.

## Reading Order

For readers approaching the architecture for the first time, the recommended reading order is:

1. **History** — understand how the architecture evolved.
2. **Terminology** — become familiar with the concepts and naming conventions.
3. **Architecture Overview** — understand the overall system.
4. **Legacy Architecture** — explore compatibility with earlier systems.
5. **Subsystem documentation** — study memory management, I/O, interrupts, DMA, IPC, and expansion interfaces.
6. **BIOS documentation** — understand how applications access hardware functionality through software interfaces.

The individual chapters can also be consulted independently when investigating a particular subsystem.

## Documentation Scope and Status

The documentation describes the intended architecture and its software and hardware interfaces.

Not every architectural feature necessarily has the same implementation status in the emulator and the physical FPGA platform.

Architectural descriptions, implementation references, and examples should therefore be considered in their respective contexts.

The documentation is intended to evolve together with the hardware, firmware, emulator, and development tools.

## Project Philosophy

The central idea behind Aleste LX is to preserve the flexibility of software while using FPGA technology to overcome the limitations of traditional 8-bit hardware.

The CPU remains the primary execution engine. Specialised hardware is introduced selectively, providing efficient low-level operations where software alone would be too slow.

This creates a platform in which classic 8-bit programming techniques can coexist with modern hardware architecture, structured software interfaces, and advanced development tools.

The objective is not simply to recreate a historical computer, but to explore what an 8-bit Aleste platform can become when designed with modern technology and architectural freedom.