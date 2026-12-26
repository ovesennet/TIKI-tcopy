; T-COPY - tcopy/video.asm: colour modes, palette, and drawing in video RAM.
;
; Places are a line and a byte (128 a line), and for texts a pixel in the byte: 0-1
; in 16 colours, 0-3 in 4. The two modes differ only in the tables build\gfx\look.asm.
; Video RAM is mapped with interrupts off, never longer than a character takes,
; except when the picture is unpacked: the ROM's timer writes PORT_SYSTEM.

    INCLUDE "tiki.inc"
    INCLUDE "tcopy/tcopy.inc"

    PUBLIC  vid_init, vid_shutdown, vid_set, vid_palette, vid_picture
    PUBLIC  fill, blit, print_at, print_over, draw_texts, solid, at
    PUBLIC  tx_erase, sprite
    PUBLIC  lk_wide, lk_line, lk_line_dot, lk_not_first, lk_cell, lk_name, lk_time, lk_name_off
    PUBLIC  lk_labels, lk_upper, lk_lower, lk_single, lk_rows0, lk_rows1, lk_list
    EXTERN  look16, look4, dark16, COL_BLACK, dark, clear_page

    SECTION code
vram_on:
    ld      a, (SYS_COPY)
    or      $08
    out     (PORT_SYSTEM), a
    ret
vram_off:
    ld      a, (SYS_COPY)
    out     (PORT_SYSTEM), a
    ret

; -----------------------------------------------------------------------------
; vid_init: take the screen.
; vid_shutdown: give it back.
; -----------------------------------------------------------------------------
vid_init:
    ld      hl, BLINK_HOOK
    ld      a, (hl)
    ld      (old_hook), a
    ld      (hl), $C9           ; no cursor in our picture
    di
    ld      a, 14               ; the sound chip's port A = scroll
    out     (PORT_PSG_REG), a
    xor     a
    out     (PORT_PSG_DATA), a
    ei
    ret

vid_shutdown:
    ld      a, (old_hook)
    ld      (BLINK_HOOK), a
    call    ROM_CONRESET
    ei
    ld      a, 3                ; the console's palette
    call    ROM_CONOUT
    ld      a, $19              ; clear, and the cursor to the corner
    jp      ROM_CONOUT

; -----------------------------------------------------------------------------
; vid_set: A = 0 for 16 colours, 1 for 4. All black until vid_palette.
; -----------------------------------------------------------------------------
vid_set:
    ld      hl, look16
    or      a
    jr      z, st_copy
    ld      hl, look4
st_copy:
    ld      de, lk_mode
    ld      bc, LK_LEN
    ldir
    ld      hl, 0
    call    palette
    ld      hl, MODE_COPY
    di
    ld      a, (hl)
    and     $4F
    ld      b, a
    ld      a, (lk_mode)
    or      b
    ld      (hl), a
    out     (PORT_MODE), a
    ei
    ret

vid_palette:                    ; the mode's colours, or in 16 colours the dark ones
    ld      hl, (lk_palette)
    ld      a, (lk_wide)
    or      a
    jr      nz, palette
    ld      a, (dark)
    or      a
    jr      z, palette
    ld      hl, dark16
palette:                        ; HL = 16 colours, or 0: all black
    ld      b, 0
pa_loop:
    ld      a, h
    or      a
    jr      z, pa_put
    ld      a, (hl)
    inc     hl
pa_put:
    call    pal_write
    inc     b
    bit     4, b
    jr      z, pa_loop
    ret
pal_write:                      ; entry B = colour A. The strobe must span a line's end
    push    hl
    cpl
    ld      e, a
    ld      hl, MODE_COPY
    di
    ld      a, (hl)
    and     $7F
    out     (PORT_MODE), a
    ld      a, e
    out     (PORT_PALETTE), a
    ld      a, (hl)
    and     $70
    or      b
    out     (PORT_MODE), a
    or      $80
    out     (PORT_MODE), a
    ld      c, 18
pw_wait:
    dec     c
    jp      nz, pw_wait
    and     $7F
    out     (PORT_MODE), a
    ld      (hl), a
    ei
    pop     hl
    ret

vid_picture:                    ; the whole screen, without texts
    di
    call    vram_on
    ld      hl, (lk_picture)
    ld      de, 0
    call    unpack
    call    vram_off
    ei
    ret

; HL to DE. The format is ZX0 by Einar Saukas, version 1, and this is close to his standard
; decoder.
unpack:
    ld      bc, $FFFF           ; the last distance: 1
    push    bc
    inc     bc
    ld      a, $80
un_plain:
    call    un_number
    ldir
    add     a, a
    jr      c, un_distance
    call    un_number
un_copy:
    ex      (sp), hl
    push    hl
    add     hl, de
    ldir
    pop     hl
    ex      (sp), hl
    add     a, a
    jr      nc, un_plain
un_distance:
    call    un_number
    inc     sp                  ; forget the last distance
    inc     sp
    ld      b, a
    xor     a
    sub     c
    ret     z                   ; the end
    ld      c, b
    ld      b, a
    ld      a, c
    ld      c, (hl)
    inc     hl
    rr      b
    rr      c
    push    bc
    ld      bc, 1
    call    nc, un_more
    inc     bc
    jr      un_copy
un_number:
    inc     c
un_bit:
    add     a, a
    jr      nz, un_same
    ld      a, (hl)
    inc     hl
    rla
un_same:
    ret     c
un_more:
    add     a, a
    rl      c
    rl      b
    jr      un_bit

; -----------------------------------------------------------------------------
; sprite: number A (0-2 the lamp: off, on, on with a V; 3-4 the disk: not in use, in use)
; in line D, byte E. It is unpacked in PAGE, below video RAM, which is full of E5 again
; afterwards.
; -----------------------------------------------------------------------------
sprite:
    ld      bc, 5 * 256 + 13
    cp      3
    jr      c, sp_find
    ld      bc, 13 * 256 + 32
sp_find:
    push    de
    push    bc
    ld      hl, (lk_sprites)
    add     a, a
    ld      e, a
    ld      d, 0
    add     hl, de
    ld      a, (hl)
    inc     hl
    ld      h, (hl)
    ld      l, a
    ld      de, PAGE
    call    unpack
    ld      hl, PAGE
    pop     bc
    pop     de
sp_line:
    push    bc
    push    de
    ld      c, b
    ld      b, 0
    ld      de, sp_dots
    ldir
    pop     de
    pop     bc
    push    hl
    push    bc
    ld      hl, sp_dots
    ld      c, 1
    call    blit                ; (moves D on)
    pop     bc
    pop     hl
    dec     c
    jr      nz, sp_line
    jp      clear_page

; -----------------------------------------------------------------------------
; Helpers. at: HL = address of line D, byte E of the layout. solid: A = the byte that is all
; colour A (not for the dithered ones); keeps the other registers.
; -----------------------------------------------------------------------------
at:
    ld      h, d
    ld      l, 0
    srl     h
    rr      l
    ld      a, l
    add     a, e
    add     a, LEFT
    ld      l, a
    ret
colour_ptr:                     ; HL = colour A's four bytes
    ld      l, a
    ld      h, 0
    add     hl, hl
    add     hl, hl
    ld      a, l
    push    de
    ld      de, (lk_colours)
    add     hl, de
    pop     de
    ret
solid:
    push    hl
    call    colour_ptr
    ld      a, (hl)
    pop     hl
    ret

; -----------------------------------------------------------------------------
; fill: colour A in line D, byte E, B bytes wide, C lines high.
; -----------------------------------------------------------------------------
fill:
    call    colour_ptr
    ld      (fl_colour), hl
fl_line:
    push    de
    push    bc
    ld      a, d
    and     3
    ld      hl, (fl_colour)
    add     a, l
    ld      l, a
    jr      nc, fl_same
    inc     h
fl_same:
    ld      c, (hl)
    call    at
    di
    call    vram_on
fl_byte:
    ld      (hl), c
    inc     hl
    djnz    fl_byte
    call    vram_off
    ei
    pop     bc
    pop     de
    inc     d
    dec     c
    jr      nz, fl_line
    ret

; -----------------------------------------------------------------------------
; blit: B x C bytes from HL to line D, byte E.
; -----------------------------------------------------------------------------
blit:
    push    de
    push    bc
    push    hl
    call    at
    ex      de, hl              ; DE = video RAM
    pop     hl
    ld      c, b
    ld      b, 0
    di
    call    vram_on
    ldir
    call    vram_off
    ei
    pop     bc
    pop     de
    inc     d
    dec     c
    jr      nz, blit
    ret

; -----------------------------------------------------------------------------
; print_at: the text at HL, ending with 0, in line D, byte E, pixel A, colour C
; (+128 = double width). Only the letters' own dots are drawn; print_over draws
; the black around them too. Returns HL past the 0.
; -----------------------------------------------------------------------------
print_over:
    push    af
    ld      a, 1
    jr      pr_go
print_at:
    push    af
    xor     a
pr_go:
    ld      (tx_erase), a
    pop     af
    ld      (tx_sub), a
    ld      a, c
    rlca
    and     1
    ld      (tx_wide), a
    ld      a, c
    and     $7F
    call    solid
    ld      (tx_colour), a
    push    hl
    call    at
    ld      (tx_pos), hl
    pop     hl
pr_char:
    ld      a, (hl)
    inc     hl
    or      a
    ret     z
    push    hl
    call    put_char
    pop     hl
    jr      pr_char

put_char:
    ld      c, a
    ld      a, (tx_erase)
    or      a
    jr      z, pc_letter
    ld      a, (tx_colour)
    push    af
    xor     a                   ; (black is 0 in both modes)
    ld      (tx_colour), a
    ld      a, 127
    push    bc
    call    draw_char
    pop     bc
    pop     af
    ld      (tx_colour), a
pc_letter:
    ld      a, c
    call    draw_char
    ld      a, (tx_wide)        ; 6 or 12 pixels on
    or      a
    ld      a, (tx_sub)
    jr      z, pc_six
    add     a, 6
pc_six:
    add     a, 6
    ld      hl, (tx_pos)
    ld      bc, (lk_dots)
pc_step:
    cp      c
    jr      c, pc_there
    sub     c
    inc     hl
    jr      pc_step
pc_there:
    ld      (tx_sub), a
    ld      (tx_pos), hl
    ret

; The ROM's font: 6 bytes, a table of offsets from ' ' on, and for each character its
; width, its number of rows, and the rows. 127 is a full cell.
draw_char:                      ; letter A at tx_pos
    ld      de, full
    cp      127
    jr      z, dc_ours
    ld      de, zero
    cp      '0'
    jr      z, dc_ours
    sub     ' '
    ld      e, a
    ld      d, 0
    ld      hl, (ROM_FONT_PTR)
    push    hl
    add     hl, de
    add     hl, de
    ld      e, 6
    add     hl, de
    ld      e, (hl)
    inc     hl
    ld      d, (hl)
    pop     hl
    add     hl, de
    inc     hl
    ld      b, (hl)
    inc     hl
    ex      de, hl
    ld      a, b
    cp      9
    jr      c, dc_draw
dc_ours:
    ld      b, 8                ; (some have 10, but there is only room for 8)
dc_draw:
    ld      hl, (tx_pos)
    di
    call    vram_on
dc_row:
    push    bc
    push    hl
    ld      a, (de)
    inc     de
    push    de
    ld      d, a                ; DE = the row's dots, from the left
    ld      e, 0
    ld      a, (tx_wide)
    or      a
    call    nz, widen
    ld      a, (tx_sub)
    or      a
    jr      z, dc_byte
    ld      b, a
dc_shift:
    srl     d
    rr      e
    djnz    dc_shift
dc_byte:
    ld      a, d
    or      e
    jr      z, dc_next
    ld      a, (lk_dots)        ; this byte's dots into A
    ld      b, a
    xor     a
dc_dots:
    sla     e
    rl      d
    rla
    djnz    dc_dots
    push    hl                  ; and from them, its bits
    ld      hl, (lk_expand)
    add     a, l
    ld      l, a
    jr      nc, dc_same
    inc     h
dc_same:
    ld      a, (hl)
    pop     hl
    ld      c, a
    cpl
    and     (hl)
    ld      b, a
    ld      a, (tx_colour)
    and     c
    or      b
    ld      (hl), a
    inc     hl
    jr      dc_byte
dc_next:
    pop     de
    pop     hl
    ld      bc, 128
    add     hl, bc
    pop     bc
    djnz    dc_row
    call    vram_off
    ei
    ret

widen:                          ; each of the 8 dots in D becomes two in DE
    ld      c, d
    ld      b, 8
wi_dot:
    sla     c
    sbc     a, a
    rra
    rl      e
    rl      d
    rra
    rl      e
    rl      d
    djnz    wi_dot
    ret

; -----------------------------------------------------------------------------
; draw_texts: HL = a list: line, byte, pixel, colour, text, 0; ends with 255.
; -----------------------------------------------------------------------------
draw_texts:
    ld      a, (hl)
    cp      255
    ret     z
    ld      d, a
    inc     hl
    ld      e, (hl)
    inc     hl
    ld      a, (hl)
    inc     hl
    ld      c, (hl)
    inc     hl
    call    print_at
    jr      draw_texts

    SECTION data
; Our own 0. The ROM's is four dots wide, which cannot be in the middle of a cell.
zero:       defb %01110000, %10001000, %10001000, %10001000, %10001000, %10001000, %01110000, 0
full:       defs 8, $FC

    SECTION bss
old_hook:   defs 1
fl_colour:  defs 2
tx_erase:   defs 1
tx_sub:     defs 1
tx_wide:    defs 1
tx_colour:  defs 1
tx_pos:     defs 2
; The colour mode in use, a copy of look16 or look4 (tools\make-gfx.py).
lk_mode:    defs 1              ; bits 5-4 of PORT_MODE
lk_dots:    defs 1              ; pixels in a byte
lk_wide:    defs 1              ; 1 = values are in double width
lk_line:    defs 1              ; the grid lines: a whole byte,
lk_line_dot: defs 1             ; its first pixel only,
lk_not_first: defs 1            ; and a mask without the first pixel
lk_cell:    defs 2              ; from a cell's edge to its digit: byte, pixel
lk_name:    defs 2              ; the drive's name on the disk: byte, pixel
lk_time:    defs 2              ; the clock's digits
lk_name_off: defs 1             ; the colour of the name of a drive that is not used
lk_expand:  defs 2              ; pixels -> bits
lk_colours: defs 2
lk_palette: defs 2
lk_picture: defs 2
lk_sprites: defs 2              ; the five addresses
lk_labels:  defs 2              ; lists for draw_texts
lk_upper:   defs 2
lk_lower:   defs 2
lk_single:  defs 2
lk_rows0:   defs 2              ; rows 4-7
lk_rows1:   defs 2
lk_list:    defs 2              ; the headings of the list of errors
LK_LEN      equ 37
sp_dots:    defs 13
