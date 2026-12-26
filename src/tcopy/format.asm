; T-COPY - tcopy/format.asm: the FORMAT command. A page in the grids' place, where the drive and
; the options are chosen, then the work, which is FORMAT's in copy.asm, and then the question
; about one more disk. While the page is shown, format_keys are the keys.

    INCLUDE "tcopy/tcopy.inc"
    INCLUDE "plat/keys.inc"

    PUBLIC  key_format, format_keys, pg_format
    EXTERN  mode, start_track, end_hand, side_hand, target, format_size, verify, errors, message
    EXTERN  set_mode, change_field, key_target, key_colours, key_dark, show_page, say
    EXTERN  scr_value, scr_drives, fill, nth_text, on_off, pg_draw, pg_text, names, format_facts
    EXTERN  take_drives, run, run_ended, finished, ask, fd_exit
    EXTERN  msg_which_drive, msg_options, msg_again, msg_again_bad, msg_done, msg_ready
    EXTERN  COL_BLACK, COL_LIME, COL_G5, COL_BLUE, COL_WHITE, COL_LINE

R_DRIVE         equ 0           ; rows that can be chosen
R_SIZE          equ 1
R_VERIFY        equ 2
R_ROWS          equ 3
WORDS           equ 33          ; bytes
VALUES          equ 63
HINT            equ 95
FACTS           equ 5           ; for each size

    SECTION code
key_format:
    ld      a, (mode)
    ld      (old_mode), a
    xor     a                   ; R_DRIVE
    ld      (row), a
    ld      a, M_FORMAT
    call    set_mode
    ld      hl, msg_which_drive
fm_open:                        ; HL = the message
    ld      a, FORMAT_AT
    jp      show_page

fm_leave:
    ld      a, (old_mode)
    call    set_mode
    xor     a
    jp      show_page

fm_drive_a:
    xor     a
    jr      fm_drive
fm_drive_b:
    ld      a, 1
fm_drive:                       ; and on to the options
    ld      (target), a
    call    scr_drives
    ld      a, COL_BLACK
    call    fm_line
    ld      a, R_SIZE
    ld      (row), a
    jr      fm_changed

fm_up:
    ld      c, R_ROWS - 1
    jr      fm_move
fm_down:
    ld      c, 1
fm_move:
    ld      a, COL_BLACK
    push    bc
    call    fm_line
    pop     bc
    ld      a, (row)
    add     a, c
    cp      R_ROWS
    jr      c, fm_row
    sub     R_ROWS
fm_row:
    ld      (row), a
    call    fm_mark
fm_say:                         ; what can be done in this row
    ld      hl, msg_which_drive
    ld      a, (row)
    or      a
    jp      z, say
    ld      hl, msg_options
    jp      say

fm_less:
    ld      c, -1
    jr      fm_change
fm_more:
    ld      c, 1
fm_change:
    ld      a, (row)
    or      a
    jr      nz, fm_option
    call    key_target
    jr      fm_changed
fm_option:                      ; the same as in the fields above
    ld      b, a
    ld      a, F_TARGET + R_SIZE
    sub     b
    call    change_field
fm_changed:
    ld      de, LIST_Y * 256 + VALUES
    ld      bc, 30 * 256 + 88
    ld      a, COL_BLACK
    call    fill
    call    fm_values
    jr      fm_say

; -----------------------------------------------------------------------------
; G: formats, always the whole disk. What it needs to ask is asked as for G in the menu. If it does
; not come to the end, the page is back with the reason.
; -----------------------------------------------------------------------------
fm_go:
    ld      a, (row)            ; the drive must be chosen first
    or      a
    ret     z
    xor     a
    ld      (start_track), a
    ld      (end_hand), a
    ld      (side_hand), a
    ld      a, F_START
    call    scr_value
    call    take_drives
fm_again:
    call    run
    push    hl
    ld      a, (finished)
    or      a
    jr      z, fm_failed
    ld      hl, msg_again
    ld      a, (errors)
    or      a
    jr      z, fm_ask
    ld      hl, msg_again_bad
fm_ask:
    call    ask
    pop     hl
    jr      z, fm_again
    ld      de, msg_done        ; that has been said
    or      a
    sbc     hl, de
    add     hl, de
    jr      nz, fm_tell
    ld      hl, msg_ready
fm_tell:
    call    say
    call    fd_exit
    ld      a, (old_mode)
    call    set_mode
    jp      run_ended
fm_failed:
    call    fd_exit
    ld      hl, msg_ready       ; for the grid, after the page
    ld      (message), hl
    pop     hl
    call    fm_open
    jp      run_ended

; -----------------------------------------------------------------------------
; The page. E = WORDS. The place is blank already.
; -----------------------------------------------------------------------------
pg_format:
    ld      a, HELP_PAGES + 1
    call    pg_draw             ; HL = the text after it: format_hint
    ld      de, LIST_Y * 256 + HINT + 3
    ld      bc, 3 * 256 + COL_WHITE
    call    fm_texts
    ld      de, LIST_Y * 256 + HINT
    ld      bc, 1 * 256 + R_ROWS * 10 - 1
    ld      a, COL_LINE
    call    fill
fm_values:
    ld      de, LIST_Y * 256 + VALUES
    ld      c, COL_LIME
    ld      a, (target)
    ld      hl, drives
    call    fm_value
    ld      a, (format_size)
    cp      1                   ; (there is an empty text after the first name)
    ccf
    adc     a, 0
    ld      hl, names
    call    fm_value
    ld      a, (verify)
    ld      hl, on_off
    call    fm_value
    ld      c, COL_G5
    ld      d, LIST_Y + 40
    ld      a, (format_size)
    ld      b, a
    add     a, a
    add     a, a
    add     a, b
    ld      hl, format_facts
    call    nth_text
    ld      b, FACTS
    call    fm_texts
fm_mark:                        ; a line under the chosen row
    ld      a, COL_BLUE
fm_line:
    push    af
    ld      a, (row)
    add     a, a
    ld      b, a
    add     a, a
    add     a, a
    add     a, b
    add     a, LIST_Y + 8
    ld      d, a
    ld      e, WORDS
    ld      bc, 50 * 256 + 1
    pop     af
    jp      fill

    SECTION low
fm_value:                       ; text A of those at HL
    call    nth_text
    ld      b, 1
fm_texts:                       ; B texts, each in its row. HL = past them
    call    pg_text
    ld      a, d
    add     a, 10
    ld      d, a
    djnz    fm_texts
    ret

    SECTION data
format_keys:
    defb    KEY_A
    defw    fm_drive_a
    defb    KEY_B
    defw    fm_drive_b
    defb    KEY_UP
    defw    fm_up
    defb    KEY_DOWN
    defw    fm_down
    defb    KEY_LEFT
    defw    fm_less
    defb    KEY_RIGHT
    defw    fm_more
    defb    KEY_G
    defw    fm_go
    defb    KEY_R
    defw    fm_go
    defb    KEY_BRYT
    defw    fm_leave
    defb    KEY_C
    defw    key_colours
    defb    KEY_D
    defw    key_dark
    defb    255
    defw    0

    SECTION low_data
drives:     defb "A:", 0, "B:", 0

    SECTION bss
row:        defs 1
old_mode:   defs 1              ; to go back to
