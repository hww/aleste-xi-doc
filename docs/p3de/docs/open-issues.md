# LX Display documentation set: open issues and consistency log

Found when the documents were reorganized (2026-12-25). Map of the set: [index.md](index.md). Remove an entry when it is resolved and the documents agree.

**Precedence rule used.** The architecture ([display-input-architecture.md](display-input-architecture.md), 2026-12-17) is newer than the two specifications (2026-12-07) and says that it fixes the decisions. Where a specification disagreed with it, the specification was updated to follow the architecture (section B). Where the text could not be settled by that rule alone, the question is in section A.

## A. Decisions needed

| ID | Where | Problem | Proposal |
| --- | --- | --- | --- |
| A1 | libp3d 5.1; architecture 10; Screen Manager 11 | The GPU call block differs: the architecture drops the region origin (`org_x`, `org_y`) that libp3d and the earlier Screen Manager text define; `fb_pitch` and `fb_fmt` already exist in the client block (pixels and an enum, both `u16`) and the architecture adds them to the system block (bytes and bits per pixel, `u8` for the format). After the change the same data would live in two places with different units | Keep the block at 24 bytes. Move `fb_pitch` and `fb_fmt` to the system block only (filled by the manager from the Surface, in bytes and bits per pixel), make the client fields reserved, and keep the region origin. The shader prologue changes anyway (architecture 10) |
| A2 | Screen Manager 2, 6, 8, 9, 10; architecture 9.1 | A display mode per screen was deferred in the Screen Manager and introduced by the architecture. Consequences are not worked out: the mode of the system screen; the system overlay needs a mode that P3D supports (8 bpp); a mode change clears the buffers, so the old frame cannot stay on screen | The system screen uses one fixed 8 bpp mode. The overlay is not drawn in other modes. The blank period after a mode change is accepted (it is stated in Screen Manager 9) |
| A3 | Screen Manager 13 against architecture 4 and 6.3 | The Screen Manager says the console is a P3D client (a screen whose table bank holds a text window). The architecture says the console draws with `gfx2d` into a text Surface and is always on level L0, without the GPU. More generally, a CPU-rendered client does not fit the frame protocol of the manager, which is built on GPU calls (`submit`, `present`, queue, pump) | Add a second screen kind for CPU-rendered clients: it owns the Surface while it is active, and `present` means a flip request. Then the console is such a client. Needs a decision before the Screen Manager and `gfx2d` are specified |
| A4 | Screen Manager 10 against architecture 3 | The manager reserves a ramp of 16 palette entries for the system screen. Modes of 1, 2 and 4 bits per pixel have 2, 4 and 16 entries in total | Reserve entries only in the 8 bpp modes. In the other modes the system overlay is off (see A2) |
| A5 | Screen Manager 11 | Syscall convention: `A` = number, arguments in `HL` and `DE`, `BC` and index registers are scratch. The BIOS user environment (`env.asm`) takes `A` = function, the first argument in `C`, does not keep `BC`, `DE`, `HL`, and **keeps** `IX`, `IY` and the alternate set | Check against `18-multitasking` and use one convention |
| A6 | drivers 3; Screen Manager conventions | Both specifications cite placement rules (called v1.3): page 0 resident, page 1 overlay, page 2 data, page 3 system area. The BIOS specification 1.3 and `ovl.asm` put resident driver code and the slot tables in page 3 and link overlays to the window of their section (page 1). The number 1.3 also names two different documents (placement rules and the BIOS specification) | Name the placement rules by title, not by version, and align their page numbers with the BIOS specification. The placement rules were not available for this reorganization |
| A7 | architecture 9.3 against Screen Manager 3 and 15 | Default hot keys `Ctrl+F1 ... F8` select screens "0 to 7", but screen 0 is the system screen and there are up to 8 client screens | Client screens are 1 to 8, hot keys `Ctrl+F1 ... F8` select them, and the system screen has its own key |
| A8 | libp3d 3.1 against drivers 5.2 | libp3d says SBANK 2 and 3 are reserved for the visible and hidden framebuffers. The display driver decides where the buffers are, and their size now depends on the mode (16, 32 or 64 KB) | Keep the SBANK numbers as the current allocation and say that the Surface is the contract (a note was added to libp3d 3.1) |

## B. Applied from the newer document (please confirm)

| ID | What | Where |
| --- | --- | --- |
| B1 | Display driver: modes by id replace `DisplayMode` and `CMD_SET_CONFIG`; `display_surface` replaces `display_get_back`; `display_wait_vblank` takes a V-Blank count and a timeout (the architecture and the driver specification each had one); palette of `2^bpp` entries; four new methods (indices 11 to 14) | drivers 5 |
| B2 | Screen Manager 0.2: display mode per screen (removed from the deferred list); input is routed by the manager (the earlier text said the shell routes keys; architecture decision 7 gives it to the manager); the panic path is CPU-only (the earlier text used the GPU); `DSP_KEY` | Screen Manager 2, 8, 9, 9.1, 11, 11.1, 18 |
| B3 | Encodings proposed in this revision: `ScreenDesc.mode` in the former reserved byte; the input model in bits 3 and 2 of `ScreenDesc.flags`; `DSP_KEY` = 0x10; the indices 5 to 14 of the display methods and the register conventions of the new ones | Screen Manager 6, 11; drivers 5.5 |
| B4 | Method tables use indices instead of byte offsets: the slot size is 5 in BIOS 1.3 (the old tables assumed 3). The offset is `index x DRV_SLOT_SIZE` | drivers 4.8, 5.5 |
| B5 | The question "a buffer larger than one bank" is closed: every mode has a buffer of at most 64,000 bytes. The old example (320x240 at 8 bpp, 76,800 bytes) is not a supported mode | drivers 9; Screen Manager 19 |
| B6 | libp3d 5.1 said `load_words = 8` for a block that is 24 bytes (12 words everywhere else, including `CallRec.words`); corrected to 12. The `p3d_firmware_windows` spec (`ROM_ARGUMENTS`, 0x0FE0 to 0x0FEB) confirms 12 words | libp3d 5.1 |

## C. Editorial

| ID | Problem |
| --- | --- |
| C1 | The libp3d file ends in section 6.1 and the parts it refers to (section 6.2 onward, 6.5, 7, Appendix A) are missing. It also contains placeholders for the document generator (the double-brace `auto` and `ref` macros) that are filled from the `p3d.yaml` specs. It has no table of contents |
| C2 | Versioning differs: libp3d is "Design Revision 7 + Implementation Status Revision 8" with no version table, the other documents are v0.x with a table |
| C3 | `gfx2d`, the font service and `kbd` have contracts only inside the architecture (sections 6 to 8) and no specifications. The driver placement rules, the scheduler specification and the hardware specification are outside this set and were not available |
| C4 | The relative links to outside documents in libp3d, and in [index.md](index.md) section 7, assume the original folder layout |