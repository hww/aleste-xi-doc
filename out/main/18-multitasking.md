# Multitasking

We have updated the driver specification to version 1.3 and established the following architectural rules:

- Page 0 — permanently mapped area: kernel, interrupt vectors, resident code, and public driver entry points.
- Page 1 — temporarily mapped overlay for private driver code.
- Page 2 — temporarily mapped area for driver data and workspace. Each driver uses it as needed.
- Page 3 — system area: driver parameters and state, VTable, and supervisor stack. The active supervisor stack must always remain mapped.

A driver may consist of resident and private parts, or reside entirely in resident memory. All public methods and all VTable entry points are located in the resident part. The VTable never contains direct jumps into overlay code.

When temporarily modifying Page 1 or Page 2, a driver is responsible for saving the previous mapping and restoring it before returning. Only the pages that are actually modified are saved. This ensures proper call nesting between drivers.

The method `ensure_memory_context` is intended for a different layer: configuring the full memory context when transitioning between the kernel and user environments. It is not used for temporary page switching within a driver call chain.

Thus, the architecture for driver placement and interaction is defined. The placement of LX-DOS, inter-component call organization, and interaction with ISRs belong to the next layer of the system architecture and must be addressed separately.
asm

```asm
; =============================================================================
; sched.asm - Multitasking DRAFT: TCB, switch_to, event queue, preemption
; Untested and unbuilt. Demonstrates the concept. Pasmo syntax (like systest.asm).
; Replaces k_entry / isr_wrap from systest.asm.
;
; Principles
;  1. The kernel is non-preemptive. A task is preempted only upon exiting an ISR to user mode.
;  2. Each task has its own kernel stack. Context switch = changing SP + MMU map.
;  3. ISR (top half) only pushes an event into the ring buffer and decrements the timeslice.
;     Queue processing (bottom half) is handled by the kernel: in schedule and upon ISR exit.
;     Cooperative and preemptive paths share the same evq_drain and schedule routines.
;  4. Queue = SPSC (single-producer ISR, single-consumer kernel) ring buffer. Indices
;     are single-byte and written with a single instruction, so DI is not needed.
;  5. Syscall ABI: A = syscall number, HL/DE = arguments, BC/IX/IY = scratch.
;     Return value: HL, A, F (C=1 indicates an error).
;  6. AF' belongs to isr_wrap (ex af,af' instead of push). User code must not touch it.
;  7. Return to user mode always happens with EI. IFF is not stored per task (see notes).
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
T_GEN    equ 10                 ; поколение ID (в эскизе не используется)
T_MAP    equ 11                 ; 5 байт: значения регистров MMU задачи

ST_FREE  equ 0
ST_READY equ 1                  ; и "выполняется": cur всегда READY
ST_WAIT  equ 2

EV_IRQ   equ 0                  ; аппаратное (arg = маска источников PIC)
EV_MSG   equ 1                  ; сообщение от другой задачи

; ---- очередь событий: запись 4 байта {dst, ev, arg_lo, arg_hi}
QSIZE    equ 128                ; 32 записи; head/tail - смещения в байтах
Q_ENT    equ 4

; ---- порты MMU. E8/E9/FB взяты из systest.asm, остальные добавьте сами
CTRL_USR equ 06h
CTRL_SUP equ 07h
MAP0     equ 0E8h
MAP1     equ 0E9h
MAP2     equ 0FBh

EV_OWN_LO equ ev_tab & 0FFh         ; таблица владельцев событий (8 байт)
EV_BIT_LO equ (ev_tab + 8) & 0FFh   ; таблица масок 1<<ev (8 байт)

; =============================================================================
; ВХОДЫ ИЗ USER-РЕЖИМА
; =============================================================================

; ---- syscall: из WRAP (OUT (F2h),A; JP k_entry). Supervisor, прерывания заблокированы.
k_entry:
        ld   (tmp_usp),sp
        ld   sp,(cur_ktop)       ; стек ядра текущей задачи
        ld   bc,(tmp_usp)
        push bc                  ; кадр: [USP]
        ld   c,a                 ; C = номер функции
        xor  a
        ld   (ctx_user),a
        ld   a,CTRL_SUP
        out  (0F0h),a            ; снять блокировку
        ei                       ; ядро работает с разрешёнными прерываниями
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
        ld   a,CTRL_USR
        out  (0F0h),a            ; армировать выход, заблокировать прерывания
        ld   a,1
        ld   (ctx_user),a
        pop  af
        ld   sp,ix
        ret                      ; MMU выходит в user на M1 этого RET

; ---- прерывание (0038h: JP isr_wrap)
isr_wrap:
        ex   af,af'              ; AF' - собственность ISR
        ld   a,(ctx_user)
        or   a
        jr   z,isr_kern
        ; --- прервали пользователя: SP чужой, ничего не пушим до смены стека
        ld   (tmp_usp),sp
        ld   sp,(cur_ktop)
        ex   af,af'              ; AF пользователя на месте
        push af
        push hl
        ld   hl,(tmp_usp)
        push hl                  ; кадр: [USP][HL][AF]
        xor  a
        ld   (ctx_user),a
        call isr_fast            ; IFF=0: верхняя половина не прерывается
        ei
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
        ei
        ld   a,CTRL_USR
        out  (0F0h),a            ; армировать выход, заблокировать прерывания
        ld   a,1
        ld   (ctx_user),a
        pop  hl                  ; USP
        ld   (tmp_usp),hl
        pop  hl                  ; HL пользователя
        pop  af                  ; AF пользователя
        ld   sp,(tmp_usp)
        ret                      ; в user, туда, где прервали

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
        ld   hl,cur_quant        ; тик: квант вышел -> попросить перепланирование
        dec  (hl)
        jr   nz,if_done
        ld   (hl),1              ; если сейчас нельзя - повторим на следующем тике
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

; ---- писатель (только ISR, IFF=0). Вход: B = ev, HL = arg. Портит A, C, DE
evq_put:
        ld   a,(q_head)
        ld   e,a                 ; E = куда писать
        add  a,Q_ENT
        and  QSIZE-1
        ld   c,a                 ; C = новый head
        ld   a,(q_tail)
        cp   c
        jr   z,evq_full          ; полно: теряем уведомление, считаем
        ld   d,evq >> 8
        ld   a,NOBODY
        ld   (de),a              ; dst: определит ядро по таблице владельцев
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
        ld   (q_head),a          ; публикуем ПОСЛЕДНИМ (одна 8-битная запись)
        ld   a,1
        ld   (ev_pending),a
        ret
evq_full:
        ld   hl,q_drop
        inc  (hl)
        ret

; ---- читатель (только ядро): забрать всё и раздать по задачам
evq_drain:
        xor  a
        ld   (ev_pending),a      ; сбросить ДО чтения: опоздавший снова поднимет флаг
dr_next:
        ld   a,(q_tail)
        ld   e,a
        ld   a,(q_head)
        cp   e
        ret  z                   ; пусто
        ld   d,evq >> 8
        ld   a,(de)
        ld   b,a                 ; B = dst
        inc  e
        ld   a,(de)
        ld   c,a                 ; C = ev
        inc  e
        ld   a,(de)
        ld   l,a
        inc  e
        ld   a,(de)
        ld   h,a                 ; HL = arg
        inc  e
        ld   a,e
        and  QSIZE-1
        ld   (q_tail),a          ; слот свободен
        call deliver
        jr   dr_next

; ---- доставка: B = dst (NOBODY = по таблице), C = ev (0..7), HL = arg
; Вызывается только из ядра (drain и sys_send), поэтому с ISR не гоняется.
deliver:
        ld   a,b
        cp   NOBODY
        jr   nz,dv_have
        ld   a,c
        or   EV_OWN_LO
        ld   e,a
        ld   d,ev_tab >> 8
        ld   a,(de)              ; владелец этого события
dv_have:
        cp   MAXTASK
        ret  nc                  ; нет владельца или мусор
        rrca
        rrca
        rrca                     ; A = idx*32
        ld   e,a
        ld   d,tcb >> 8
        push de
        pop  ix                  ; IX -> TCB получателя
        ld   (ix+T_ARG),l
        ld   (ix+T_ARG+1),h      ; аргумент: "последний выигрывает" (уведомление)
        ld   a,c
        or   EV_BIT_LO
        ld   e,a
        ld   d,ev_tab >> 8
        ld   a,(de)              ; A = 1 << ev
        or   (ix+T_EVPEND)
        ld   (ix+T_EVPEND),a
        ld   a,(ix+T_STATE)
        cp   ST_WAIT
        ret  nz
        ld   a,(ix+T_EVMASK)
        and  (ix+T_EVPEND)
        ret  z                   ; ждёт другого
        ld   (ix+T_STATE),ST_READY
        ld   a,(ix+T_PRIO)
        ld   hl,cur_prio
        cp   (hl)
        ret  z
        ret  c
        ld   a,1                 ; проснулась важнее текущей
        ld   (need_resched),a
        ret

; =============================================================================
; ПЛАНИРОВЩИК
; =============================================================================

; ---- выбрать лучшую READY (при равенстве - следующая по кругу) и переключиться.
; Вызывается только из ядра. Все регистры - scratch.
schedule:
        ld   a,(ev_pending)
        or   a
        call nz,evq_drain        ; кооперативная точка разбора очереди
        xor  a
        ld   (need_resched),a
        ld   a,QUANTUM
        ld   (cur_quant),a
        ld   hl,(cur)            ; HL = лучший кандидат
        ld   d,h
        ld   e,l                 ; DE = бегунок
        ld   b,MAXTASK
        ld   c,0                 ; лучший приоритет
sc_loop:
        ld   a,e
        add  a,T_SIZE            ; TCB в странице 256 байт: перенос не нужен, wrap бесплатный
        ld   e,a
        push de
        pop  ix
        ld   a,(ix+T_STATE)
        cp   ST_READY
        jr   nz,sc_skip
        ld   a,(ix+T_PRIO)
        cp   c
        jr   c,sc_skip           ; не лучше
        jr   z,sc_skip           ; равный: оставляем первого после cur (round-robin)
        ld   c,a
        ld   h,d
        ld   l,e
sc_skip:
        djnz sc_loop
        ld   de,(cur)
        or   a
        sbc  hl,de
        ret  z                   ; остаёмся на той же задаче
        add  hl,de               ; HL = новый TCB
        jp   switch_to           ; JP: его RET вернёт в вызывающего за новую задачу

; ---- HL = TCB новой задачи (≠ cur)
; Идея: возврат (RET) идёт на адрес, лежащий на стеке НОВОЙ задачи.
;   - у ожидавшей: точка за её `call schedule`
;   - у только что созданной: sys_return (см. task_create)
switch_to:
        ld   de,(cur)
        push de
        pop  iy                  ; IY -> старая
        push hl
        pop  ix                  ; IX -> новая
        ld   hl,0
        add  hl,sp
        ld   (iy+T_KSP),l
        ld   (iy+T_KSP+1),h      ; SP ядра старой сохранён
        ; карта пользователя. Оптимизация: пропускать, если карты совпадают
        ld   a,(ix+T_MAP+0)
        out  (MAP0),a
        ld   a,(ix+T_MAP+1)
        out  (MAP1),a
        ld   a,(ix+T_MAP+2)
        out  (MAP2),a
        ; >>> добавьте OUT для 4-го и 5-го регистров (T_MAP+3, T_MAP+4)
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

; ---- создать задачу. IX = TCB (prio и T_MAP заполнены), DE = начальный USP
; (по адресу USP в памяти задачи уже лежит адрес входа, как USTACK-2 в systest)
task_create:
        push ix
        pop  hl
        ld   h,0                 ; HL = idx*32 (TCB выровнена на 256)
        add  hl,hl
        add  hl,hl               ; idx*128
        ld   bc,kstk + KSTK
        add  hl,bc               ; HL = вершина стека ядра
        ld   (ix+T_KTOP),l
        ld   (ix+T_KTOP+1),h
        dec  hl
        ld   (hl),d
        dec  hl
        ld   (hl),e              ; [USP]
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

; ---- idle: задача 0, только ядро. HALT, пока нечего делать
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
        halt                     ; EI+HALT атомарны: событие не потеряется
        jr   id_wait

; =============================================================================
; SYSCALL-ы. Вход: HL, DE - аргументы. Выход: HL, A, F
; =============================================================================
sys_exit:
        ld   ix,(cur)
        ld   (ix+T_STATE),ST_FREE
        call schedule            ; не вернётся: FREE больше не выбирается
        jr   $

sys_yield:
        call schedule
        or   a
        ret

; ждать события. L = маска (бит = номер события). Возврат: A = пришедшие биты, HL = arg
sys_wait:
        ld   ix,(cur)
        ld   (ix+T_EVMASK),l
sw_again:
        ld   a,(ix+T_EVMASK)
        and  (ix+T_EVPEND)
        jr   nz,sw_got
        ld   (ix+T_STATE),ST_WAIT
        call schedule            ; deliver() вернёт нас в READY
        ld   ix,(cur)            ; IX после переключения чужой: перечитать
        jr   sw_again
sw_got:
        ld   b,a
        cpl
        and  (ix+T_EVPEND)
        ld   (ix+T_EVPEND),a     ; забрали биты
        ld   l,(ix+T_ARG)
        ld   h,(ix+T_ARG+1)
        ld   a,b
        or   a                   ; C=0
        ret

; отправить событие. D = получатель (индекс), E = ev (0..7), HL = arg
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
        call nz,schedule         ; получатель важнее: отдать CPU сразу
        xor  a
        ret

sys_tab: dw  sys_exit, sys_yield, sys_wait, sys_send
NFUNC   equ ($ - sys_tab) / 2

; =============================================================================
; ДАННЫЕ
; =============================================================================
cur:          dw 0              ; TCB текущей задачи
cur_ktop:     dw 0              ; вершина её стека ядра (копия T_KTOP)
cur_prio:     db 1
cur_quant:    db QUANTUM
ctx_user:     db 0              ; 1 = выполняется user-код
need_resched: db 0
ev_pending:   db 0
q_head:       db 0
q_tail:       db 0
q_drop:       db 0
tmp_usp:      dw 0

        ds   (256 - ($ & 255)) & 255
tcb:    ds   MAXTASK * T_SIZE   ; задача 0 = idle
evq:    ds   QSIZE              ; кольцо; сразу за ним ev_tab (смещение 128, кратно 16)
ev_tab: ds   8, NOBODY          ; ev -> индекс задачи-владельца (kernel_init заполняет)
        db   01h,02h,04h,08h,10h,20h,40h,80h
kstk:   ds   MAXTASK * KSTK
```

---

*End of document.*
