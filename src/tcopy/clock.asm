; T-COPY - tcopy/clock.asm: TIME. The ROM counts ticks, but not while a sector moves:
; the disk driver keeps account of what it missed.

    INCLUDE "tiki.inc"
    INCLUDE "tcopy/tcopy.inc"

    PUBLIC  clock_measure, clock_start, clock, clock_stop, clock_go, clock_runs, tick_ms
    EXTERN  fd_lost, minutes, seconds, scr_time

    SECTION low
; clock_measure: how long is a tick? 8 ms by the ROM's settings. In MAME it is 16.
clock_measure:
    call    next_tick
    ld      bc, 0
    call    next_tick           ; 40 cycles a round with the wait states, 35 without:
    ld      hl, 1300            ; 800-900 rounds in 8 ms, twice as many in 16
    or      a
    sbc     hl, bc
    ld      a, 8
    jr      nc, cm_set
    add     a, a
cm_set:
    ld      (tick_ms), a
    ret
next_tick:                      ; counts rounds in BC
    ld      a, (ROM_TICKS)
    ld      e, a
nx_loop:
    inc     bc
    ld      a, (ROM_TICKS)
    cp      e
    jr      z, nx_loop
    ret

clock_start:
    ld      hl, 0
    ld      (clock_ms), hl
    ld      (seconds), hl       ; and minutes
    ld      a, 1
clock_go:                       ; A = what clock_stop gave
    ld      hl, 0
    ld      (fd_lost), hl
    ld      hl, (ROM_TICKS)
    ld      (clock_at), hl
    ld      (clock_runs), a
    ret
clock_stop:                     ; while it waits for somebody
    call    clock
    ld      hl, clock_runs
    ld      a, (hl)
    ld      (hl), 0
    ret

clock:                          ; brings TIME up to date. Often enough: each minute
    ld      a, (clock_runs)
    or      a
    ret     z
    ld      hl, (ROM_TICKS)
    ld      de, (clock_at)
    ld      (clock_at), hl
    or      a
    sbc     hl, de
    ld      a, (tick_ms)        ; x 8 or 16
ck_times:
    add     hl, hl
    srl     a
    cp      1
    jr      nz, ck_times
    ld      de, (fd_lost)
    add     hl, de
    ld      de, 0
    ld      (fd_lost), de
    ld      de, (clock_ms)
    add     hl, de
    ld      de, 1000
    ld      b, 0
ck_second:
    or      a
    sbc     hl, de
    jr      c, ck_rest
    inc     b
    push    hl
    ld      hl, seconds
    inc     (hl)
    ld      a, (hl)
    cp      60
    jr      c, ck_same
    ld      (hl), 0
    inc     hl                  ; minutes
    inc     (hl)
ck_same:
    pop     hl
    jr      ck_second
ck_rest:
    add     hl, de
    ld      (clock_ms), hl
    ld      a, b
    or      a
    ret     z
    jp      scr_time

    SECTION low_data
tick_ms:    defb 8
clock_at:   defw 0
clock_runs: defb 0              ; not before the work on the tracks begins
clock_ms:   defw 0              ; of the second that has begun
