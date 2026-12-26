; T-COPY - tcopy/screen.asm: the parts of the screen, drawn from the state in
; main.asm. tools\screen.py is the design; its draw() does the same.

    INCLUDE "tcopy/tcopy.inc"

    PUBLIC  scr_all, scr_value, scr_underline, scr_drives, scr_grids, scr_cell
    PUBLIC  scr_disk, scr_time, scr_errors, scr_status, cell_ptr, st_text, list_find
    PUBLIC  insert, nth_text, on_off
    EXTERN  expand, put_number, scr_page
    EXTERN  vid_set, vid_palette, vid_picture
    EXTERN  fill, blit, print_at, print_over, draw_texts, solid, at, sprite
    EXTERN  lk_wide, lk_line, lk_line_dot, lk_not_first, lk_cell, lk_name, lk_time, lk_name_off
    EXTERN  lk_labels, lk_upper, lk_lower, lk_single, lk_rows0, lk_rows1, lk_list
    EXTERN  COL_BLACK, COL_G4, COL_G5, COL_LIME, COL_BLUE, COL_RED, COL_YELLOW
    EXTERN  colours, mode, start_track, end_track, sides, verify, copy_size, format_size
    EXTERN  source, target, field, cells, disk_text, minutes, seconds, errors
    EXTERN  message, msg_track, msg_side, msg_drive, msg_which, error_no, list_at, list_next
    EXTERN  uses_source, uses_target, grid_rows

    SECTION code
scr_all:                        ; everything, also after a change of colours
    ld      a, (colours)
    call    vid_set
    call    vid_picture
    call    vid_palette
    ld      hl, (lk_labels)
    call    draw_texts
    ld      a, 5
al_value:
    push    af
    call    scr_value
    pop     af
    dec     a
    jp      p, al_value
    call    scr_underline
    call    scr_disk
    call    scr_time
    call    scr_errors
    xor     a
    ld      (st_old), a
    call    scr_status
    call    scr_drives
    jp      scr_grids

; -----------------------------------------------------------------------------
; scr_value: the value of field A (0-5). scr_underline: marks the chosen field.
; -----------------------------------------------------------------------------
scr_value:
    push    af
    call    field_place
    ld      d, 65
    ld      c, 8
    ld      a, COL_BLACK
    call    fill
    pop     af
    push    af
    call    value_text
    pop     af
    push    hl
    call    field_place
    pop     hl
    ld      d, 65
    ld      a, (lk_wide)
    rrca
    or      COL_LIME
    ld      c, a
    xor     a
    jp      print_at

field_place:                    ; field A: E = byte, B = bytes
    ld      hl, places
    add     a, a
    ld      e, a
    ld      d, 0
    add     hl, de
    ld      e, (hl)
    inc     hl
    ld      b, (hl)
    ret

value_text:                     ; field A: HL = its value as text
    or      a
    ld      hl, modes
    ld      c, a
    ld      a, (mode)
    jr      z, nth_text
    dec     c
    ld      a, (start_track)
    jr      z, vt_number
    dec     c
    ld      a, (end_track)
    jr      z, vt_number
    dec     c
    ld      hl, side_texts
    ld      a, (sides)
    jr      z, vt_one
    dec     c
    ld      hl, on_off
    ld      a, (verify)
    jr      z, nth_text
    ld      hl, copy_sizes
    ld      a, (mode)
    cp      2
    ld      a, (copy_size)
    jr      nz, nth_text
    ld      hl, format_sizes
    ld      a, (format_size)
    jr      nth_text
vt_one:
    dec     a
nth_text:                       ; HL = text number A of those at HL
    or      a
    ret     z
    ld      b, a
nt_skip:
    ld      a, (hl)
    inc     hl
    or      a
    jr      nz, nt_skip
    djnz    nt_skip
    ret
vt_number:
    ld      hl, number
    call    two_digits
    ld      (hl), 0
    ld      hl, number
    ret
two_digits:                     ; A = 0-99 to HL, HL moved past
    ld      (hl), '0'
td_ten:
    sub     10
    jr      c, td_one
    inc     (hl)
    jr      td_ten
td_one:
    inc     hl
    add     a, 10 + '0'
    ld      (hl), a
    inc     hl
    ret

scr_underline:
    ld      de, 75 * 256 + 2
    ld      bc, 116 * 256 + 1
    ld      a, COL_BLACK
    call    fill
    ld      a, (field)
    call    field_place
    ld      d, 75
    ld      c, 1
    ld      a, COL_BLUE
    jp      fill

; -----------------------------------------------------------------------------
; scr_drives: for each drive the lamp above (source), the disk, and the lamp
; below (target; V = with verify).
; -----------------------------------------------------------------------------
scr_drives:
    ld      c, 0
    call    one_drive
    ld      c, 1
one_drive:
    ld      a, c
    or      a
    ld      a, 'A'
    ld      e, 0
    jr      z, od_place
    ld      a, 'B'
    ld      e, 17
od_place:
    ld      (name), a
    call    uses_source         ; B = 1 if this is the source
    ld      b, 0
    jr      z, od_source
    ld      a, (source)
    cp      c
    jr      nz, od_source
    inc     b
od_source:
    push    bc
    ld      d, 110
    call    lamp
    pop     bc
    call    uses_target
    jr      z, od_target
    ld      a, (target)
    cp      c
    jr      nz, od_target
    set     1, b
od_target:
    push    bc
    ld      a, b
    ld      d, 126
    ld      c, 3
    or      a
    ld      a, (lk_name_off)
    jr      z, od_disk
    inc     c
    ld      a, COL_BLACK
od_disk:
    ld      (name_colour), a
    push    de
    inc     e
    ld      a, c
    call    sprite
    pop     de
    push    de
    ld      a, (lk_name)
    add     a, e
    inc     a
    ld      e, a
    ld      d, 126 + 4
    ld      hl, name_colour
    ld      a, (lk_wide)
    rrca
    or      (hl)
    ld      c, a
    ld      hl, name
    ld      a, (lk_name + 1)
    call    print_at
    pop     de
    pop     bc
    ld      d, 160
    srl     b
    jr      z, lamp
    ld      a, (verify)
    add     a, b
    ld      b, a

lamp:                           ; line D, drive's byte E, B = 0: off, 1: on, 2: with a V
    push    de
    ld      a, e
    add     a, 5
    ld      e, a
    ld      a, b
    call    sprite
    pop     de
    ret

; -----------------------------------------------------------------------------
; scr_grids: one grid for each side, with the digits in cells. Or the list of errors.
; -----------------------------------------------------------------------------
scr_grids:
    ld      de, 98 * 256 + 33
    ld      bc, 88 * 256 + 100
    ld      a, COL_BLACK
    call    fill
    ld      a, (list_at)
    cp      HELP_AT
    jp      nc, scr_page
    or      a
    jr      nz, scr_list
    ld      a, (sides)
    dec     a
    ld      hl, (lk_single)
    jr      z, sg_first
    ld      hl, (lk_upper)
sg_first:
    call    draw_texts
    call    grid_rows
    cp      8
    ld      hl, (lk_rows0)
    call    z, draw_texts
    ld      e, GRID_X0
    call    lines
    ld      a, (sides)
    dec     a
    jr      z, sg_cells
    ld      hl, (lk_lower)
    call    draw_texts
    call    grid_rows
    cp      8
    ld      hl, (lk_rows1)
    call    z, draw_texts
    ld      e, GRID_X1
    call    lines
sg_cells:                       ; those that have something in them
    ld      de, 0
sg_cell:
    push    de
    call    cell_ptr
    ld      a, (hl)
    cp      ' '
    call    nz, scr_cell
    pop     de
    inc     d
    ld      a, (end_track)
    cp      d
    jr      nc, sg_cell
    ld      d, 0
    inc     e
    ld      a, (sides)
    dec     a
    cp      e
    jr      nc, sg_cell
    ret

; -----------------------------------------------------------------------------
; scr_list: the tracks with errors, eight of them from list_at on: 1 + 2 x track + side.
; list_next = where the next eight begin, 0 = there are no more.
; -----------------------------------------------------------------------------
scr_list:
    ld      hl, (lk_list)
    call    draw_texts
    ld      a, (list_at)
    dec     a
    ld      e, a
    ld      d, LIST_Y
sl_track:
    call    list_find
    ld      a, 0
    jr      c, sl_end
    ld      a, d
    cp      LIST_Y + 8 * 11
    ld      a, e
    jr      nc, sl_end
    push    de
    ld      a, d
    ld      (list_line), a
    push    bc
    ld      a, e
    dec     a
    srl     a
    push    af                  ; carry = side
    ld      hl, number
    call    two_digits
    ld      (hl), 0
    ld      hl, number
    ld      e, 33
    call    sl_put
    pop     af
    ld      hl, side_names
    ld      e, 42
    call    sl_which
    pop     bc
    push    bc
    sla     c
    ld      hl, disk_names
    ld      e, 60
    call    sl_which
    pop     bc
    push    bc
    ld      a, b
    add     a, '1'
    ld      (cell_text), a
    ld      hl, cell_text
    ld      e, 81
    call    sl_red
    pop     bc
    ld      a, b
    ld      hl, error_names
    call    nth_text
    ld      e, 87
    call    sl_red
    pop     de
    ld      a, d
    add     a, 11
    ld      d, a
    jr      sl_track
sl_end:
    ld      (list_next), a
    ret
sl_which:                       ; the text at HL, or the next one if carry is set
    ld      a, 0
    rla
    call    nth_text
sl_put:                         ; the text at HL in byte E of the line
    ld      c, COL_G5
    jr      sl_print
sl_red:
    ld      c, COL_RED
sl_print:
    ld      a, (list_line)
    ld      d, a
    xor     a
    jp      print_at

; The next track with an error, from E = 2 x track + side on. Carry = there is none. E = the
; one after it, B = the number - 1, C = the cell (bit 7: the error was on the target). Keeps D
list_find:
    ld      a, e
    cp      2 * TRACKS
    ccf
    ret     c
    push    de
    ld      d, 0
    srl     a
    rl      d
    ld      e, d
    ld      d, a
    call    cell_ptr
    pop     de
    inc     e
    ld      c, (hl)
    ld      a, c
    and     $7F
    sub     '1'
    ld      b, a
    cp      8
    jr      nc, list_find
    or      a
    ret

lines:                          ; the grid from byte E on. The cells are black already
    ld      d, GRID_Y
    call    grid_rows
    ld      b, a
    call    across
li_row:
    push    bc
    ld      b, 9
li_line:
    push    bc
    call    at
    ld      a, (lk_line_dot)
    call    put_line
    inc     d
    pop     bc
    djnz    li_line
    call    across
    pop     bc
    djnz    li_row
    ret

across:                         ; a line from side to side, and one down
    push    bc
    push    de
    ld      a, d
    and     3                   ; (the line's colour is not dithered)
    ld      bc, 40 * 256 + 1
    ld      a, COL_G5           ; grey in 4 colours
    ld      hl, lk_wide
    bit     0, (hl)
    jr      nz, ac_fill
    ld      a, COL_G4
ac_fill:
    call    fill
    pop     de
    push    de
    ld      a, e
    add     a, 40
    ld      e, a
    ld      a, (lk_line_dot)
    ld      (one_byte), a
    ld      hl, one_byte
    ld      bc, 1 * 256 + 1
    call    blit
    pop     de
    inc     d
    pop     bc
    ret

put_line:                       ; the eleven upright lines' dots in one line
    push    de
    ld      hl, UPRIGHT
    ld      b, 11
pl_dot:
    ld      (hl), a
    inc     hl
    ld      (hl), 0
    inc     hl
    ld      (hl), 0
    inc     hl
    ld      (hl), 0
    inc     hl
    djnz    pl_dot
    ld      hl, UPRIGHT
    ld      bc, 41 * 256 + 1
    call    blit
    pop     de
    ret

cell_ptr:                       ; HL = the cell of track D, side E
    ld      hl, cells
    ld      a, e
    or      a
    jr      z, cp_side
    ld      hl, cells + TRACKS
cp_side:
    ld      a, l
    add     a, d
    ld      l, a
    ret     nc
    inc     h
    ret

; -----------------------------------------------------------------------------
; scr_cell: the cell of track D, side E: ' ', '0' = good, '1'-'8' = error; r, w, v
; = at work on it, on a yellow ground; R = in memory; - = nothing on the source goes there.
; -----------------------------------------------------------------------------
scr_cell:
    call    cell_ptr
    ld      a, (hl)
    and     $7F                 ; (bit 7: see list_find)
    ld      (cell_text), a
    ld      a, d                ; the place
    ld      d, GRID_Y + 1
sc_row:
    cp      10
    jr      c, sc_column
    sub     10
    ld      c, a
    ld      a, d
    add     a, 10
    ld      d, a
    ld      a, c
    jr      sc_row
sc_column:
    add     a, a
    add     a, a
    add     a, GRID_X0
    dec     e
    jr      nz, sc_side
    add     a, GRID_X1 - GRID_X0
sc_side:
    ld      e, a
    ld      bc, COL_BLACK * 256 + COL_LIME ; ground, letter
    ld      a, (cell_text)
    cp      'a'
    jr      c, sc_not_busy
    sub     'a' - 'A'
    ld      (cell_text), a
    ld      bc, COL_YELLOW * 256 + COL_BLACK
    jr      sc_ground
sc_not_busy:
    cp      '0'
    jr      z, sc_ground
    cp      'R'
    jr      z, sc_ground
    ld      c, COL_G5
    cp      '-'
    jr      z, sc_ground
    ld      c, COL_RED
sc_ground:
    push    bc
    ld      a, b
    call    solid
    ld      c, a
    ld      a, (lk_not_first)
    and     c
    ld      b, a
    ld      a, (lk_line_dot)
    or      b
    ld      hl, CELL_BOX        ; nine lines of the same four bytes
    ld      b, 9
sc_fill:
    ld      (hl), a
    inc     hl
    ld      (hl), c
    inc     hl
    ld      (hl), c
    inc     hl
    ld      (hl), c
    inc     hl
    djnz    sc_fill
    push    de
    ld      hl, CELL_BOX
    ld      bc, 4 * 256 + 9
    call    blit
    pop     de
    pop     bc
    inc     d
    ld      a, (lk_cell)
    add     a, e
    ld      e, a
    ld      hl, cell_text
    ld      a, (lk_cell + 1)
    jp      print_at

; -----------------------------------------------------------------------------
; The line of facts, and the status line.
; -----------------------------------------------------------------------------
scr_disk:                       ; disk_text -> what is known about the disk
    ld      de, 206 * 256 + 1
    ld      bc, 47 * 256 + 8
    ld      a, COL_BLACK
    call    fill
    ld      hl, (disk_text)
    ld      de, 206 * 256 + 1
    ld      c, COL_G5
    xor     a
    jp      print_at

scr_time:
    ld      hl, number
    ld      a, (minutes)
    call    two_digits
    ld      (hl), ':'
    inc     hl
    ld      a, (seconds)
    call    two_digits
    ld      (hl), 0
    ld      hl, number
    ld      a, (lk_time)
    ld      e, a
    ld      d, 206
    ld      c, COL_G5
    ld      a, (lk_time + 1)
    jp      print_over

scr_errors:
    ld      de, 206 * 256 + 90
    ld      bc, 30 * 256 + 8
    ld      a, COL_BLACK
    call    fill
    ld      a, (errors)
    ld      l, a
    ld      h, 0
    ld      de, errors_text + 7
    call    put_number
    ld      hl, errors_text
    ld      de, 206 * 256 + 90
    ld      c, COL_G5
    ld      a, (errors)
    or      a
    jr      z, se_print
    ld      c, COL_RED
se_print:
    xor     a
    jp      print_at

; scr_status: the text at message: colour, the text for 16 colours, 0, the one for
; 4 colours, 0. In it: 1 = the source's letter, 2 = the target's, 3 = msg_track,
; 4 = msg_side, 5 = msg_drive's letter, 6 = the text at msg_which, 7 = the error's number.
; It is packed: see expand. Only the letters that have changed are drawn.
scr_status:
    ld      hl, (message)
    ld      a, (hl)
    inc     hl
    cp      COL_YELLOW          ; a request. Yellow is red in 4 colours: use grey there
    jr      nz, ss_colour
    ld      c, a
    ld      a, (lk_wide)
    or      a
    ld      a, c
    jr      z, ss_colour
    ld      a, COL_G5
ss_colour:
    ld      (st_colour), a
    ld      a, (lk_wide)        ; = 4 colours
    call    nth_text
    ld      de, st_text
    call    expand
    ld      hl, st_old          ; another colour, or nothing there: from the start
    ld      a, (st_colour)
    cp      (hl)
    ld      (hl), a
    jr      z, ss_changes
    ld      de, 224 * 256 + 2
    ld      bc, 116 * 256 + 8
    ld      a, COL_BLACK
    call    fill
    ld      hl, st_shown
    ld      b, 80
ss_blank:
    ld      (hl), ' '
    inc     hl
    djnz    ss_blank
ss_changes:
    ld      hl, st_text         ; blanks to the end
    ld      b, 38
    ld      a, (lk_wide)
    or      a
    jr      z, ss_pad
    ld      b, 76
ss_pad:
    push    bc
ss_find:
    ld      a, (hl)
    or      a
    jr      z, ss_tail
    inc     hl
    djnz    ss_find
    jr      ss_full
ss_tail:
    ld      (hl), ' '
    inc     hl
    djnz    ss_tail
    ld      (hl), 0
ss_full:
    pop     bc
    ld      de, 0               ; E = byte, D = pixel
    ld      e, 3
    ld      hl, st_text
ss_letter:
    push    bc
    push    de
    push    hl
    ld      a, (hl)
    ld      bc, st_shown - st_text
    add     hl, bc
    cp      (hl)
    jr      z, ss_same
    ld      (hl), a
    ld      (one_byte), a
    ld      a, (st_colour)
    ld      c, a
    ld      a, d
    ld      d, 224
    ld      hl, one_byte
    call    print_over
ss_same:
    pop     hl
    pop     de
    inc     hl
    ld      a, e                ; 3 bytes on, or 1 and a half
    add     a, 3
    ld      e, a
    ld      a, (lk_wide)
    or      a
    jr      z, ss_next
    dec     e
    dec     e
    ld      a, d
    xor     2
    ld      d, a
    jr      nz, ss_next
    inc     e
ss_next:
    pop     bc
    djnz    ss_letter
    ret

insert:                         ; value A (1-7) to DE
    dec     a
    ld      hl, source
    jr      z, in_drive
    dec     a
    ld      hl, target
    jr      z, in_drive
    dec     a
    jr      z, in_track
    dec     a
    jr      z, in_side
    dec     a
    ld      hl, msg_drive
    jr      z, in_drive
    dec     a
    ld      hl, (msg_which)
    jr      z, in_copy
    ld      a, (error_no)
    add     a, '0'
    jr      in_letter
in_side:
    ld      hl, side_names
    ld      a, (msg_side)
    push    de
    call    nth_text
    pop     de
in_copy:
    ld      a, (hl)
    or      a
    ret     z
    ld      (de), a
    inc     hl
    inc     de
    jr      in_copy
in_track:
    ex      de, hl
    ld      a, (msg_track)
    call    two_digits
    ex      de, hl
    ret
in_drive:
    ld      a, (hl)
    add     a, 'A'
in_letter:
    ld      (de), a
    inc     de
    ret

    SECTION data
places:     defb 2, 25, 29, 14, 45, 10, 57, 16, 75, 20, 97, 21 ; FIELDS in tools\screen.py
modes:      defb "COPY", 0, "USED", 0, "FORMAT", 0, "CHECK", 0
side_texts: defb "ONE", 0, "BOTH", 0
on_off:     defb "OFF", 0, "ON", 0
copy_sizes: defb "SAME", 0, "200", 0, "400", 0, "800", 0
format_sizes: defb "90", 0, "200", 0, "400", 0, "800", 0
side_names: defb "UPPER", 0, "LOWER", 0
disk_names: defb "SOURCE", 0, "TARGET", 0
error_names: defb "LOST SECTOR", 0, "UNFORMATTED", 0, "NO DATA", 0, "BAD HEADER", 0 ; 1-8, at most
            defb "ODD HEADER", 0, "BAD DATA", 0, "DRIVE FAULT", 0, "DIFFERENT", 0 ; 11 letters
name:       defb "A:", 0
cell_text:  defb "0", 0
one_byte:   defb 0, 0
errors_text: defb "ERRORS 000", 0

    SECTION bss
number:     defs 8
list_line:  defs 1
name_colour: defs 1
st_old:     defs 1              ; the colour of what is shown, 0 = nothing
st_colour:  defs 1
st_text:    defs 81
st_shown:   defs 81
