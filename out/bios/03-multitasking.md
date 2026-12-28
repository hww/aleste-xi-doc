# Multitasking & Preemptive Scheduler (`MMU v4b`)

We have updated the driver specification to version 1.4 (`driver_architecture.md`) and aligned the memory model with `MMU v4b` / `Mapper v3` (`lx_mmu.md`):

- **Window 0 (`0000h–3FFFh`):** Permanently mapped BIOS kernel, interrupt vectors (`0000h`, `0020h`, `0028h`, `0038h`, `0066h`), scheduler, and resident BIOS routines.
- **Window 1 (`4000h–7FFFh`):** Temporarily mapped overlay window (`OVL_*_P1`) for private driver implementation code (`ovl_call` saves and restores Window 1 automatically).
- **Window 2 (`8000h–BFFFh`):** Temporarily mapped area for driver data, fonts, video tables, and DMA staging. Drivers save and restore Window 2 (`0xEE` / `0xFE`) whenever they change it.
- **Window 3 (`C000h–FFFFh`):** System area containing `DOS_TOP`, `DRV_CODE`, `DRV_DATA`, the 5-byte `DRV_VTABLE` (`0xFAC0..0xFF3F`, mirrored by the 1 KB user trampoline in each task's Window 3), and `DRV_KSTACK` (`0xFF40..0xFFFC`).

A driver may consist of resident code (`DRV_CODE`) and private overlay code (`OVL_*_P1`), or reside entirely in `DRV_CODE`. Overlay methods are invoked directly from `DRV_VTABLE` via 5-byte `VHOOK_OVL` descriptors (`RST 28h` -> `ovl_call`), eliminating intermediate resident stubs.

When switching tasks, the scheduler switches the task's kernel stack pointer (`SP`) and updates the User mapping set (`USER_SLOT = 0xFB` and `USER_BANK_0..3 = 0xFC..0xFF`), leaving the Supervisor mapping set (`0xEB..0xEF`) untouched.

```asm
; =============================================================================
; sched.asm - Multitasking DRAFT: TCB, switch_to, event queue, preemption
; Updated for MMU v4b / Mapper v3 (ports E8/E9, F0/F1, FB..FF).
;
; Principles:
;  1. The kernel is non-preemptive. A task is preempted only upon exiting an ISR to user mode.
;  2. Each task has its own kernel stack. Context switch = changing SP + User MMU map (FB..FF).
;  3. ISR (top half) pushes an event into the SPSC ring buffer and decrements the timeslice.
;     Queue processing (bottom half) runs in the kernel: in schedule and upon ISR exit.
;  4. Syscall ABI: A = syscall number, HL/DE = arguments, BC/IX/IY = scratch.
;     Return value: HL, A, F (CF=1 indicates an error).
;  5. AF' belongs to isr_wrap (ex af,af' instead of push). User code must not touch it.
; =============================================================================

MAXTASK  equ 8
T_SIZE   equ 32                 ; MAXTASK*T_SIZE = 256: таблица TCB = одна страница
KSTK     equ 128                ; стек ядра на задачу
QUANTUM  equ 5                  ; тиков на квант
NOBODY   equ 0FFh

; ---- TCB
T_KSP    equ 0                  ; dw  сохранённый SP ядра
T_KTOP   equ 2                  ; dw  вершина стека ядра этой задачи
T_STATE  equ 4
T_PRIO   equ 5                  ; больше = важнее; idle = 1
T_EVMASK equ 6                  ; каких событий ждёт
T_EVPEND equ 7                  ; какие пришли (бит = номер события)
T_ARG    equ 8                  ; dw аргумент последнего события
T_GEN    equ 10                 ; поколение ID
T_MAP    equ 11                 ; 5 байт: [USER_SLOT, USER_BANK_0, USER_BANK_1, USER_BANK_2, USER_BANK_3]

ST_FREE  equ 0
ST_READY equ 1                  ; и "выполняется": cur всегда READY
ST_WAIT  equ 2

EV_IRQ   equ 0                  ; аппаратное (arg = маска источников PIC)
EV_MSG   equ 1                  ; сообщение от другой задачи

; ---- очередь событий: запись 4 байта {dst, ev, arg_lo, arg_hi}
QSIZE    equ 128                ; 32 записи; head/tail - смещения в байтах
Q_ENT    equ 4

; ---- порты MMU v4b / Mapper v3
PORT_INT_OFF  equ 0E8h          ; sup_depth + 1 (маскирует INT, не трогает AF/IFF1)
PORT_INT_ON   equ 0E9h          ; sup_depth - 1
PORT_SYS_MODE equ 0F0h          ; GLOBAL_CTRL
PORT_EXIT     equ 0F1h          ; EXIT_STATUS (bit 3 = 0 взводит выход в User на RET)
PORT_USLOT    equ 0FBh          ; USER_SLOT
PORT_UBANK0   equ 0FCh          ; USER_BANK_0 (0000-3FFFh)
PORT_UBANK1   equ 0FDh          ; USER_BANK_1 (4000-7FFFh)
PORT_UBANK2   equ 0FEh          ; USER_BANK_2 (8000-BFFFh)
PORT_UBANK3   equ 0FFh          ; USER_BANK_3 (C000-FFFFh, содержит 1 КБ трамплин 0xFAC0..0xFF3F)

EV_OWN_LO equ ev_tab & 0FFh
EV_BIT_LO equ (ev_tab + 8) & 0FFh

; =============================================================================
; ВХОДЫ ИЗ USER-РЕЖИМА
; =============================================================================

; ---- syscall: вход по OUT (F2h),A. Supervisor, hardware уже сделал sup_depth + 1.
k_entry:
        ld   (tmp_usp),sp
        ld   sp,(cur_ktop)       ; стек ядра текущей задачи
        ld   bc,(tmp_usp)
        push bc                  ; кадр: [USP]
        ld   c,a                 ; C = номер функции
        xor  a
        ld   (ctx_user),a
        out  (PORT_INT_ON),a     ; sup_depth: 1 -> 0 (восстанавливаем прерывания пользователя)
        ld   a,c
        cp   NFUNC
        jr   nc,k_bad
        add  a,a
        ld   c,a
        ld   b,0
        push hl                  ; сохранить аргумент
        ld   hl,sys_tab
        add  hl,bc
        ld   c,(hl)
        inc  hl
        ld   b,(hl)
        pop  hl
        push bc
        pop  ix                  ; IX = обработчик
        call k_jpix
        jp   sys_return
k_bad:  scf
        jp   sys_return
k_jpix: jp   (ix)

; ---- выход из syscall: HL, A, F = результат; на стеке ядра [USP]
sys_return:
        pop  ix                  ; IX = SP пользователя (IX - scratch по ABI)
        push af
        out  (PORT_INT_OFF),a    ; sup_depth: 0 -> 1 (маскируем до RET)
        xor  a
        out  (PORT_EXIT),a       ; взводим выход в User (bit 3 = 0)
        ld   a,1
        ld   (ctx_user),a
        pop  af
        ld   sp,ix
        ret                      ; MMU выходит в User на M1 этого RET и делает sup_depth - 1
; ---- прерывание (0038h: JP isr_wrap)
isr_wrap:
        ex   af,af'              ; AF' - собственность ISR
        ld   a,(ctx_user)
        or   a
        jr   z,isr_kern
        ; --- прервали пользователя: hardware сделал sup_depth + 1 (маскировано)
        ld   (tmp_usp),sp
        ld   sp,(cur_ktop)
        ex   af,af'              ; AF пользователя на месте
        push af
        push hl
        ld   hl,(tmp_usp)
        push hl                  ; кадр: [USP][HL][AF]
        xor  a
        ld   (ctx_user),a
        call isr_fast            ; sup_depth == 1: верхняя половина не прерывается
        out  (PORT_INT_ON),a     ; sup_depth: 1 -> 0 (нижняя половина прерываема)
        ld   a,(ev_pending)
        or   a
        call nz,evq_drain        ; нижняя половина: разбор очереди
        ld   a,(need_resched)
        or   a
        jr   z,irq_return
        push bc                  ; вытеснение: досохранить остальные регистры
        push de
        push ix
        push iy
        call schedule            ; вернёмся сюда, когда задачу снова выберут
        pop  iy
        pop  ix
        pop  de
        pop  bc
irq_return:
        out  (PORT_INT_OFF),a    ; sup_depth: 0 -> 1 (маскируем перед возвратом в User)
        xor  a
        out  (PORT_EXIT),a       ; взводим выход в User (bit 3 = 0)
        ld   a,1
        ld   (ctx_user),a
        pop  hl                  ; USP
        ld   (tmp_usp),hl
        pop  hl                  ; HL пользователя
        pop  af                  ; AF пользователя
        ld   sp,(tmp_usp)
        ret                      ; выход в User на M1 этого RET, sup_depth: 1 -> 0

; ---- прервали ядро: стек валиден, только кладём событие, не переключаемся
isr_kern:
        ex   af,af'
        push af
        push hl
        call isr_fast
        pop  hl
        pop  af
        ei
        reti

; ---- верхняя половина: всё, что обязано выполниться в ISR
isr_fast:
        push bc
        push de
        push hl
        ; >>> ВАШ КОД: прочитать и квитировать PIC, получить маску источников в HL
        ld   hl,0
        ld   b,EV_IRQ
        call evq_put
        ld   hl,cur_quant
        dec  (hl)
        jr   nz,if_done
        ld   (hl),1
        ld   a,1
        ld   (need_resched),a
if_done:
        pop  hl
        pop  de
        pop  bc
        ret

; =============================================================================
; ОЧЕРЕДЬ СОБЫТИЙ
; =============================================================================

evq_put:
        ld   a,(q_head)
        ld   e,a
        add  a,Q_ENT
        and  QSIZE-1
        ld   c,a
        ld   a,(q_tail)
        cp   c
        jr   z,evq_full
        ld   d,evq >> 8
        ld   a,NOBODY
        ld   (de),a
        inc  e
        ld   a,b
        ld   (de),a
        inc  e
        ld   a,l
        ld   (de),a
        inc  e
        ld   a,h
        ld   (de),a
        ld   a,c
        ld   (q_head),a
        ld   a,1
        ld   (ev_pending),a
        ret
evq_full:
        ld   hl,q_drop
        inc  (hl)
        ret

evq_drain:
        xor  a
        ld   (ev_pending),a
dr_next:
        ld   a,(q_tail)
        ld   e,a
        ld   a,(q_head)
        cp   e
        ret  z
        ld   d,evq >> 8
        ld   a,(de)
        ld   b,a
        inc  e
        ld   a,(de)
        ld   c,a
        inc  e
        ld   a,(de)
        ld   l,a
        inc  e
        ld   a,(de)
        ld   h,a
        inc  e
        ld   a,e
        and  QSIZE-1
        ld   (q_tail),a
        call deliver
        jr   dr_next

deliver:
        ld   a,b
        cp   NOBODY
        jr   nz,dv_have
        ld   a,c
        or   EV_OWN_LO
        ld   e,a
        ld   d,ev_tab >> 8
        ld   a,(de)
dv_have:
        cp   MAXTASK
        ret  nc
        rrca
        rrca
        rrca
        ld   e,a
        ld   d,tcb >> 8
        push de
        pop  ix
        ld   (ix+T_ARG),l
        ld   (ix+T_ARG+1),h
        ld   a,c
        or   EV_BIT_LO
        ld   e,a
        ld   d,ev_tab >> 8
        ld   a,(de)
        or   (ix+T_EVPEND)
        ld   (ix+T_EVPEND),a
        ld   a,(ix+T_STATE)
        cp   ST_WAIT
        ret  nz
        ld   a,(ix+T_EVMASK)
        and  (ix+T_EVPEND)
        ret  z
        ld   (ix+T_STATE),ST_READY
        ld   a,(ix+T_PRIO)
        ld   hl,cur_prio
        cp   (hl)
        ret  z
        ret  c
        ld   a,1
        ld   (need_resched),a
        ret

; =============================================================================
; ПЛАНИРОВЩИК
; =============================================================================

schedule:
        ld   a,(ev_pending)
        or   a
        call nz,evq_drain
        xor  a
        ld   (need_resched),a
        ld   a,QUANTUM
        ld   (cur_quant),a
        ld   hl,(cur)
        ld   d,h
        ld   e,l
        ld   b,MAXTASK
        ld   c,0
sc_loop:
        ld   a,e
        add  a,T_SIZE
        ld   e,a
        push de
        pop  ix
        ld   a,(ix+T_STATE)
        cp   ST_READY
        jr   nz,sc_skip
        ld   a,(ix+T_PRIO)
        cp   c
        jr   c,sc_skip
        jr   z,sc_skip
        ld   c,a
        ld   h,d
        ld   l,e
sc_skip:
        djnz sc_loop
        ld   de,(cur)
        or   a
        sbc  hl,de
        ret  z
        add  hl,de
        jp   switch_to

switch_to:
        ld   de,(cur)
        push de
        pop  iy                  ; IY -> старая задача
        push hl
        pop  ix                  ; IX -> новая задача
        ld   hl,0
        add  hl,sp
        ld   (iy+T_KSP),l
        ld   (iy+T_KSP+1),h
        ; Полная карта пользователя (5 регистров Mapper v3: FB..FF)
        ld   a,(ix+T_MAP+0)
        out  (PORT_USLOT),a
        ld   a,(ix+T_MAP+1)
        out  (PORT_UBANK0),a
        ld   a,(ix+T_MAP+2)
        out  (PORT_UBANK1),a
        ld   a,(ix+T_MAP+3)
        out  (PORT_UBANK2),a
        ld   a,(ix+T_MAP+4)
        out  (PORT_UBANK3),a
        ld   (cur),ix
        ld   l,(ix+T_KTOP)
        ld   h,(ix+T_KTOP+1)
        ld   (cur_ktop),hl
        ld   a,(ix+T_PRIO)
        ld   (cur_prio),a
        ld   l,(ix+T_KSP)
        ld   h,(ix+T_KSP+1)
        ld   sp,hl
        ret

task_create:
        push ix
        pop  hl
        ld   h,0
        add  hl,hl
        add  hl,hl
        ld   bc,kstk + KSTK
        add  hl,bc
        ld   (ix+T_KTOP),l
        ld   (ix+T_KTOP+1),h
        dec  hl
        ld   (hl),d
        dec  hl
        ld   (hl),e
        dec  hl
        ld   (hl),sys_return >> 8
        dec  hl
        ld   (hl),sys_return & 0FFh
        ld   (ix+T_KSP),l
        ld   (ix+T_KSP+1),h
        ld   (ix+T_EVMASK),0
        ld   (ix+T_EVPEND),0
        ld   (ix+T_STATE),ST_READY
        ret

idle:
        ei
        call schedule
id_wait:
        di
        ld   a,(ev_pending)
        ld   hl,need_resched
        or   (hl)
        jr   nz,idle
        ei
        halt
        jr   id_wait

sys_exit:
        ld   ix,(cur)
        ld   (ix+T_STATE),ST_FREE
        call schedule
        jr   \$

sys_yield:
        call schedule
        or   a
        ret

sys_wait:
        ld   ix,(cur)
        ld   (ix+T_EVMASK),l
sw_again:
        ld   a,(ix+T_EVMASK)
        and  (ix+T_EVPEND)
        jr   nz,sw_got
        ld   (ix+T_STATE),ST_WAIT
        call schedule
        ld   ix,(cur)
        jr   sw_again
sw_got:
        ld   b,a
        cpl
        and  (ix+T_EVPEND)
        ld   (ix+T_EVPEND),a
        ld   l,(ix+T_ARG)
        ld   h,(ix+T_ARG+1)
        ld   a,b
        or   a
        ret

sys_send:
        ld   a,e
        cp   8
        jr   c,ss_ok
        scf
        ret
ss_ok:  ld   b,d
        ld   c,e
        call deliver
        ld   a,(need_resched)
        or   a
        call nz,schedule
        xor  a
        ret

sys_tab: dw  sys_exit, sys_yield, sys_wait, sys_send
NFUNC   equ (\$ - sys_tab) / 2

cur:          dw 0
cur_ktop:     dw 0
cur_prio:     db 1
cur_quant:    db QUANTUM
ctx_user:     db 0
need_resched: db 0
ev_pending:   db 0
q_head:       db 0
q_tail:       db 0
q_drop:       db 0
tmp_usp:      dw 0

        ds   (256 - (\$ & 255)) & 255
tcb:    ds   MAXTASK * T_SIZE
evq:    ds   QSIZE
ev_tab: ds   8, NOBODY
        db   01h,02h,04h,08h,10h,20h,40h,80h
kstk:   ds   MAXTASK * KSTK
```

*End of document.*
