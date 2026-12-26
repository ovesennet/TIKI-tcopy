; T-COPY - tcopy/pages.asm: help and disk info, which are shown in the grids' place, and the
; packed texts (tools\make-text.py).

    INCLUDE "tiki.inc"
    INCLUDE "disk/disk.inc"
    INCLUDE "tcopy/tcopy.inc"

    PUBLIC  key_help, key_info, key_back, scr_page, expand, put_number, pg_draw, pg_text
    EXTERN  text_pairs, pages, insert, nth_text, print_at, lk_wide, COL_G5, COL_WHITE
    EXTERN  list_at, show_page, message, msg_help, msg_info, msg_look, say, colours, stopped
    EXTERN  src, use_source, take_drives, drive_ready, qu_sector, look, marker, names, msg_drive
    EXTERN  fd_exit, fd_protected, fd_detect, fd_found
    EXTERN  read_directory, entry_kind, next_entry, block_counts, chunk_mask, dir_chunks, src_format
    EXTERN  add_hl_a, pg_format

ROW             equ 10          ; lines
ROWS            equ 9
INFO_A          equ 63          ; bytes: the drives' columns
INFO_B          equ 92

; What is known about a drive and its disk
IN_STATE        equ 0           ; 0 = a disk in (IN_FORMAT), 1 = none, 2 = not formatted, 3 = other
IN_TRACKS       equ 1           ; the drive's: 40, 80, 0 = not known
IN_FORMAT       equ 2
IN_LOCKED       equ 3           ; 0 = it can be written to
IN_STARTS       equ 4           ; 0 = the TIKI can start from it
IN_FILES        equ 5           ; 255 = there is no directory
IN_USED         equ 6           ; 2: KB
IN_FREE         equ 8           ; 2
IN_LEN          equ 10
NO_FILES        equ 255

    SECTION low
; -----------------------------------------------------------------------------
; expand: the packed text at HL to DE, until 0. Returns HL past it, DE at the 0 in the result.
; From 128 up, a byte stands for a pair of others. 1 to 7 are values: see scr_status.
; -----------------------------------------------------------------------------
expand:
    ld      a, (hl)
    inc     hl
    or      a
    jr      z, ex_put
    call    ex_code
    jr      expand
ex_code:
    push    hl
    add     a, a
    jr      nc, ex_single
    ld      hl, text_pairs
    call    add_hl_a
    ld      a, (hl)
    inc     hl
    push    hl
    call    ex_code
    pop     hl
    ld      a, (hl)
    pop     hl
    jr      ex_code
ex_single:
    rra
    cp      8
    jr      nc, ex_letter
    call    insert
    pop     hl
    ret
ex_letter:
    pop     hl
    ld      (de), a
    inc     de
    ret
ex_put:
    ld      (de), a
    ret

put_number:                     ; HL = 0-999 to DE, and a 0 after it. DE = at the 0
    xor     a
    ld      bc, -100
    call    pn_digit
    ld      bc, -10
    call    pn_digit
    ld      a, l
    add     a, '0'
    ld      (de), a
    inc     de
    xor     a
    ld      (de), a
    ret
pn_digit:                       ; A = 0: no digit yet, and a 0 is left out
    push    af
    ld      a, '0' - 1
pn_loop:
    inc     a
    add     hl, bc
    jr      c, pn_loop
    or      a
    sbc     hl, bc
    ld      b, a
    pop     af
    or      a
    jr      nz, pn_put
    ld      a, b
    sub     '0'
    ret     z
pn_put:
    ld      a, b
    ld      (de), a
    inc     de
    ret

; -----------------------------------------------------------------------------
; The keys. H goes round the pages, two at a time in 4 colours. I looks at the disks in both
; drives, each time it is pressed. BRYT brings the grids back.
; -----------------------------------------------------------------------------
key_help:
    ld      hl, list_at
    ld      a, (hl)
    sub     HELP_AT
    cp      HELP_PAGES
    jr      nc, kh_first
    ld      a, (colours)
    or      (hl)
    inc     a
    cp      HELP_AT + HELP_PAGES
    jr      c, kh_show
kh_first:
    ld      a, HELP_AT
kh_show:
    ld      hl, msg_help
    jp      show_page

key_back:
    ld      a, (list_at)
    or      a
    ret     z
    xor     a
    jp      show_page

key_info:
    ld      hl, (message)
    push    hl
    call    take_drives
    ld      ix, src
ki_drive:                       ; A = 0, 1
    ld      (ix + MD_DRIVE), a
    ld      (msg_drive), a
    ld      hl, msg_look
    call    say
    call    look_at
    ld      a, (stopped)
    or      a
    jr      nz, ki_stopped
    ld      a, (ix + MD_DRIVE)
    or      a
    ld      de, info
    jr      z, ki_keep
    ld      de, info + IN_LEN
ki_keep:
    ld      hl, now
    ld      bc, IN_LEN
    ldir
    xor     1
    jr      nz, ki_drive
    call    fd_exit
    pop     hl
    ld      (message), hl
    ld      a, INFO_AT
    ld      hl, msg_info
    jp      show_page
ki_stopped:                     ; what was shown before
    call    fd_exit
    pop     hl
    jp      say

; -----------------------------------------------------------------------------
; look_at: what is known about the medium's drive and its disk to now. Keeps IX
; -----------------------------------------------------------------------------
look_at:
    ld      hl, now
    ld      b, IN_LEN
la_clear:
    ld      (hl), 0
    inc     hl
    djnz    la_clear
    call    drive_ready
    push    af
    ld      a, (ix + MD_DTRACKS)
    ld      (now + IN_TRACKS), a
    call    fd_protected
    ld      (now + IN_LOCKED), a
    pop     af
    jr      nz, la_no_disk
    ld      hl, BUFFER
    call    fd_detect
    jr      z, la_format
la_no_disk:
    ld      c, 1
    cp      FE_READY
    jr      z, la_state
    inc     c
    cp      FE_NOSEC
    jr      z, la_state
    inc     c
la_state:
    ld      a, c
    ld      (now + IN_STATE), a
    ret
la_format:
    ld      a, (fd_found)
    ld      (now + IN_FORMAT), a
    ld      (src_format), a
    ld      d, 0
    ld      hl, la_first
    call    look
    sub     FE_KEPT
    ld      (now + IN_STARTS), a
    call    read_directory
    ld      a, NO_FILES
    ld      (now + IN_FILES), a
    ret     nz
    ld      b, 0                ; B = files. IN_USED counts blocks
    ld      hl, BUFFER
la_entry:
    push    bc
    call    entry_kind
    pop     bc
    jr      c, la_next
    ret     nz
    push    hl
    ld      a, 12               ; the first entry of a file? It can be number 1 on a 400 KB
    call    add_hl_a            ; disk, where an entry has two parts
    ld      c, (hl)
    ld      a, (src_format)
    cp      2
    jr      nz, la_part
    res     0, c
la_part:
    inc     hl
    inc     hl
    ld      a, (hl)
    and     $3F
    or      c
    jr      nz, la_blocks
    inc     b
la_blocks:
    inc     hl
    inc     hl
    push    bc
    ld      b, 16
la_block:
    ld      a, (src_format)     ; 800 KB has two bytes for each
    cp      3
    ld      a, (hl)
    inc     hl
    jr      nz, la_number
    or      (hl)
    inc     hl
    dec     b
la_number:
    or      a
    jr      z, la_none
    push    hl
    ld      hl, (now + IN_USED)
    inc     hl
    ld      (now + IN_USED), hl
    pop     hl
la_none:
    djnz    la_block
    pop     bc
    pop     hl
la_next:
    push    bc
    call    next_entry
    pop     bc
    jr      nz, la_entry
    ld      a, b
    ld      (now + IN_FILES), a
    ld      a, (src_format)     ; the disk's blocks, less the directory's and the files'
    add     a, a
    ld      hl, block_counts
    call    add_hl_a
    ld      a, (hl)
    inc     hl
    ld      h, (hl)
    ld      l, a
    dec     hl
    ld      a, (src_format)     ; (one on 90 KB)
    or      a
    jr      z, la_free
    dec     hl
la_free:
    ld      de, (now + IN_USED)
    or      a
    sbc     hl, de
    ex      de, hl              ; HL = in use, DE = free: in KB
    ld      a, (chunk_mask)
    cp      3
    jr      nz, la_put
    add     hl, hl
    ex      de, hl
    add     hl, hl
    ex      de, hl
la_put:
    ld      (now + IN_USED), hl
    ld      (now + IN_FREE), de
    ret

la_first:                       ; the first sector: FE_KEPT = the TIKI can start from it. T-COPY's
    or      a                   ; marker is not a system
    jr      nz, la_not
    ld      hl, PAGE
    ld      de, marker
    ld      b, 16
la_marker:
    ld      a, (de)
    cp      (hl)
    inc     hl
    inc     de
    jr      nz, la_system
    djnz    la_marker
la_not:
    ld      a, FE_NOTHING
    or      a
    ret
la_system:
    xor     a
    jp      qu_sector

; -----------------------------------------------------------------------------
; scr_page: what list_at = A says: help, disk info or the FORMAT command. The place is blank already.
; -----------------------------------------------------------------------------
scr_page:
    ld      e, 33
    sub     HELP_AT
    cp      HELP_PAGES
    jr      nc, pg_info
    ld      c, a
    ld      a, (lk_wide)
    or      a
    ld      a, c
    jr      z, pg_draw
    and     HELP_PAGES - 2      ; the right one first
    push    af
    inc     a
    ld      e, 77
    call    pg_draw
    pop     af
    ld      e, 33
pg_draw:                        ; page A at byte E
    add     a, a
    ld      hl, pages
    call    add_hl_a
    ld      a, (hl)
    inc     hl
    ld      h, (hl)
    ld      l, a
    ld      a, (hl)
    ld      (word_colour), a
    inc     hl
    ld      d, 98
    ld      c, COL_WHITE
    call    pg_text
    ld      d, LIST_Y
    ld      b, ROWS
pg_row:
    ld      a, (word_colour)
    ld      c, a
    call    pg_text
    push    de
    ld      a, (lk_wide)
    or      a
    ld      a, 21
    jr      z, pg_there
    ld      a, 11
pg_there:
    add     a, e
    ld      e, a
    ld      c, COL_G5
    call    pg_text
    pop     de
    ld      a, d
    add     a, ROW
    ld      d, a
    djnz    pg_row
    ret
pg_text:                        ; the packed text at HL, colour C. Keeps B, DE. HL = past it
    push    bc
    push    de
    push    de
    ld      de, TEXT_LINE
    push    bc
    call    expand
    pop     bc
    pop     de
    push    hl
    ld      hl, TEXT_LINE
    xor     a
    call    print_at
    pop     hl
    pop     de
    pop     bc
    ret

pg_info:
    cp      FORMAT_AT - HELP_AT
    jp      z, pg_format
    ld      a, HELP_PAGES
    call    pg_draw
    ld      hl, info
    ld      de, 'A' * 256 + INFO_A
    call    pg_drive
    ld      hl, info + IN_LEN
    ld      de, 'B' * 256 + INFO_B
pg_drive:                       ; D = its letter, E = byte, HL = what is known
    push    hl
    pop     ix
    ld      a, 98
    ld      (row), a
    ld      a, e
    ld      (column), a
    ld      hl, TEXT_LINE
    ld      (hl), d
    inc     hl
    ld      (hl), ':'
    inc     hl
    ld      (hl), 0
    call    pg_line
    ld      a, LIST_Y
    ld      (row), a
    ld      a, (ix + IN_TRACKS) ; the drive
    ld      hl, t_tracks
    call    pg_value
    ld      a, (ix + IN_STATE)  ; the disk
    or      a
    jr      z, pi_disk
    ld      hl, t_states
    dec     a
    call    nth_text
    call    pg_put
    ld      b, 6
pi_unknown:
    push    bc
    call    pg_none
    pop     bc
    djnz    pi_unknown
    ld      a, (ix + IN_STATE)
    dec     a
    jp      z, pg_none
    jr      pi_write
pi_disk:
    ld      a, (ix + IN_FORMAT) ; (7 letters each)
    ld      c, a
    add     a, a
    add     a, a
    add     a, a
    sub     c
    ld      hl, names
    call    add_hl_a
    call    pg_put
    ld      a, (ix + IN_FORMAT)
    cp      2
    ccf
    ld      a, 1
    adc     a, 0
    ld      hl, t_nothing
    call    pg_value
    ld      a, (ix + IN_FORMAT)
    cp      3
    ld      a, 40
    jr      nz, pi_tracks
    add     a, a
pi_tracks:
    ld      hl, t_nothing
    call    pg_value
    ld      a, (ix + IN_FILES)
    inc     a
    jr      nz, pi_files
    call    pg_none
    call    pg_none
    call    pg_none
    jr      pi_starts
pi_files:
    dec     a
    ld      l, a
    ld      h, 0
    ld      de, t_nothing
    call    pg_number
    ld      l, (ix + IN_USED)
    ld      h, (ix + IN_USED + 1)
    ld      de, t_kb
    call    pg_number
    ld      l, (ix + IN_FREE)
    ld      h, (ix + IN_FREE + 1)
    ld      de, t_kb
    call    pg_number
pi_starts:
    ld      a, (ix + IN_STARTS)
    ld      hl, t_starts
    call    pi_choice
pi_write:
    ld      a, (ix + IN_LOCKED)
    ld      hl, t_write
pi_choice:                      ; the first text if A = 0, else the second
    or      a
    jr      z, pg_put
    ld      a, 1
    call    nth_text
    jr      pg_put

pg_value:                       ; A and the text HL, or - if it is 0
    or      a
    jr      z, pg_none
    ex      de, hl
    ld      l, a
    ld      h, 0
pg_number:                      ; HL and the text DE
    push    de
    ld      de, TEXT_LINE
    call    put_number
    pop     hl
pn_unit:
    ld      a, (hl)
    ld      (de), a
    inc     hl
    inc     de
    or      a
    jr      nz, pn_unit
pg_line:
    ld      hl, TEXT_LINE
    jr      pg_put
pg_none:
    ld      hl, t_none
pg_put:                         ; the text HL in the column, and one row on
    ld      a, (column)
    ld      e, a
    ld      a, (row)
    ld      d, a
    add     a, ROW
    ld      (row), a
    ld      c, COL_G5
    xor     a
    jp      print_at

    SECTION low_data
t_tracks:   defb " TRACKS"
t_nothing:  defb 0
t_kb:       defb " KB", 0
t_none:     defb "-", 0
t_states:   defb "NO DISK", 0, "BLANK", 0, "UNKNOWN", 0
t_starts:   defb "YES", 0, "NO", 0
t_write:    defb "OK", 0, "PROTECTED", 0

    SECTION bss
now:        defs IN_LEN         ; while it looks. What is shown is in info
info:       defs 2 * IN_LEN     ; A:, B:
word_colour: defs 1
row:        defs 1
column:     defs 1
