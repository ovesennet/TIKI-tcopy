; DT.COM - tests the disk driver, in plain text. Not a part of T-COPY.
;   DT I x       which drive and disk is x (A or B)
;   DT R x       read the whole disk and check it
;   DT F x size  format a disk: 90, 200, 400 or 800
;   DT C x y     copy the disk in x to the one in y, with format and verify
; All that is printed is also kept at LOG, for the tests in tests\disk.

    INCLUDE "tiki.inc"
    INCLUDE "disk/disk.inc"

    EXTERN  fd_init, fd_exit, fd_select, fd_protected, fd_read_track, fd_write_track
    EXTERN  fd_verify_track, fd_format_track, fd_grade, fd_use_format, fd_measure
    EXTERN  fd_detect, fd_two_sides, fd_found

    PUBLIC  t_ready, t_done     ; for the tests

LOG             equ $A000       ; 8 KB, ends with 0
BUFFER          equ $8000       ; a track, 5 KB

    SECTION code
    org     $0100

start:
    ld      hl, LOG
    ld      (log_at), hl
    ld      (hl), 0
    call    arguments
    ld      a, (arg_cmd)
    ld      hl, (arg_first)     ; L = first drive, H = second
    ld      c, a
    ld      a, l
    cp      2
    jp      nc, usage
    ld      a, c
    cp      'I'
    ld      ix, do_info
    jr      z, run
    cp      'R'
    ld      ix, do_read
    jr      z, run
    cp      'F'
    ld      ix, do_format
    jr      z, run
    cp      'C'
    jp      nz, usage
    ld      a, h
    cp      2
    jp      nc, usage
    cp      l
    jp      z, usage
    ld      ix, do_copy
run:
    push    ix
    ld      a, l
    ld      (src + MD_DRIVE), a
    ld      a, h
    ld      (tgt + MD_DRIVE), a
    ld      hl, m_ready
    call    print
    ld      a, $5A
    ld      (t_ready), a
    ld      c, 1
    call    5
    cp      $1B
    pop     hl
    jr      z, stop
    push    hl
    call    newline
    call    fd_init
    ld      hl, finished
    ex      (sp), hl
    jp      (hl)
finished:
    push    af
    call    fd_exit
    pop     af
    or      a
    ld      hl, m_ok
    jr      z, last
    push    af
    ld      hl, m_failed
    call    print
    pop     af
    call    decimal
    ld      hl, m_nl
last:
    call    print
stop:
    ld      hl, m_boot
    call    print
    ld      a, 1
    ld      (t_done), a
    ld      c, 1
    call    5
    jp      0                   ; warm boot, from A:
usage:
    ld      hl, m_usage
    jr      last

; ---- I
do_info:
    ld      ix, src
info:
    call    fd_measure
    ret     nz
    call    drive_name
    ld      a, (ix + MD_DTRACKS)
    call    decimal
    ld      hl, m_tracks
    call    print
    ld      hl, BUFFER
    call    fd_detect
    cp      FE_NOSEC
    ld      hl, m_blank
    jr      z, info_text
    cp      FE_UNKNOWN
    ld      hl, m_unknown
    jr      z, info_text
    or      a
    ret     nz
    ld      l, (ix + MD_KB)
    ld      h, (ix + MD_KB + 1)
    call    number
    ld      hl, m_kb
    call    print
    bit     0, (ix + MD_DSTEP)
    ld      hl, m_double
    call    nz, print
    bit     MF_OLD_SIDE, (ix + MD_FLAGS)
    ld      hl, m_old
    call    nz, print
    call    fd_protected
    ld      hl, m_protected
    call    nz, print
    call    newline
    xor     a
    ret
info_text:
    push    af
    call    print
    pop     af
    or      a
    ret

drive_name:
    ld      a, (ix + MD_DRIVE)
    add     a, 'A'
    call    putc
    ld      hl, m_drive
    jp      print

; ---- R
do_read:
    ld      ix, src
    call    info
    ret     nz
    ld      hl, 0
    ld      (t_sum), hl
    ld      (t_bad), hl
    ld      hl, read_one
each_track:                     ; HL = what to do with track D, side E
    ld      (et_do), hl
    ld      de, 0
et_loop:
    push    de
    ld      a, e
    or      a
    jr      nz, et_place
    ld      a, d
et_ten:
    sub     10
    jr      z, et_line
    jr      nc, et_ten
    or      a
    ld      a, d
    or      a
    jr      nz, et_space
et_line:
    call    newline
et_space:
    ld      a, ' '
    call    putc
et_place:
    pop     de
    push    de
    ld      hl, (et_do)
    call    jump_hl
    pop     de
    ret     nz
    inc     e
    ld      a, e
    cp      (ix + MD_SIDES)
    jr      c, et_loop
    ld      e, 0
    inc     d
    ld      a, d
    cp      (ix + MD_TRACKS)
    jr      c, et_loop
    call    newline
    ld      hl, (t_bad)
    call    number
    ld      hl, m_bad
    call    print
    ld      hl, (t_sum)
    call    hex_word
    call    newline
    xor     a
    ret
jump_hl:
    jp      (hl)

read_one:
    ld      hl, BUFFER
    push    de
    call    fd_read_track
    pop     de
    call    show_grade
    ret     nz
add_up:                         ; the sum of all bytes, 16 bits. Keeps DE
    push    de
    ld      bc, 10 * 512
    ld      a, (ix + MD_SIZE)
    or      a
    jr      nz, au_go
    ld      bc, 18 * 128
au_go:
    ld      hl, BUFFER
    ld      de, (t_sum)
au_loop:
    ld      a, (hl)
    add     a, e
    ld      e, a
    jr      nc, au_same
    inc     d
au_same:
    inc     hl
    dec     bc
    ld      a, b
    or      c
    jr      nz, au_loop
    ld      (t_sum), de
    pop     de
    xor     a
    ret

show_grade:                     ; A = result of D, E: its digit. NZ = give up
    push    de
    ld      (sg_result), a
    call    fd_grade
    push    af
    add     a, '0'
    call    putc
    pop     af
    jr      z, sg_end
    ld      hl, (t_bad)
    inc     hl
    ld      (t_bad), hl
    ld      a, (sg_result)
    cp      FE_READY
    jr      z, sg_stop
    cp      FE_WPROT
    jr      z, sg_stop
    xor     a
sg_end:
    pop     de
    ret
sg_stop:
    or      a
    pop     de
    ret

; ---- F
do_format:
    ld      ix, src
    call    fd_measure
    ret     nz
    call    fd_protected
    ret     nz
    ld      a, (arg_format)
    cp      4
    ld      c, a
    ld      a, FE_UNKNOWN
    jr      nc, df_no
    ld      a, c
    call    fd_use_format
    call    fits
    ret     nz
    call    fd_select           ; (the density may be another)
    ret     nz
    ld      hl, BUFFER
    ld      de, BUFFER + 1
    ld      bc, 10 * 512 - 1
    ld      (hl), $E5
    ldir
    ld      hl, 0
    ld      (t_sum), hl
    ld      (t_bad), hl
    ld      hl, format_one
    jp      each_track
df_no:
    or      a
    ret

fits:                           ; can the drive hold the format?
    ld      a, (ix + MD_TRACKS)
    cp      80
    ld      a, 0
    jr      nz, df_no
    ld      a, (ix + MD_DTRACKS)
    sub     80
    ret     z
    ld      a, FE_UNKNOWN
    jr      df_no

format_one:
    call    format_track
    ret     nz
    push    de
    ld      hl, BUFFER
    call    fd_verify_track
    pop     de
    jp      show_grade

format_track:                   ; ... and see that a second side is one
    push    de
    call    fd_format_track
    pop     de
    ret     nz
    ld      a, d
    or      a
    jr      nz, ft_fine
    or      e
    ret     z
    push    de
    call    fd_two_sides
    pop     de
    ret
ft_fine:
    xor     a
    ret

; ---- C
do_copy:
    ld      ix, src
    call    info
    ret     nz
    ld      ix, tgt
    call    fd_measure
    ret     nz
    call    drive_name
    ld      a, (ix + MD_DTRACKS)
    call    decimal
    ld      hl, m_tracks
    call    print
    call    fd_protected
    ret     nz
    ld      a, (fd_found)
    call    fd_use_format
    call    fits
    ret     nz
    ld      hl, 0
    ld      (t_sum), hl
    ld      (t_bad), hl
    ld      hl, copy_one
    jp      each_track

copy_one:
    push    de
    ld      ix, src
    call    fd_select
    pop     de
    jr      nz, co_end
    call    read_one
    jr      nz, co_end
    push    de
    ld      ix, tgt
    call    fd_select
    pop     de
    ret     nz
    call    format_track
    ret     nz
    push    de
    ld      hl, BUFFER
    call    fd_write_track
    pop     de
    push    de
    ld      hl, BUFFER
    call    z, fd_verify_track
    pop     de
    or      a
    ret     z
    jp      show_grade
co_end:
    ld      ix, tgt
    or      a
    ret

; ---- text
print:                          ; HL = text, ends with 0
    ld      a, (hl)
    or      a
    ret     z
    inc     hl
    call    putc
    jr      print
newline:
    ld      hl, m_nl
    jr      print
putc:
    push    hl
    push    de
    push    bc
    push    ix
    ld      hl, (log_at)
    ld      (hl), a
    inc     hl
    ld      (hl), 0
    ld      (log_at), hl
    ld      e, a
    ld      c, 2
    call    5
    pop     ix
    pop     bc
    pop     de
    pop     hl
    ret
decimal:                        ; A
    ld      l, a
    ld      h, 0
number:                         ; HL
    ld      bc, -1000 & $FFFF
    ld      e, 0                ; E = 1 when a digit has been printed
    call    nu_digit
    ld      bc, -100 & $FFFF
    call    nu_digit
    ld      bc, -10 & $FFFF
    call    nu_digit
    ld      a, l
    add     a, '0'
    jr      putc
nu_digit:
    ld      a, '0' - 1
nu_loop:
    inc     a
    add     hl, bc
    jr      c, nu_loop
    push    af
    or      a
    sbc     hl, bc
    pop     af
    cp      '0'
    jr      nz, nu_put
    bit     0, e
    ret     z
nu_put:
    ld      e, 1
    jr      putc
hex_word:                       ; HL
    ld      a, h
    call    hex_byte
    ld      a, l
hex_byte:
    push    af
    rrca
    rrca
    rrca
    rrca
    call    hex_digit
    pop     af
hex_digit:
    and     15
    add     a, $90
    daa
    adc     a, $40
    daa
    jr      putc

; ---- the command line: letters are the command and the drives, digits the size
arguments:
    ld      hl, $FFFF
    ld      (arg_first), hl
    xor     a
    ld      (arg_cmd), a
    dec     a
    ld      (arg_format), a
    ld      hl, $80
    ld      b, (hl)
    inc     b
ar_loop:
    dec     b
    ret     z
    inc     hl
    ld      a, (hl)
    cp      '1'
    jr      c, ar_loop
    cp      '9' + 1
    jr      c, ar_size
    and     $5F
    ld      c, a
    ld      a, (arg_cmd)
    or      a
    jr      nz, ar_drive
    ld      a, c
    ld      (arg_cmd), a
    jr      ar_loop
ar_drive:
    ld      a, c
    sub     'A'
    ld      c, a
    ld      a, (arg_first)
    inc     a
    ld      a, c
    jr      nz, ar_second
    ld      (arg_first), a
    jr      ar_loop
ar_second:
    ld      (arg_second), a
    jr      ar_loop
ar_size:                        ; the first digit is enough: 9, 2, 4, 8
    ld      c, a
    ld      a, (arg_format)
    inc     a
    jr      nz, ar_loop
    ld      a, c
    ld      c, 0
    cp      '9'
    jr      z, ar_set
    inc     c
    cp      '2'
    jr      z, ar_set
    inc     c
    cp      '4'
    jr      z, ar_set
    inc     c
    cp      '8'
    jr      nz, ar_loop
ar_set:
    ld      a, c
    ld      (arg_format), a
    jr      ar_loop

    SECTION data
m_usage:    defb 13, 10, "DT I x, DT R x, DT F x size, DT C x y  (x, y: A or B)", 13, 10
            defb "Info, read, format (90 200 400 800), copy.", 13, 10, 0
m_ready:    defb 13, 10, "Put in the disk(s) and press RETURN, or BRYT to stop.", 0
m_boot:     defb "Put the system disk in A: and press RETURN.", 0
m_drive:    defb ": ", 0
m_tracks:   defb "-track drive", 13, 10, 0
m_kb:       defb " KB", 0
m_double:   defb ", 40-track disk in 80-track drive", 0
m_old:      defb ", old headers on side 1", 0
m_protected: defb ", write protected", 0
m_blank:    defb "Not formatted", 13, 10, 0
m_unknown:  defb "Not a TIKI format", 13, 10, 0
m_bad:      defb " bad. Sum ", 0
m_ok:       defb "OK", 13, 10, 0
m_failed:   defb 13, 10, "Error ", 0
m_nl:       defb 13, 10, 0
t_done:     defb 0
t_ready:    defb 0
src:        defs MD_LEN
tgt:        defs MD_LEN

    SECTION bss
log_at:     defs 2
arg_cmd:    defs 1
arg_first:  defs 1
arg_second: defs 1
arg_format: defs 1
et_do:      defs 2
t_sum:      defs 2
t_bad:      defs 2
sg_result:  defs 1
