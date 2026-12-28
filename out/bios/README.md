# Aleste LX BIOS & System Software

This section covers the system-software architecture of Aleste LX running on top of `MMU v4b` and `Mapper v3`:

- **[Driver Architecture Specification (v1.4)](./02-driver-architecture.md)** — unified 5-byte `DRV_VTABLE` hooks (`VHOOK_DIRECT`, `VHOOK_OVL` via `RST 28h`, `VHOOK_USER` via `RST 20h` + `RET`), 1 KB user-space trampoline (`0xFAC0..0xFF3F` = 230 slots), Window 3 system layout, and build-time ABI verification (`mkrom`).
- **[Multitasking & Preemptive Scheduler](./03-multitasking.md)** — task control blocks (`TCB`), SPSC event queues, hardware `INT_OFF`/`INT_ON` critical sections, and context switching (`sched.asm`).
