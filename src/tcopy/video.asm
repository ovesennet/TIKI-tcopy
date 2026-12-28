; T-COPY - tcopy/video.asm: the screen's mode and palette, drawing in video RAM, and the
; data that is hidden there.
;
; Places are a line and a byte (128 a line, two pixels each), and for texts the pixel in it.
; A colour is a byte with both of its pixels. The mode is the one with 16 colours, but there
; are only four: the palette has them four times, so that the two high bits of each pixel do
; not show. They hold data from the disk (hide, fetch), and all that is drawn leaves them as
; they are.
; Video RAM is mapped with interrupts off, never longer than a character takes,
; except when the picture is unpacked: the ROM's timer writes PORT_SYSTEM.

    INCLUDE "tiki.inc"
    INCLUDE "tcopy/tcopy.inc"

    PUBLIC  vid_init, vid_shutdown, vid_set, vid_palette, vid_picture, hide, fetch
    PUBLIC  fill, blit, print_at, print_over, draw_texts, at
    PUBLIC  tx_erase, sprite
    EXTERN  palette4, picture, sprites, clear_page, key_watch

MODE            equ $30         ; PORT_MODE: 16 colours
HIDDEN          equ $CC         ; the bits of a byte in video RAM that do not show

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
; vid_set: the mode, all black until vid_palette.
; -----------------------------------------------------------------------------
vid_set:
    ld      h, 0
    call    palette
    ld      hl, MODE_COPY
    di
    ld      a, (hl)
    and     $4F
    or      MODE
    ld      (hl), a
    out     (PORT_MODE), a
    ei
    ret

vid_palette:
    ld      hl, palette4
palette:                        ; HL = 4 colours, or H = 0: all black
    ld      b, 0
pa_loop:
    ld      a, h
    or      a
    jr      z, pa_put
    push    hl
    ld      a, b
    and     3
    ld      e, a
    ld      d, 0
    add     hl, de
    ld      a, (hl)
    pop     hl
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

vid_picture:                    ; the whole screen, without texts. Nothing is hidden there then
    di
    call    vram_on
    ld      hl, picture
    ld      de, 0
    call    unpack
    call    vram_off
    ei
    ret

; -----------------------------------------------------------------------------
; hide: the 512 bytes of page H (its high byte) to hidden place A: 0-31, + HIDE_AT. Each has 8 lines.
; fetch: place A to page D. They go by HOLD, since a page can be where video RAM is. The keys
; are looked at each time: ten of them take 0.2 seconds.
; -----------------------------------------------------------------------------
hide:
    push    af
    ld      l, 0
    ld      de, HOLD
    ld      bc, 512
    ldir
    pop     af
    call    hi_place
hi_part:
    push    bc
    di
    call    vram_on
    ld      b, 32
hi_byte:                        ; bits 7, 6, 3, 2 to the first byte, the others to the second
    ld      a, (de)
    inc     de
    ld      c, a
    xor     (hl)
    and     HIDDEN
    xor     (hl)
    ld      (hl), a
    inc     hl
    ld      a, c
    add     a, a
    add     a, a
    xor     (hl)
    and     HIDDEN
    xor     (hl)
    ld      (hl), a
    inc     hl
    djnz    hi_byte
    call    vram_off
    ei
    pop     bc
    djnz    hi_part
hi_keys:
    di
    call    key_watch
    ei
    ret
hi_place:                       ; HL = video RAM, DE = HOLD, B = the parts
    and     HIDE_MOST - 1
    add     a, a
    add     a, a
    ld      h, a
    ld      l, 0
    ld      de, HOLD
    ld      b, 16
    ret

fetch:
    push    de
    call    hi_place
ft_part:
    push    bc
    di
    call    vram_on
    ld      b, 32
ft_byte:
    ld      a, (hl)
    inc     hl
    and     HIDDEN
    ld      c, a
    ld      a, (hl)
    inc     hl
    and     HIDDEN
    rrca
    rrca
    or      c
    ld      (de), a
    inc     de
    djnz    ft_byte
    call    vram_off
    ei
    pop     bc
    djnz    ft_part
    pop     de
    ld      e, 0
    ld      hl, HOLD
    ld      bc, 512
    ldir
    jr      hi_keys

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
    ld      hl, sprites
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
; at: HL = address of line D, byte E of the layout.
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

; -----------------------------------------------------------------------------
; fill: colour A in line D, byte E, B bytes wide, C lines high.
; -----------------------------------------------------------------------------
fill:
    push    af
    push    de
    push    bc
    ld      c, a
    call    at
    di
    call    vram_on
fl_byte:
    ld      a, (hl)
    and     HIDDEN
    or      c
    ld      (hl), a
    inc     hl
    djnz    fl_byte
    call    vram_off
    ei
    pop     bc
    pop     de
    inc     d
    pop     af
    dec     c
    jr      nz, fill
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
    di
    call    vram_on
bl_byte:
    ld      a, (de)
    and     HIDDEN
    or      (hl)
    ld      (de), a
    inc     hl
    inc     de
    djnz    bl_byte
    call    vram_off
    ei
    pop     bc
    pop     de
    inc     d
    dec     c
    jr      nz, blit
    ret

; -----------------------------------------------------------------------------
; print_at: the text at HL, ending with 0, in line D, byte E, pixel A, colour
; C. Only the letters' own dots are drawn; print_over draws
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
    xor     a                   ; (black is 0)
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
    ld      hl, (tx_pos)        ; 6 pixels on
    inc     hl
    inc     hl
    inc     hl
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
    sla     e                   ; this byte's two dots, as its bits
    rl      d
    sbc     a, a
    and     $03
    ld      b, a
    sla     e
    rl      d
    sbc     a, a
    and     $30
    or      b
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
tx_erase:   defs 1
tx_sub:     defs 1
tx_colour:  defs 1
tx_pos:     defs 2
sp_dots:    defs 13
