; T-COPY - tcopy/main.asm: start, the state of the menu, and the keys.
;
; TCOPY starts in 16 colours, TCOPY 4 in 4. The work on the disks is in copy.asm.

    INCLUDE "tiki.inc"
    INCLUDE "tcopy/tcopy.inc"
    INCLUDE "plat/keys.inc"

    PUBLIC  colours, dark, mode, start_track, end_track, sides, verify, copy_size, format_size
    PUBLIC  source, target, field, cells, disk_text, minutes, seconds, errors
    PUBLIC  message, msg_track, msg_side, msg_drive, stopped
    PUBLIC  uses_source, uses_target, grid_rows
    PUBLIC  no_results, keys, say, key_stop, key_colours, key_dark
    PUBLIC  t_redraw, t_ready, list_at, list_next, show_page
    PUBLIC  set_mode, change_field, key_target
    EXTERN  vid_init, vid_palette
    EXTERN  key_event, key_forget
    EXTERN  key_go, key_quit, end_hand, side_hand, clock_measure
    EXTERN  scr_all, scr_value, scr_underline, scr_drives, scr_grids
    EXTERN  scr_errors, scr_status, list_find
    EXTERN  msg_ready, msg_more, msg_last, key_info, key_help, key_back
    EXTERN  key_format, format_keys
    EXTERN  __bss_head, __bss_tail, __disk_bss_head, __disk_bss_size, __disk_data_tail

    ; Section order and addresses. The first five stay where the file is loaded; the
    ; rest follows them in the file, and boot copies it to its place.
    SECTION boot
    ORG     $0100
    SECTION low
    SECTION low_data
    SECTION disk_code
    SECTION disk_data
    SECTION code
    ORG     PROG
    SECTION data
    SECTION bss
    SECTION disk_bss
    ORG     DISK_VARS
    SECTION disk_list
    ORG     LIST_AT

    SECTION boot
    ld      sp, STACK_TOP
    ld      hl, __disk_data_tail
    ld      de, PROG
    ld      bc, __bss_head - PROG
    ldir
    jp      start

    SECTION code
start:
    ld      hl, __bss_head
    ld      de, __bss_head + 1
    ld      bc, __bss_tail - __bss_head - 1
    ld      (hl), 0
    ldir
    ld      a, ($005D)          ; the first word after TCOPY
    ld      hl, __disk_bss_head
    ld      b, __disk_bss_size
sa_clear:
    ld      (hl), 0
    inc     hl
    djnz    sa_clear
    cp      '4'
    ld      a, 0
    jr      nz, sa_colours
    inc     a
sa_colours:
    ld      (colours), a
    call    no_results
    call    vid_init
    call    clock_measure
    call    key_forget
    call    scr_all
    ld      a, 1
    ld      (t_ready), a
menu:
    ld      hl, t_redraw        ; the tests change the state and have it drawn
    ld      a, (hl)
    or      a
    jr      z, menu_key         ; (clearing it only when it is set cannot lose a request)
    ld      (hl), 0
    call    scr_all
menu_key:
    ld      hl, menu_keys
    ld      a, (list_at)
    cp      FORMAT_AT
    jr      nz, menu_do
    ld      hl, format_keys
menu_do:
    call    keys
    jr      menu

; Does the key that is pressed, if it is in the list at HL: key, routine; 255.
keys:
    push    hl
    call    key_event
    pop     hl
    ret     c
    ld      c, a
kk_find:
    ld      a, (hl)
    inc     hl
    ld      e, (hl)
    inc     hl
    ld      d, (hl)
    inc     hl
    cp      c
    jr      z, kk_do
    inc     a
    jr      nz, kk_find
    ret
kk_do:
    ex      de, hl
    jp      (hl)

; -----------------------------------------------------------------------------
; The menu
; -----------------------------------------------------------------------------
field_left:
    ld      a, (field)
    dec     a
    jp      p, fl_set
    ld      a, F_TARGET
    jr      fl_set
field_right:
    ld      a, (field)
    inc     a
    cp      F_TARGET + 1
    jr      c, fl_set
    xor     a
fl_set:
    ld      (field), a
    jp      scr_underline

value_up:
    ld      c, 1
    jr      change
value_down:
    ld      c, -1
change:                         ; the chosen field, by C
    ld      a, (field)
change_field:                   ; ... or field A
    or      a
    jr      z, ch_mode
    dec     a
    jr      z, ch_start
    dec     a
    jr      z, ch_end
    dec     a
    jr      z, ch_side
    dec     a
    jp      z, key_verify
    ld      hl, copy_size       ; TARGET: the format has sizes of its own
    ld      a, (mode)
    cp      M_FORMAT
    jr      nz, ch_size
    ld      hl, format_size
ch_size:
    ld      a, (hl)
    add     a, c
    and     3
    ld      (hl), a
    ld      a, F_TARGET
    jp      scr_value
next_mode:
    ld      c, 1
ch_mode:
    ld      a, (mode)
    add     a, c
    and     3
set_mode:
    ld      (mode), a
    ld      a, F_MODE
    call    scr_value
    ld      a, F_TARGET
    call    scr_value
    jp      scr_drives
ch_start:                       ; 0 to END
    ld      hl, start_track
    ld      a, (hl)
    add     a, c
    cp      255
    ret     z
    ld      c, a
    ld      a, (end_track)
    cp      c
    ret     c
    ld      (hl), c
    ld      a, F_START
    jp      scr_value
ch_end:                         ; START to 79
    ld      hl, end_track
    ld      a, (hl)
    add     a, c
    cp      TRACKS
    ret     nc
    ld      c, a
    ld      a, (start_track)
    dec     a
    cp      c
    jr      z, ch_no
    call    grid_rows
    ld      b, a
    ld      (hl), c
    ld      a, 1
    ld      (end_hand), a
    push    bc
    ld      a, F_END
    call    scr_value
    pop     bc
    call    grid_rows
    cp      b
    ret     z
    jr      new_grids
ch_no:
    ret
ch_side:
    ld      a, (sides)
    xor     3
    ld      (sides), a
    ld      a, 1
    ld      (side_hand), a
    ld      a, F_SIDE
    call    scr_value
new_grids:                      ; another shape: the old results do not fit
    ld      a, (list_at)
    or      a
    ld      hl, (list_msg)
    call    nz, say
    call    no_results
    call    scr_errors
    jp      scr_grids

key_verify:
    ld      hl, verify
    call    flip
    ld      a, F_VERIFY
    call    scr_value
    jp      scr_drives
key_source:
    ld      hl, source
    jr      other_drive
key_target:
    ld      hl, target
other_drive:
    call    flip
    jp      scr_drives
flip:
    ld      a, (hl)
    xor     1
    ld      (hl), a
    ret

key_colours:
    ld      hl, colours
    call    flip
    jp      scr_all
key_dark:                       ; only in 16 colours, which remember it
    ld      a, (colours)
    or      a
    ret     nz
    ld      hl, dark
    call    flip
    jp      vid_palette

key_list:                       ; the tracks with errors, a page at a time, then the grids
    ld      a, (list_at)
    dec     a
    cp      2 * TRACKS          ; are they shown already?
    ld      a, (list_next)
    jr      c, kl_show
    ld      e, 0
    call    list_find
    ret     c
    ld      a, 1
kl_show:
    ld      hl, msg_more

; Shows what A says (see list_at) in the grids' place, or the grids again, and says HL. The
; message from before comes back with the grids.
show_page:
    ld      (page_msg), hl
    ld      hl, list_at
    ld      c, (hl)
    ld      (hl), a
    ld      a, c
    or      a
    jr      nz, sp_draw
    ld      hl, (message)
    ld      (list_msg), hl
sp_draw:
    call    scr_grids
    ld      a, (list_at)
    or      a
    ld      hl, (list_msg)
    jr      z, say
    ld      hl, (page_msg)
    cp      HELP_AT
    jr      nc, say
    ld      a, (list_next)
    or      a
    jr      nz, say
    ld      hl, msg_last
say:
    ld      (message), hl
    jp      scr_status

; What the modes use, and the grid's shape
uses_source:                    ; NZ = the mode reads a source. Keeps BC, DE
    ld      a, (mode)
    sub     M_FORMAT
    ret
uses_target:                    ; NZ = it writes to a target
    ld      a, (mode)
    sub     M_CHECK
    ret
grid_rows:                      ; A = 4 or 8
    ld      a, (end_track)
    cp      40
    ld      a, 4
    ret     c
    add     a, a
    ret

no_results:
    ld      hl, cells
    ld      b, 2 * TRACKS
nr_cell:
    ld      (hl), ' '
    inc     hl
    djnz    nr_cell
    xor     a
    ld      (errors), a
    ld      (list_at), a
    ret

key_stop:
    ld      a, 1
    ld      (stopped), a
    ret

    SECTION data
menu_keys:
    defb    KEY_LEFT
    defw    field_left
    defb    KEY_RIGHT
    defw    field_right
    defb    KEY_UP
    defw    value_up
    defb    KEY_DOWN
    defw    value_down
    defb    KEY_SPACE
    defw    next_mode
    defb    KEY_S
    defw    key_source
    defb    KEY_T
    defw    key_target
    defb    KEY_V
    defw    key_verify
    defb    KEY_G
    defw    key_go
    defb    KEY_R
    defw    key_go
    defb    KEY_F
    defw    key_format
    defb    KEY_L
    defw    key_list
    defb    KEY_I
    defw    key_info
    defb    KEY_H
    defw    key_help
    defb    KEY_HJELP
    defw    key_help
    defb    KEY_BRYT
    defw    key_back
    defb    KEY_C
    defw    key_colours
    defb    KEY_D
    defw    key_dark
    defb    KEY_Q
    defw    key_quit
    defb    255
    defw    0

mode:       defb M_COPY
start_track: defb 0
end_track:  defb 39
sides:      defb 2
verify:     defb 1
copy_size:  defb 0              ; SAME, 200, 400, 800
format_size: defb 2             ; 90, 200, 400, 800
source:     defb 0              ; 0 = A:, 1 = B:
target:     defb 1
field:      defb F_MODE
disk_text:  defw not_read
message:    defw msg_ready

not_read:   defb "DISK NOT READ", 0

    SECTION bss
colours:    defs 1              ; 0 = 16, 1 = 4
dark:       defs 1              ; 1 = the dark palette
cells:      defs 2 * TRACKS     ; the upper side's, then the lower's
errors:     defs 1
seconds:    defs 1
minutes:    defs 1
stopped:    defs 1              ; BRYT, during a run
msg_track:  defs 1
msg_side:   defs 1
msg_drive:  defs 1
list_at:    defs 1              ; 0 = the grids are shown, HELP_AT, FORMAT_AT, INFO_AT, else see scr_list
list_next:  defs 1
list_msg:   defs 2              ; the message to go back to
page_msg:   defs 2
t_redraw:   defs 1
t_ready:    defs 1
