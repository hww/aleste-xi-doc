# LX Display, Graphics and Input: documentation map

This set describes everything between an application and the screen and keyboard of the Aleste LX: video modes, display buffers, the GPU, the graphics library, the Screen Manager and keyboard input. This page tells you which document to read, how the documents depend on each other and which document owns which fact.

Updated 2026-12-25. Cross-document conflicts and decisions that are still open are in [open-issues.md](open-issues.md).

## 1. The documents

| # | Document | What it is about | Read it if you | Status |
| :-: | --- | --- | --- | --- |
| 1 | [display-input-architecture.md](display-input-architecture.md) | The decisions and the layers: who owns what, the nine video modes, the `Surface` descriptor, capability levels (L0 to L2), `gfx2d`, the font service, `kbd`, the migration plan | want the big picture, or are planning or reviewing work on any layer | v0.2 draft. The newest document; it fixes the decisions |
| 2 | [libp3d-architecture.md](libp3d-architecture.md) | The graphics library for games: the Table Bank, scene structures (viewport, layer, sprite), the GPU call block, tile addressing, the asset pipeline | write games, shaders, the bank builder or the library | Design rev. 7, implementation status rev. 8. The file ends in section 6.1 (open-issues C1) |
| 3 | [screen-manager.md](screen-manager.md) | Several applications and one display: screens, focus, the frame queue and its pump, throttling of inactive screens, the system screen, palette sharing, syscalls, input routing, hot keys | work on the kernel, the shell or the syscall layer, or need to know what an application may call | v0.2 draft |
| 4 | [gpu-display-drivers.md](gpu-display-drivers.md) | The two singleton drivers under the manager: `gpu` (packet transport, firmware descriptor) and `display` (modes, Surfaces, flip, palette, V-Blank) | write or port the drivers, or the hardware layer | v0.2 draft |
| - | [open-issues.md](open-issues.md) | Conflicts between the documents, decisions that need an owner, editorial gaps | review the set or plan the next revision | living document |

## 2. How they fit together

```text
applications: LX-DOS console, .COM programs, games
      |   libp3d (scenes, shaders)               libp3d-architecture.md
Screen Manager   focus, palette, mode, input     screen-manager.md
      |
display          CRTC, modes, buffers, flip      gpu-display-drivers.md, section 5
      |          (mode table, Surface)           display-input-architecture.md, section 3
renderers over a Surface:
      gfx2d (CPU + DMA)  |  P3D (GPU)            architecture, sections 4 and 6  |  libp3d + gpu driver (drivers, section 4)
      |
services: font   drivers: kbd, dma, gpu, timer   architecture, sections 7 and 8
```

Dependencies between the documents (an arrow means "uses definitions from"):

```text
screen-manager  --->  gpu-display-drivers  --->  display-input-architecture
      |                                                   ^
      +---------------> libp3d-architecture --------------+   (GPU call ABI, Surface)
```

The architecture is the root. The two specifications under it (Screen Manager and drivers) and libp3d do not define each other's facts; they point to the owner (section 4).

## 3. Reading paths

| You are | Read, in this order |
| --- | --- |
| New to the project | architecture sections 1 to 4, then this map's section 4, then the document of your layer |
| Writing a game | libp3d sections 1 to 5, then Screen Manager sections 3, 6, 7 and 11 (what a screen is and which calls you have) |
| Writing the kernel or the shell | Screen Manager (all), architecture sections 8 and 9 |
| Writing a driver or firmware | drivers (all), libp3d section 5.1 (the call block), BIOS specification section 6 |
| Planning the migration from `vbuf` and `gfx8` | architecture sections 6 and 11 |

## 4. Who owns which fact

One fact lives in one place; every other document links to it. If you find a fact written in two places, one of them must become a link, and a difference between them goes to [open-issues.md](open-issues.md).

| Topic | Owner |
| --- | --- |
| Layers, ownership rules, design decisions, migration plan | architecture sections 1, 2 and 11 |
| Video modes (ids, sizes, bits per pixel), `surface_t`, capability levels, the panic routine | architecture sections 3 and 4 |
| `gfx2d` interface, font service, `kbd` model and key codes | architecture sections 6, 7 and 8 (separate documents are planned) |
| `display` driver: methods, modes, flip, palette, V-Blank hook | drivers section 5 |
| `gpu` driver: packet format and rules, firmware descriptor, status, recovery | drivers section 4 |
| Table Bank, `TableDesc`, scene structures, tile addressing | libp3d sections 3 to 5 |
| The GPU call block (`GpuArgs`, `SysArgs`) | libp3d section 5.1 (a planned extension: architecture section 10) |
| Assets and the bank builder | libp3d section 6 |
| Screens, focus, queue and pump, throttling, system screen, palette sharing, syscalls | Screen Manager |
| Input routing, hot keys, focus change | Screen Manager sections 9.1 and 11.1 |
| Driver architecture: VTable, slots, states, errors, calling convention | BIOS specification (outside this set) |

## 5. Terms

| Term | Meaning | Defined in |
| --- | --- | --- |
| Table Bank | a self-describing 64 KB bank that holds a whole scene | libp3d 1.1 and 3 |
| Surface (`surface_t`) | descriptor of a pixel buffer: address, size, pitch, bits per pixel, capabilities | architecture 3.1 |
| Display mode (`DISPLAY_MODE_*`) | one of nine combinations of buffer class and resolution | architecture 3 |
| Capability level (L0, L1, L2) | what the system can do: CPU only, blitter, GPU | architecture 4 |
| Packet | the unit the GPU driver sends: header and payload, opaque to the driver | drivers 4.2 |
| Screen, active screen, system screen | a client's drawing target; the one that has the focus; the kernel's own screen (screen 0) | Screen Manager 3 |
| Pump | the manager's engine that feeds queued calls to the GPU | Screen Manager 7.2 |
| Hook | a resident routine that the kernel calls after an interrupt event, without a context switch | drivers 4.10 and 7 |
| Hot key | a key combination absorbed by the manager that switches screens | Screen Manager 9.1 |

## 6. Planned documents

The architecture says that detailed specifications are written from it. Until then their contracts live in the architecture document:

| Planned document | Now in |
| --- | --- |
| `gfx2d` library specification | architecture section 6 |
| Font service specification | architecture section 7 |
| `kbd` driver specification | architecture section 8 |

## 7. References outside this set

| Document | Where | Used for |
| --- | --- | --- |
| BIOS Driver Architecture (`02-driver-architecture.md`) | `../bios/02-driver-architecture.md` | driver architecture: VTable and slot entries, states, errors, calling convention |
| LX MMU (`07-lx-mmu.md`) | `../main/07-lx-mmu.md` | banks and mapping |
| GPU Memory (`04_memory.md`) | `../../gpu/04_memory.md` | GPU memory layout |
| Scheduler specification (`18-multitasking`) | not linked | tasks, events, syscalls |
| Driver placement rules | not linked | where driver code and data live |
| Hardware specification | not linked | ports, registers, interrupt numbers |
| `p3d_abi.h` | source tree | the canonical definition of the libp3d structures |

The paths are those used in the original libp3d document; adjust them if the set lives in a different folder.

## 8. Conventions for this set

- **File names** are lowercase words joined by hyphens and describe the content, with no numbers. The reading order lives in this map, so adding a document never renames the others.
- **Every document** starts with a version table (version, date, changes) and a line that points back to this map. The libp3d document has no version table yet (open-issues C2).
- **Cross-references** use a file link and a section number, for example [drivers](gpu-display-drivers.md), section 5.
- **Statuses:** *draft* (contracts may still change), *current*, *superseded*.
- **Precedence:** the architecture fixes the decisions. When a specification disagrees with it, the specification follows the architecture and the difference is logged in open-issues until both agree.

## 9. History of this reorganization (2026-12-25)

| Old file | New file |
| --- | --- |
| `index.md` (it held the libp3d design) | [libp3d-architecture.md](libp3d-architecture.md); `index.md` is now this map |
| `01_display_controller.md` | [gpu-display-drivers.md](gpu-display-drivers.md) |
| `02_screen_manager.md` | [screen-manager.md](screen-manager.md) |
| `03_LX_Display_and_Input_Architecture.md` | [display-input-architecture.md](display-input-architecture.md) |

What changed in the bodies: the display driver contract of the architecture was merged into the drivers document and the Screen Manager changes of the architecture into the Screen Manager document, so each now lives in one place; the architecture keeps the rules and points there. Method tables use indices instead of byte offsets. The libp3d system block is no longer repeated in the Screen Manager document. The conflicts that could not be settled by the precedence rule are in [open-issues.md](open-issues.md).