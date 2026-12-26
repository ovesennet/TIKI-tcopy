; T-COPY - tcopy/files.asm: the files on the source. For USED: which tracks they are on. For
; a bigger size: a new directory, and where each part of the new disk comes from.
;
; A disk is counted in chunks of 512 bytes: 0-19 are the system tracks, and the directory
; begins at 20. In single density a chunk is four sectors.

    INCLUDE "tiki.inc"
    INCLUDE "disk/disk.inc"
    INCLUDE "tcopy/tcopy.inc"

    PUBLIC  files_used, files_big, big_read, src_format, big, boots, buffer_units
    PUBLIC  read_directory, entry_kind, next_entry, block_counts, chunk_mask, dir_chunks
    EXTERN  no_results, cell_ptr, scr_grids, scr_value, start_track, end_track, sides
    EXTERN  format, place, there, end_hand, side_hand
    EXTERN  use_source, use_target, set_range, read_there, poll, is_hopeless
    EXTERN  units, add_hl_a, fill_e5, sum_bytes
    EXTERN  fd_select, fd_read_track, fd_use_format, fd_where

SYSTEM          equ 20          ; chunks
LAST_BLOCK      equ 195         ; more than any disk that can be made bigger has in use
LOADER          equ $2E9F       ; the sum of TIKO's boot sector, as it is on a 200 KB disk

    SECTION code
; -----------------------------------------------------------------------------
; files_used: '-' in the cells of the tracks that have no files. IX = the source. A = result
; -----------------------------------------------------------------------------
files_used:
    call    fu_mark
    ret     z
    push    af                  ; no good: the cells are blank again
    call    no_results
    pop     af
    ret
fu_mark:
    call    read_directory
    ret     nz
    call    no_files
    ld      hl, 0               ; the system and the directory are always in use. (90 KB has
fu_system:                      ; only 14 chunks of the first; 200 KB and more have 14-19
    call    mark_chunk          ; on the same track as 13)
    inc     hl
    ld      a, l
    cp      14
    jr      nz, fu_skip
    ld      l, SYSTEM
fu_skip:
    ld      a, (dir_chunks)
    add     a, SYSTEM
    cp      l
    jr      nz, fu_system
    ld      hl, BUFFER
fu_entry:
    call    entry_kind
    jr      c, fu_next
    ret     nz
    push    hl
    ld      a, l
    add     a, 16
    ld      l, a
fu_block:
    ld      c, (hl)
    ld      b, 0
    inc     hl
    ld      a, (src_format)     ; 800 KB has two bytes for each block
    cp      3
    jr      nz, fu_number
    ld      b, (hl)
    inc     hl
fu_number:
    ld      a, b
    or      c
    jr      z, fu_free
    call    good_block
    jr      nc, no_directory_1
    push    hl
    ld      h, b                ; the block's first chunk and its last
    ld      l, c
    add     hl, hl
    ld      bc, SYSTEM
    ld      a, (chunk_mask)
    cp      3
    jr      nz, fu_chunks
    add     hl, hl
fu_chunks:
    add     hl, bc
    call    mark_chunk
    ld      a, (chunk_mask)
    call    add_hl_a
    call    mark_chunk
    pop     hl
fu_free:
    ld      a, l
    and     15
    jr      nz, fu_block
    pop     hl
fu_next:
    call    next_entry
    jr      nz, fu_entry
    call    scr_grids
    xor     a
    ret

mark_chunk:                     ; chunk HL is in use. Keeps HL
    push    hl
    ld      e, 0
    call    mark_part
    pop     hl
    push    hl
    ld      e, 3
    call    mark_part
    pop     hl
    ret
mark_part:
    call    locate
    call    cell_ptr
    ld      (hl), ' '
    ret

no_files:                       ; '-' in all cells from START to END
    ld      a, (start_track)
    ld      d, a
nf_track:
    ld      e, 0
nf_side:
    call    cell_ptr
    ld      (hl), '-'
    inc     e
    ld      a, (sides)
    dec     a
    cp      e
    jr      nc, nf_side
    inc     d
    ld      a, (end_track)
    cp      d
    jr      nc, nf_track
    ret

no_directory_1:
    pop     hl
no_directory:
    ld      a, FE_NODIR
    or      a
    ret

; -----------------------------------------------------------------------------
; The source's directory
; -----------------------------------------------------------------------------
read_directory:                 ; to BUFFER. A = result
    ld      a, (src_format)
    ld      hl, dir_sizes
    call    add_hl_a
    ld      a, (hl)
    ld      (dir_chunks), a
    ld      b, a
    ld      a, (src_format)     ; the chunks in a block, less one
    cp      2
    ld      a, 1
    jr      c, rd_mask
    ld      a, 3
rd_mask:
    ld      (chunk_mask), a
    ld      hl, SYSTEM
    call    fetch
    ret     z
    call    is_hopeless
    jr      nz, no_directory
    or      a
    ret

; Reads B chunks from HL on, at most ten, to BUFFER, without asking about errors. A = result
fetch:
    push    hl
    call    buffer_units
    ld      hl, todo
    push    bc
    ld      b, 10
fe_none:
    ld      (hl), 0
    inc     hl
    djnz    fe_none
    pop     bc
    pop     de
    ld      hl, want
    push    bc
fe_want:
    ld      (hl), e
    inc     hl
    ld      (hl), d
    inc     hl
    inc     de
    djnz    fe_want
    pop     bc
    call    all_parts
    ld      hl, todo
fe_todo:
    ld      (hl), a
    inc     hl
    djnz    fe_todo
fe_track:
    call    next_track
    ret     z
    call    fd_select
    ret     nz
    ld      de, (there)
    ld      hl, 0
    call    fd_read_track
    ret     nz
    call    poll
    ret     nz
    jr      fe_track

all_parts:                      ; A = bits for the parts of a whole chunk
    ld      a, (src_format)
    or      a
    ld      a, 1
    ret     nz
    ld      a, 15
    ret

buffer_units:                   ; units = the ten chunks of BUFFER. Keeps BC
    ld      hl, units
    ld      a, BUFFER / 256
bu_unit:
    ld      (hl), a
    inc     hl
    add     a, 2
    cp      BUFFER / 256 + 20
    jr      nz, bu_unit
    ret

entry_kind:                     ; the entry at HL. Carry = it is free. Z = a file, else A = why not
    ld      a, (hl)
    cp      $E5
    scf
    ret     z
    cp      $20                 ; the user
    jp      nc, no_directory
    xor     a
    ret

next_entry:                     ; Z = that was the last one
    ld      de, 32
    add     hl, de
    ld      a, (dir_chunks)
    add     a, a
    add     a, BUFFER / 256
    cp      h
    ret

good_block:                     ; carry = the source has the block BC, and it is not the directory
    push    hl
    push    de
    ld      a, (dir_chunks)
    ld      e, a
    ld      a, (chunk_mask)
gb_directory:                   ; E = the directory's blocks
    srl     e
    srl     a
    jr      nz, gb_directory
    ld      a, b
    or      a
    jr      nz, gb_last
    ld      a, c
    cp      e
    ccf
    jr      nc, gb_done
gb_last:
    ld      a, (src_format)
    add     a, a
    ld      hl, block_counts
    call    add_hl_a
    ld      e, (hl)
    inc     hl
    ld      d, (hl)
    ld      h, b
    ld      l, c
    or      a
    sbc     hl, de
gb_done:
    pop     de
    pop     hl
    ret

; -----------------------------------------------------------------------------
; files_big: the source is to become a disk of the size (format). Makes NEW_DIR, and MAP: for
; each block of the source's size on the new disk the one it comes from, 0 = none. IX = the
; source. A = result.
; -----------------------------------------------------------------------------
files_big:
    call    read_directory
    ret     nz
    ld      hl, NEW_DIR
    ld      bc, NEW_DIR_LEN
    call    fill_e5
    ld      hl, MAP
    ld      de, MAP + 1
    ld      bc, 511
    ld      (hl), 0
    ldir
    xor     a
    ld      (new_count), a
    ld      a, 2                ; (all the bigger ones have two for the directory)
    ld      (new_block), a
    ld      hl, BUFFER
fb_entry:
    call    entry_kind
    jr      c, fb_next
    ret     nz
    push    hl
    ld      de, entry
    ld      bc, 32
    ldir
    call    new_places
    pop     hl
    ret     nz
fb_next:
    call    next_entry
    jr      nz, fb_entry
    call    look_at_system
    ret     nz
    ld      a, 1
    ld      (big), a
    call    use_target          ; the fields and the grids are the new disk's
    ld      a, (format)
    call    fd_use_format
    xor     a
    ld      (ix + MD_FLAGS), a
    ld      (start_track), a
    ld      (end_hand), a
    ld      (side_hand), a
    ld      a, F_START
    call    scr_value
    call    set_range
    call    no_files
    ld      de, 0
fb_track:
    push    de
    call    plan
    pop     de
    jr      z, fb_blank
    call    cell_ptr
    ld      (hl), ' '
fb_blank:
    inc     e
    ld      a, (ix + MD_SIDES)
    cp      e
    jr      nz, fb_track
    ld      e, 0
    inc     d
    ld      a, (ix + MD_TRACKS)
    cp      d
    jr      nz, fb_track
    call    scr_grids
    call    use_source
    xor     a
    ret

; The files in entry get new places. An entry has 16 KB, but 32 on a 400 KB disk.
new_places:
    ld      hl, entry + 16
    ld      a, (format)
    dec     a
    jr      z, np_small
    ld      a, (src_format)
    cp      2
    jr      nz, np_pairs
    ld      a, (entry + 12)     ; 400 KB to 800: an entry can become two
    rra
    jr      nc, np_extent
    ld      hl, (entry + 15)
    push    hl
    ld      hl, entry + 12
    dec     (hl)
    ld      a, $80              ; the first half is full
    ld      (entry + 15), a
    ld      hl, entry + 16
    call    np_extent
    pop     de
    ret     nz
    ld      a, e
    ld      (entry + 15), a
    ld      hl, entry + 12
    inc     (hl)
    ld      hl, entry + 24
np_extent:
    call    new_entry
    ret     nz
    ld      b, 8
    jr      blocks
np_small:                       ; 90 KB to 200: the same kind of entries
    call    new_entry
    ret     nz
    ld      b, 16
    jr      blocks
np_pairs:                       ; two blocks to one
    ld      a, (format)
    cp      3
    jr      z, np_extent
    call    find_entry          ; 400 KB: and two entries to one
    ret     nz
    ld      a, (entry + 12)
    rra
    jr      nc, np_half
    ld      a, e
    add     a, 8
    ld      e, a
np_half:
    ld      b, 8

; B blocks for the new disk. HL = the source's numbers, one or two for each. DE = where the
; new number goes: a byte, or a word on 800 KB. A = result
blocks:
    push    bc
    ld      c, (hl)
    inc     hl
    ld      b, 0
    ld      a, (chunk_mask)
    ld      (pair), a           ; 1 = small blocks on the source. Two to one?
    dec     a
    jr      nz, bl_have
    ld      a, (format)
    dec     a
    ld      (pair), a
    jr      z, bl_have
    ld      b, (hl)
    inc     hl
    ld      a, 1
    ld      (pair), a
bl_have:
    ld      a, b
    or      c
    jr      z, bl_put           ; a hole in the file
    call    bl_check
    jr      nc, bl_bad
    ld      a, b
    ld      b, c
    ld      c, a
    call    bl_check
    jr      nc, bl_bad
    push    hl                  ; B = the first now, C = the second
    ld      a, (new_block)
    ld      l, a
    ld      h, 0
    ld      a, (pair)
    dec     a
    jr      nz, bl_one
    add     hl, hl
    inc     hl
    ld      a, h                ; (HL = MAP + it)
    add     a, MAP / 256
    ld      h, a
    ld      (hl), c
    dec     hl
    jr      bl_first
bl_one:
    ld      h, MAP / 256
bl_first:
    ld      (hl), b
    ld      hl, new_block
    ld      a, (hl)
    inc     (hl)
    pop     hl
    cp      LAST_BLOCK
    jr      nc, bl_full
bl_put:
    ld      (de), a
    inc     de
    ld      a, (format)
    cp      3
    jr      nz, bl_next
    xor     a
    ld      (de), a
    inc     de
bl_next:
    pop     bc
    djnz    blocks
    xor     a
    ret
bl_check:                       ; carry = the source has block C, or it is 0
    ld      a, c
    or      a
    scf
    ret     z
    push    bc
    ld      b, 0
    call    good_block
    pop     bc
    ret
bl_bad:
    pop     bc
    jp      no_directory
bl_full:
    pop     bc
no_room:
    ld      a, FE_NOFIT
    or      a
    ret

find_entry:                     ; DE = the numbers in NEW_DIR of the 32 KB that entry is a part of
    push    hl
    ld      a, (new_count)
    ld      b, a
    ld      de, NEW_DIR
fi_entry:
    ld      a, b
    or      a
    jr      z, fi_new
    push    bc
    push    de
    ld      hl, entry
    ld      bc, 12 * 256 + $7F  ; the user and the name, without the attributes
    call    fi_same
    jr      nz, fi_not
    ld      bc, 1 * 256 + $1E   ; the extent, but not which half
    call    fi_same
    jr      nz, fi_not
    inc     hl
    inc     de
    ld      bc, 1 * 256 + $3F
    call    fi_same
fi_not:
    pop     de
    pop     bc
    jr      z, fi_found
    ld      hl, 32
    add     hl, de
    ex      de, hl
    dec     b
    jr      fi_entry
fi_same:                        ; Z = B bytes are the same, as far as C goes
    ld      a, (de)
    xor     (hl)
    and     c
    ret     nz
    inc     hl
    inc     de
    djnz    fi_same
    ret
fi_found:                       ; the last part of the file tells how long it is
    ld      hl, 12
    add     hl, de
    ld      a, (entry + 12)
    cp      (hl)
    jr      c, fi_numbers
    ld      (hl), a
    inc     hl
    inc     hl
    inc     hl
    ld      a, (entry + 15)
    ld      (hl), a
fi_numbers:
    ld      hl, 16
    add     hl, de
    ex      de, hl
    pop     hl
    xor     a
    ret
fi_new:
    pop     hl

new_entry:                      ; one more in NEW_DIR, with entry's name: DE = its numbers. Keeps HL
    push    hl
    ld      hl, new_count
    ld      a, (hl)
    inc     (hl)
    ld      l, a
    ld      h, 0
    ld      c, a
    ld      a, (format)         ; there are 64 on 200 KB, else 128
    dec     a
    ld      a, 64
    jr      z, ne_room
    add     a, a
ne_room:
    dec     a
    cp      c
    jr      c, ne_full
    add     hl, hl
    add     hl, hl
    add     hl, hl
    add     hl, hl
    add     hl, hl
    ld      de, NEW_DIR
    add     hl, de
    ex      de, hl
    ld      hl, entry
    ld      bc, 16
    ldir
    push    de
    ld      b, 16
    xor     a
ne_clear:
    ld      (de), a
    inc     de
    djnz    ne_clear
    pop     de
    pop     hl
    ret
ne_full:
    pop     hl
    jp      no_room

; -----------------------------------------------------------------------------
; The system. Its boot sector says where on the disk the rest is, and it has a table for
; each format. boots: 0 = the source has none, 1 = it is known and can be changed for the
; new size, 2 = it is not known: it is left out, and the new disk does not start.
; -----------------------------------------------------------------------------
look_at_system:                 ; A = result
    ld      hl, boots
    ld      (hl), 0
    ld      hl, 0
    call    ls_chunk
    ret     nz
    jr      c, ls_unknown
    ld      hl, BUFFER
    ld      b, 128
    ld      a, (hl)
ls_blank:
    cp      (hl)
    jr      nz, ls_loader
    inc     hl
    djnz    ls_blank
    xor     a
    ret
ls_loader:
    ld      h, BUFFER / 256
    ld      de, $0102
    call    set_loader
    ld      hl, BUFFER
    ld      de, 0
    ld      bc, $4C01
    call    sum_bytes
    ld      hl, LOADER
    or      a
    sbc     hl, de
    jr      nz, ls_unknown
    ld      hl, 11
    call    ls_chunk
    ret     nz
    jr      c, ls_unknown
    ld      hl, BUFFER + $F2    ; the tables are where they should be, and for the bigger
    ld      de, ls_tables       ; disks there is room to keep track of the blocks (KP/M 1.1
    ld      b, 2                ; has too little)
    ld      a, (format)
    dec     a
    jr      z, ls_compare
    ld      b, 6
ls_compare:
    ld      a, (de)
    cp      (hl)
    jr      nz, ls_unknown
    inc     hl
    inc     de
    djnz    ls_compare
    ld      a, 1
    jr      ls_set
ls_unknown:
    ld      a, 2
ls_set:
    ld      (boots), a
    xor     a
    ret
ls_chunk:                       ; chunk HL to BUFFER. Carry = it cannot be read. NZ = no use
    ld      b, 1
    call    fetch
    ret     z                   ; (with no carry)
    call    is_hopeless
    jr      z, ls_end
    xor     a
    scf
    ret
ls_end:
    or      a
    ret

set_loader:                     ; boot sector at H: DE = the first track, side and sector
    push    de
    ld      l, $10
    ld      de, loader
    ex      de, hl
    ld      bc, 5
    ldir
    ex      de, hl
    pop     de
    ld      (hl), e
    inc     l
    ld      (hl), d
    ld      l, $29              ; 512 bytes in a sector
    ld      (hl), 0
    inc     l
    ld      (hl), 2
    ld      l, $30              ; the last one on a track, and one more
    ld      a, e
    add     a, 9
    ld      (hl), a
    ret

set_tables:                     ; chunk 11 at H: the format of A:, and of B: if it is the same
    ld      l, $B8
    ld      a, (hl)
    inc     h
    ld      d, h
    ld      l, $54
    ld      e, $63
    bit     4, a
    jr      z, st_which
    ex      de, hl
st_which:
    push    hl
    push    de
    ld      b, 15
st_compare:
    ld      a, (de)
    cp      (hl)
    jr      nz, st_differ
    inc     hl
    inc     de
    djnz    st_compare
st_differ:
    pop     de
    call    z, st_copy
    pop     de
st_copy:                        ; the new format's table to DE
    ld      a, (format)
    ld      hl, tables - 15
    ld      bc, 15
st_format:
    add     hl, bc
    dec     a
    jr      nz, st_format
    ldir
    ret

; -----------------------------------------------------------------------------
; plan: the ten chunks of the new disk's track D, side E: want = where on the source each
; is, todo = the parts of it, 0 = nowhere. Z = there is nothing on the track. first = the
; number of its first chunk.
; -----------------------------------------------------------------------------
plan:
    ld      a, (format)
    dec     a
    ld      a, d
    jr      z, pl_track
    add     a, a
    add     a, e
pl_track:
    ld      l, a                ; x 10
    ld      h, 0
    add     hl, hl
    ld      d, h
    ld      e, l
    add     hl, hl
    add     hl, hl
    add     hl, de
    ld      (first), hl
    xor     a
    ld      (something), a
    ld      b, a
    ld      c, a
pl_chunk:
    push    bc
    push    hl
    call    pl_source
    ex      de, hl
    pop     hl
    pop     bc
    push    hl
    ld      hl, todo
    add     hl, bc
    ld      (hl), a
    ld      hl, something
    or      (hl)
    ld      (hl), a
    ld      hl, want
    add     hl, bc
    add     hl, bc
    ld      (hl), e
    inc     hl
    ld      (hl), d
    pop     hl
    inc     hl
    inc     c
    ld      a, c
    cp      10
    jr      nz, pl_chunk
    ld      a, (something)
    or      a
    ret

pl_source:                      ; chunk HL of the new disk: HL = the source's, A = its parts
    ld      de, SYSTEM
    or      a
    sbc     hl, de
    jr      nc, pl_data
    ld      a, (boots)
    dec     a
    ld      a, 0
    ret     nz
    add     hl, de
    call    all_parts
    dec     a
    jr      z, pl_all
    ld      a, l                ; 90 KB has 13 and a half
    cp      13
    ld      a, 15
    ret     c
    ld      a, 3
    ret     z
    xor     a
    ret
pl_all:
    inc     a
    ret
pl_data:
    ld      a, h
    or      a
    jr      nz, pl_file
    ld      a, (format)         ; in the new directory?
    dec     a
    ld      a, 3
    jr      z, pl_directory
    ld      a, 7
pl_directory:
    cp      l
    jr      c, pl_file
    ld      a, 1
    ld      (something), a
    xor     a
    ret
pl_file:
    ld      a, (chunk_mask)
    ld      e, a
    and     l
    ld      c, a                ; which one in the block
pl_block:
    srl     h
    rr      l
    srl     e
    jr      nz, pl_block
    ld      a, h                ; past the end of MAP?
    cp      2
    ld      a, 0
    ret     nc
    ld      a, h
    add     a, MAP / 256
    ld      h, a
    ld      l, (hl)
    ld      a, l
    or      a
    ret     z
    ld      h, 0
    ld      a, (chunk_mask)
    ld      e, a
pl_chunks:
    add     hl, hl
    srl     e
    jr      nz, pl_chunks
    ld      b, 0
    add     hl, bc
    ld      c, SYSTEM
    add     hl, bc
    jp      all_parts

; -----------------------------------------------------------------------------
; next_track: of what is left in todo, all that is on one of the source's tracks: there = the
; track, and fd_where = where its sectors go, by units; 0 = not wanted. Z = nothing is left.
; -----------------------------------------------------------------------------
next_track:
    ld      hl, fd_where
    ld      b, 2 * MAX_SECS
    xor     a
    ld      (something), a
nt_clear:
    ld      (hl), a
    inc     hl
    djnz    nt_clear
    ld      c, b
nt_chunk:
    call    nt_parts
    inc     c
    ld      a, c
    cp      10
    jr      nz, nt_chunk
    ld      a, (something)
    or      a
    ret
nt_parts:
    ld      hl, todo
    add     hl, bc
    ld      d, (hl)
    ld      e, 0
nt_part:
    srl     d
    jr      c, nt_wanted
    ret     z
nt_next:
    inc     e
    jr      nt_part
nt_wanted:                      ; part E of chunk C
    push    de
    push    bc
    ld      hl, want
    add     hl, bc
    add     hl, bc
    ld      a, (hl)
    inc     hl
    ld      h, (hl)
    ld      l, a
    call    locate
    ld      a, (something)
    or      a
    jr      nz, nt_there
    inc     a
    ld      (something), a
    ld      (there), de
nt_there:
    ld      hl, (there)
    or      a
    sbc     hl, de
    ld      a, c
    pop     bc
    pop     de
    jr      nz, nt_next         ; on another track
    push    de
    ld      hl, fd_where
    add     a, a
    call    add_hl_a
    ld      a, e
    rrca
    and     $80                 ; 128 x its lowest bit
    ld      (hl), a
    inc     hl
    push    hl
    ld      hl, units
    add     hl, bc
    ld      a, e
    srl     a
    add     a, (hl)
    pop     hl
    ld      (hl), a
    ld      a, $7F              ; and it is not to do any more
nt_bit:
    rlca
    dec     e
    jp      p, nt_bit
    ld      hl, todo
    add     hl, bc
    and     (hl)
    ld      (hl), a
    pop     de
    jr      nt_next

locate:                         ; part E of the source's chunk HL: DE = the place, C = sector - 1
    ld      a, (src_format)
    or      a
    jr      z, lo_single
    ld      bc, 10
    call    divide
    ld      d, a
    ld      e, 0
    ld      a, (src_format)
    dec     a
    ret     z
    srl     d
    rl      e
    ret
lo_single:
    add     hl, hl
    add     hl, hl
    ld      d, a
    add     hl, de
    ld      bc, SYSTEM * 4
    or      a
    sbc     hl, bc
    jr      nc, lo_data
    add     hl, bc              ; the system tracks are read as they are
    call    lo_divide
    ld      d, a
    ret
lo_data:
    call    lo_divide
    add     a, 3
    ld      d, a
    ld      a, c                ; the others with four between two that follow each other
    add     a, a
    add     a, a
    add     a, c
lo_order:
    sub     18
    jr      nc, lo_order
    add     a, 18
    ld      c, a
    ret
lo_divide:
    ld      bc, 18
    ld      e, 0
divide:                         ; HL / BC: A = the result, C = the rest
    ld      a, -1
di_loop:
    inc     a
    or      a
    sbc     hl, bc
    jr      nc, di_loop
    add     hl, bc
    ld      c, l
    ret

; -----------------------------------------------------------------------------
; big_read: what belongs on (place) on the new disk, to units. grade tells how. A = result
; -----------------------------------------------------------------------------
big_read:
    ld      hl, units
    ld      b, 10
br_unit:
    push    bc
    push    hl
    ld      h, (hl)
    ld      l, 0
    ld      bc, 512
    call    fill_e5
    pop     hl
    pop     bc
    inc     hl
    djnz    br_unit
    ld      de, (place)
    call    plan
    ld      hl, (first)
    ld      a, l
    sub     SYSTEM
    or      h
    jr      nz, br_track
    ld      a, (format)         ; the directory
    dec     a
    ld      b, 4
    jr      z, br_directory
    ld      b, 8
br_directory:
    ld      hl, NEW_DIR
    ld      de, units
br_chunk:
    push    bc
    push    de
    ld      a, (de)
    ld      d, a
    ld      e, 0
    ld      bc, 512
    ldir
    pop     de
    inc     de
    pop     bc
    djnz    br_chunk
br_track:
    call    next_track
    jr      z, br_system
    ld      hl, 0
    call    read_there
    ret     nz
    jr      br_track
br_system:
    ld      a, (boots)
    dec     a
    jr      nz, br_done
    ld      de, (units)         ; E = the first one, D = the second
    ld      a, (first)
    or      a
    jr      z, br_loader
    cp      10
    jr      nz, br_done
    ld      a, (first + 1)
    or      a
    ld      h, d
    call    z, set_tables
    jr      br_done
br_loader:
    ld      a, (first + 1)
    or      a
    jr      nz, br_done
    ld      h, e
    ld      de, $0102           ; track 1, side 0, sector 2
    ld      a, (format)
    dec     a
    jr      z, br_set
    ld      de, $0082           ; track 0, side 1
br_set:
    call    set_loader
br_done:
    jp      poll

    SECTION data
; By the source's format: 90, 200, 400, 800
dir_sizes:  defb 2, 4, 8, 8
block_counts: defw 83, 190, 195, 395
loader:     defb $80, $D9, $1E, 3, 1
ls_tables:  defb $D4, $DA, $08, $DF, $7A, $DF
tables:     defb $28, $00, $03, $07, $00, $BD, $00, $3F, $00, $C0, $00, $10, $00, $02, $00 ; 200
            defb $50, $00, $04, $0F, $01, $C2, $00, $7F, $00, $C0, $00, $20, $00, $01, $00 ; 400
            defb $50, $00, $04, $0F, $00, $8A, $01, $7F, $00, $C0, $00, $20, $00, $01, $00 ; 800

    SECTION bss
src_format: defs 1              ; 0-3, as in fd_found
big:        defs 1              ; 1 = the files get new places
boots:      defs 1
dir_chunks: defs 1              ; the source's directory
chunk_mask: defs 1              ; chunks in one of its blocks, less one: 1 or 3
new_count:  defs 1              ; entries in NEW_DIR
new_block:  defs 1              ; the next free one
pair:       defs 1
entry:      defs 32
first:      defs 2
something:  defs 1
want:       defs 20
todo:       defs 10
