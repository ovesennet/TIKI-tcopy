; T-COPY - tcopy/keyboard.asm: the keyboard, read straight from its matrix.

    INCLUDE "tiki.inc"
    INCLUDE "tcopy/tcopy.inc"
    INCLUDE "plat/keys.inc"

    PUBLIC  key_event, key_forget, key_flush, key_watch

SCAN_TICKS      equ 2           ; between two scans: longer than a key bounces
REPEAT_FIRST    equ 40          ; ticks before a held arrow key repeats ...
REPEAT_NEXT     equ 8           ; ... and between the repeats

    SECTION code
; -----------------------------------------------------------------------------
; key_event: A = a key that has just been pressed (keys.inc), carry = none.
; Up and down repeat while they are held.
; -----------------------------------------------------------------------------
key_event:
    ld      hl, (scan_at)
    call    since
    cp      SCAN_TICKS
    ret     c
    ld      hl, (ROM_TICKS)
    ld      (scan_at), hl
    di                          ; the ROM's timer scans too, and would move the column
    out     (PORT_KBD), a       ; back to the first one
    ld      hl, now
    ld      bc, KBD_COLUMNS * 256 + PORT_KBD
ke_scan:
    in      a, (c)
    cpl
    ld      (hl), a
    inc     hl
    djnz    ke_scan
    ei
    ld      hl, now             ; and those that key_watch has seen
    ld      de, seen
    ld      b, KBD_COLUMNS
ke_seen:
    ld      a, (de)
    or      (hl)
    ld      (hl), a
    xor     a
    ld      (de), a
    inc     hl
    inc     de
    djnz    ke_seen
    ld      hl, now
    ld      de, held
    ld      bc, KBD_COLUMNS * 256 ; C = the column's first key
ke_column:
    ld      a, (de)
    and     (hl)                ; forget those that are let go
    ld      (de), a
    cpl
    and     (hl)
    jr      nz, ke_new
    inc     hl
    inc     de
    ld      a, c
    add     a, 8
    ld      c, a
    djnz    ke_column
    ld      a, (last)           ; nothing new: is an arrow key held?
    cp      KEY_UP
    jr      z, ke_held
    cp      KEY_DOWN
    jr      nz, ke_none
ke_held:
    ld      hl, held + 8        ; both are in Y9
    ld      c, $10
    cp      KEY_UP
    jr      z, ke_bit
    ld      c, $80
ke_bit:
    ld      a, (hl)
    and     c
    jr      z, ke_none
    ld      hl, (pressed_at)
    call    since
    ld      hl, patience
    cp      (hl)
    ret     c
    ld      (hl), REPEAT_NEXT
    jr      ke_again
ke_none:
    ld      a, $FF
    ld      (last), a
    scf
    ret
ke_new:                         ; the lowest of the new ones; the others wait
    ld      b, a
    neg
    and     b
    ld      b, a
    ld      a, (de)
    or      b
    ld      (de), a
    dec     c
ke_number:
    inc     c
    srl     b
    jr      nc, ke_number
    ld      a, c
    ld      (last), a
    ld      a, REPEAT_FIRST
    ld      (patience), a
ke_again:
    ld      hl, (ROM_TICKS)
    ld      (pressed_at), hl
    ld      a, (last)
    or      a                   ; no carry
    ret

; -----------------------------------------------------------------------------
; key_watch: called by the disk driver at each sector, with interrupts off, when there is
; no time for more: remembers what is pressed for the next key_event. NZ = BRYT.
; -----------------------------------------------------------------------------
key_watch:
    out     (PORT_KBD), a
    ld      hl, seen
    ld      bc, KBD_COLUMNS * 256 + PORT_KBD
kw_scan:
    in      a, (c)
    cpl
    or      (hl)
    ld      (hl), a
    inc     hl
    djnz    kw_scan
    ld      a, (seen + KEY_BRYT / 8)
    and     1 << (KEY_BRYT & 7)
    ret

since:                          ; A = ticks since HL, at most 255
    ex      de, hl
    ld      hl, (ROM_TICKS)
    or      a
    sbc     hl, de
    ld      a, h
    or      a
    ld      a, l
    ret     z
    ld      a, 255
    ret

key_forget:                     ; what is held now does not count as pressed
    ld      hl, held
    ld      b, KBD_COLUMNS
kf_loop:
    ld      (hl), $FF
    inc     hl
    djnz    kf_loop
    ret

key_flush:                      ; and the ROM's queue is emptied for the command line
    call    ROM_CONST
    ret     z
    call    ROM_CONIN
    jr      key_flush

    SECTION bss
now:        defs KBD_COLUMNS
held:       defs KBD_COLUMNS
seen:       defs KBD_COLUMNS
last:       defs 1
patience:   defs 1
scan_at:    defs 2
pressed_at: defs 2
