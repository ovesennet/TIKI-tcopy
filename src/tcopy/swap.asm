; T-COPY - tcopy/swap.asm: COPY. As many tracks as there is room for are read, and then they
; are written. With two drives this is because a drive that is not selected lets go of the
; disk, and may stop: to change drives for each track is slow.
;
; With one drive, the disk is changed instead. When main memory is full, 16 KB of the tracks
; are moved to video RAM, where they do not show. START's side 0 is written last. Until then the target has a marker there, so that it can
; always be told from the source, and an unfinished copy does not start. The source is
; known by the sums of the sectors on two of its tracks.

    INCLUDE "tiki.inc"
    INCLUDE "disk/disk.inc"
    INCLUDE "tcopy/tcopy.inc"
    INCLUDE "plat/keys.inc"

    PUBLIC  swap_copy, swap_begin, two_copy, ask_disk, asked, look, all_e5, held_mask, data, msg_which, clear_page
    PUBLIC  units, is_blank, fill_e5, add_hl_a, sum_bytes, marker
    EXTERN  fd_forget, fd_select, fd_protected, fd_seek, fd_read_sector, fd_read_id
    EXTERN  fd_format_track, fd_write_track, fd_verify_track, fd_use_format
    EXTERN  fd_where, fd_errors, fd_tries
    EXTERN  format, start_track, end_track, sides, cells, say
    EXTERN  one_drive, use_source, use_target, drive_ready, has_data, grade, written
    EXTERN  ask, wait_key, key_yes, key_break
    EXTERN  src_format, big, good, cell_ptr
    EXTERN  dir_tracks, one_read, one_write, set_cell, poll, show_place, clock_start
    EXTERN  __disk_data_tail, __bss_tail, hide, fetch
    EXTERN  msg_look, msg_erase, msg_put, msg_empty, msg_wrong, msg_locked, msg_bad, msg_same
    EXTERN  msg_reading, msg_writing

ID_TRIES        equ 3           ; to find out which disk it is
NORMAL_TRIES    equ 10

    SECTION low
; -----------------------------------------------------------------------------
; swap_begin: asks for the source disk, since the last one in the drive was most likely
; the target, or T-COPY's own. NZ = stopped.
; -----------------------------------------------------------------------------
swap_begin:
    call    use_source
    ld      hl, name_source
    ld      (msg_which), hl
    ld      hl, msg_put
    jp      ask_disk

; -----------------------------------------------------------------------------
; swap_copy: the source is in the drive, and (format) is the target's format. A = result.
; -----------------------------------------------------------------------------
swap_copy:
    call    clock_start
    call    take_prints
    ret     nz
    ld      hl, (ROM_TICKS)     ; this copy's own number
    ld      (mk_id), hl
    ld      a, r
    ld      (mk_id + 2), a
    call    marker_place
    call    next_place
    call    set_places
    xor     a
    ld      (marked), a
sw_pass:
    call    read_pass
    ret     nz
    call    to_target
    ret     nz
    call    write_pass
    ret     nz
    ld      a, (left)
    or      a
    ret     z
    call    to_source
    jr      z, sw_pass
    ret

; -----------------------------------------------------------------------------
; two_copy: the disks are in their drives, and (format) is the target's format. A = result.
; -----------------------------------------------------------------------------
two_copy:
    call    marker_place
    call    set_places
    xor     a
    ld      (asked), a
tc_pass:
    call    read_pass
    ret     nz
    call    write_pass
    ret     nz
    ld      a, (left)
    or      a
    jr      nz, tc_pass
    ret

set_places:                     ; DE = the first one to be copied, of all from START to END
    ld      (read_at), de
    ld      (write_at), de
    ld      hl, start_track
    ld      a, (end_track)
    sub     (hl)
    inc     a
    ld      b, a
    ld      a, (sides)
    dec     a
    ld      a, b
    jr      z, sp_one
    add     a, a
sp_one:
    ld      (left), a
    ld      hl, 0
    ld      (data), hl          ; the tracks are in slots
    ret

next_place:                     ; DE = the place after it. After the last: START's side 0
    inc     e
    ld      a, (sides)
    dec     a
    cp      e
    ret     nc
    ld      e, 0
    inc     d
    ld      a, (end_track)
    cp      d
    ret     nc
    ld      a, (start_track)
    ld      d, a
    ret

; -----------------------------------------------------------------------------
; Reads until there is no room for one more, or no more to read. A = result.
; -----------------------------------------------------------------------------
read_pass:
    call    find_slots
    xor     a
    ld      (held), a
    ld      (slot_next), a
    ld      (hidden), a
    ld      hl, MASKS
    ld      (mask_at), hl
rp_track:
    ld      a, (left)
    or      a
    ret     z
    call    was_asked
    call    nz, ts_in
    ret     nz
    ld      de, (read_at)
    call    is_blank
    jr      nz, rp_used
    ld      de, 0               ; it needs nothing
    call    keep_mask
    jr      rp_next
rp_used:
    call    track_slots         ; is there room, if none of it is empty?
    ld      b, a
    call    make_room
    jr      nc, rp_room
    xor     a                   ; no: it is time to write them
    ret
rp_room:
    call    track_slots
    ld      b, a
    ld      a, (slot_next)
    ld      hl, SLOTS
    call    add_hl_a
    ld      de, units
    ld      c, b
    ld      b, 0
    ldir
    call    map_track
    ld      de, (read_at)
    ld      hl, msg_reading
    call    show_place
    call    one_read
    jr      nz, rp_lost
    call    keep_track
    ld      de, (read_at)
    call    held_cell
rp_next:
    ld      de, (read_at)
    call    next_place
    ld      (read_at), de
    ld      hl, left
    dec     (hl)
    ld      hl, held
    inc     (hl)
    jr      rp_track
rp_lost:                        ; taken out: ask for it, and read the track again
    cp      FE_AGAIN
    jp      z, rp_track
    cp      FE_READY
    jr      nz, rp_end
    call    one_drive
    ld      a, FE_READY
    jr      nz, rp_end
    ld      de, (read_at)
    ld      c, ' '
    call    set_cell
    ld      hl, msg_empty
    call    ts_ask
    jp      z, rp_track
rp_end:
    or      a
    ret

; make_room: B free slots. If there are fewer, what was read last is hidden in video RAM, and
; its slots come after the others as free ones. Carry = there is no room there either, or
; there are two drives: to change them sooner takes less time than to hide it.
;
; The first to be hidden are far enough from the start that there are always free slots again
; when they are written: see wp_hidden.
make_room:
    ld      hl, slot_next
    ld      a, (slot_count)
    sub     (hl)
    cp      b
    ret     nc
    ld      c, a                ; B = how many
    call    one_drive
    scf
    ret     nz
    ld      hl, slot_next
    ld      a, b
    sub     c
    ld      b, a
    ld      a, (hidden)
    add     a, b
    cp      HIDE_MOST + 1
    ccf
    ret     c
    sub     b
    jr      nz, mr_slot
    ld      a, (hl)             ; the first time: the last ones that are in use
    sub     b
    ld      (hide_at), a
mr_slot:
    push    bc
    ld      hl, hide_at
    ld      a, (hl)
    inc     (hl)
    ld      hl, SLOTS
    call    add_hl_a
    ld      d, (hl)             ; its page
    ld      a, (hidden)
    inc     a
    ld      (hidden), a
    add     a, HIDE_AT - 1
    ld      (hl), a
    push    af
    ld      hl, slot_count
    ld      a, (hl)
    inc     (hl)
    ld      hl, SLOTS
    call    add_hl_a
    ld      (hl), d
    pop     af
    ld      h, d
    call    hide
    pop     bc
    djnz    mr_slot
    or      a
    ret

; is_blank: Z = the cell of DE has '-': nothing on the source belongs on that track. good =
; what the cell gets when it is done. Keeps DE.
is_blank:
    call    cell_ptr
    ld      a, (hl)
    cp      '-'
    jr      z, ib_set
    ld      a, '0'
ib_set:
    ld      (good), a
    cp      '-'
    ret

held_cell:                      ; the track DE is in memory. The cell remembers the source's
    ld      a, (good)           ; error, or that it is blank
    ld      c, a
    cp      '-'
    jr      z, hc_set
    ld      a, (grade)
    ld      c, 'R'
    or      a
    jr      z, hc_set
    add     a, '0'
    ld      c, a
hc_set:
    jp      set_cell

; What was read last stays in its slots, but one with only E5 is free again. A bit for
; each slot goes to the track's mask, 1 = kept.
keep_track:
    ld      a, (slot_next)
    ld      hl, SLOTS
    call    add_hl_a
    ld      d, h                ; DE = the next that is free, HL = the one to look at
    ld      e, l
    call    track_slots
    ld      b, a
    ld      ix, 0               ; the mask
kt_slot:
    add     ix, ix
    push    bc
    push    de
    push    hl
    ld      h, (hl)
    ld      l, 0
    ld      a, b                ; the last one of single density is half in use
    ld      bc, 512
    dec     a
    jr      nz, kt_size
    ld      a, (format)
    or      a
    jr      nz, kt_size
    ld      b, 1
kt_size:
    call    all_e5
    pop     hl
    pop     de
    pop     bc
    jr      z, kt_empty
    inc     ix
    ld      a, (de)             ; the two change places
    ld      c, (hl)
    ld      (hl), a
    ld      a, c
    ld      (de), a
    inc     de
    ld      a, (slot_next)
    inc     a
    ld      (slot_next), a
kt_empty:
    inc     hl
    djnz    kt_slot
    push    ix
    pop     de
keep_mask:                      ; DE = the next track's
    ld      hl, (mask_at)
    ld      (hl), e
    inc     hl
    ld      (hl), d
    inc     hl
    ld      (mask_at), hl
    ret

; -----------------------------------------------------------------------------
; Writes the tracks that are held. A = result.
; -----------------------------------------------------------------------------
write_pass:
    xor     a
    ld      (slot_next), a
    ld      hl, MASKS
    ld      (mask_at), hl
wp_track:
    ld      a, (held)
    or      a
    ret     z
    call    was_asked
    call    nz, tt_in
    ret     nz
    ld      hl, (mask_at)
    ld      e, (hl)
    inc     hl
    ld      d, (hl)
    ld      (held_mask), de
    ex      de, hl              ; its first bit to the top
    call    track_slots
    ld      b, a
    ld      a, 16
    sub     b
wp_shift:
    add     hl, hl
    dec     a
    jr      nz, wp_shift
    ex      de, hl              ; DE = mask
    ld      a, (slot_next)
    ld      c, a
    ld      hl, SLOTS
    call    add_hl_a
    ld      ix, units
wp_unit:
    ld      a, PAGE / 256       ; full of E5
    sla     e
    rl      d
    jr      nc, wp_put
    ld      a, (hl)
    inc     hl
    inc     c
    cp      HIDE_AT
    call    nc, wp_hidden
wp_put:
    ld      (ix + 0), a
    inc     ix
    djnz    wp_unit
    ld      a, c
    ld      (slot_after), a
    call    map_track
    ld      de, (write_at)
    ld      hl, msg_writing
    call    show_place
    ld      de, (write_at)
    call    is_blank
    call    cell_grade
    ld      (grade), a
    call    one_write
    jr      nz, wp_lost
    ld      hl, held            ; done: on to the next one
    dec     (hl)
    ld      hl, (mask_at)
    inc     hl
    inc     hl
    ld      (mask_at), hl
    ld      a, (slot_after)
    ld      (slot_next), a
    ld      de, (write_at)
    call    next_place
    ld      (write_at), de
    jp      wp_track
wp_lost:                        ; taken out, or protected: ask for it, and write the track
    ld      b, a                ; again
    call    one_drive
    ld      a, b
    jr      nz, wp_end
    cp      FE_AGAIN
    jr      z, wp_cell
    cp      FE_WPROT + 1
    jr      nc, wp_end
wp_cell:
    push    af
    ld      de, (write_at)
    call    held_cell
    pop     bc
    ld      a, (start_track)    ; but not START's side 0: the marker is gone, so nobody
    cp      d                   ; knows which disk it is
    jr      nz, wp_ask
    ld      a, e
    or      a
    jr      nz, wp_ask
    call    was_asked           ; (R there is safe: the source has the same on that track)
    ld      a, b
    cp      FE_AGAIN
    jp      z, wp_track
    jr      wp_end
wp_ask:
    ld      a, b
    cp      FE_AGAIN
    call    nz, tt_why
    jp      z, wp_track
wp_end:
    or      a
    ret

wp_hidden:                      ; the B'th last sector is in video RAM: A = the slot that it is
    push    hl                  ; put in. They are the first ones: what they held is on the
    push    de                  ; target already
    push    bc
    ld      hl, SLOTS - 1
    ld      c, b
    ld      b, 0
    add     hl, bc
    ld      d, (hl)
    push    de
    call    fetch
    pop     af
    pop     bc
    pop     de
    pop     hl
    ret

was_asked:                      ; NZ = there has been a question since the disk was checked
    ld      hl, asked
    ld      a, (hl)
    ld      (hl), 0
    or      a
    ret

cell_grade:                     ; A = the digit in the cell of DE, 0 if it is R
    ld      hl, cells
    ld      a, e
    or      a
    ld      a, d
    jr      z, cg_side
    add     a, TRACKS
cg_side:
    call    add_hl_a
    ld      a, (hl)
    sub     '0'
    cp      9
    ret     c
    xor     a
    ret

; -----------------------------------------------------------------------------
; Memory: slots of 512 bytes, each a sector, or four in single density. SLOTS has the high
; byte of each one's address.
; -----------------------------------------------------------------------------
find_slots:
    ld      de, SLOTS
    ld      c, 0
    ld      hl, __disk_data_tail + 255 ; below video RAM's end ...
    ld      b, PAGE / 256
    call    fs_part
    ld      hl, __bss_tail + 255 ; ... and from the program to the ROM's part
    ld      b, FREE_END / 256
    ld      a, (big)
    or      a
    jr      z, fs_all
    ld      b, MAP / 256
fs_all:
    call    fs_part
    ld      a, c
    ld      (slot_count), a
clear_page:                     ; the sector that all empty ones share
    ld      hl, PAGE
    ld      bc, 512
fill_e5:                        ; BC bytes at HL
    ld      (hl), $E5
    ld      d, h
    ld      e, l
    inc     de
    dec     bc
    ldir
    ret
fs_part:                        ; from H to B
    ld      a, h
    inc     a
    cp      b
    ret     nc
    dec     a
    ld      (de), a
    inc     de
    inc     c
    inc     h
    inc     h
    jr      fs_part

track_slots:                    ; A = slots for a track. Keeps the others
    ld      a, (format)
    or      a
    ld      a, 5
    ret     z
    add     a, a
    ret

add_hl_a:
    add     a, l
    ld      l, a
    ret     nc
    inc     h
    ret

map_track:                      ; units, for the driver: where each sector is
    ld      hl, units
    ld      de, fd_where
    ld      a, (format)
    or      a
    jr      z, mt_single
    ld      b, 10
mt_sector:
    xor     a
    ld      (de), a
    inc     de
    ld      a, (hl)
    ld      (de), a
    inc     hl
    inc     de
    djnz    mt_sector
    ret
mt_single:
    ld      c, 0                ; sector - 1
mt_part:
    ld      a, c
    rrca                        ; 128 x its lowest bit
    and     $80
    ld      (de), a
    inc     de
    ld      a, c
    rrca
    and     1
    add     a, (hl)
    ld      (de), a
    inc     de
    inc     c
    ld      a, c
    cp      18
    ret     z
    and     3
    jr      nz, mt_part
    inc     hl
    jr      mt_part

all_e5:                         ; Z = the BC bytes at HL are
    ld      a, (hl)
    cp      $E5
    ret     nz
    inc     hl
    dec     bc
    ld      a, b
    or      c
    jr      nz, all_e5
    ret

; -----------------------------------------------------------------------------
; Changing disks: asks until the right one is there. NZ = stopped.
; -----------------------------------------------------------------------------
to_source:
    ld      hl, name_source
    ld      (msg_which), hl
    ld      hl, msg_put
ts_ask:
    call    use_source
    call    ask_disk
    ret     nz
ts_in:
    call    use_source
    call    source_in
    ret     z
    cp      FE_STOPPED
    jr      z, stop_here
    ld      hl, msg_empty
    cp      FE_READY
    jr      z, ts_ask
    ld      hl, msg_wrong
    jr      ts_ask
stop_here:
    or      a
    ret

source_in:                      ; Z = the source is in the drive
    call    drive_ready
    ret     nz
    call    same_prints
    ret     nz
    ld      a, (start_track)    ; the target can have the same prints, if the marker is
    or      a                   ; not on track 0 and it is an older copy
    ret     z
    call    has_marker
    jr      z, wrong_disk
    cp      FE_WRONG
    jr      nz, stop_here
    xor     a
    ret
wrong_disk:
    ld      a, FE_WRONG
    or      a
    ret

to_target:
    ld      hl, name_target
    ld      (msg_which), hl
    ld      hl, msg_put
tt_ask:
    call    use_target
    call    ask_disk
    ret     nz
tt_in:
    call    use_target
    call    target_in
    ret     z
    cp      FE_STOPPED
    jr      z, stop_here
tt_why:                         ; A = what is wrong with the disk that is there
    ld      hl, tt_reasons
tt_find:
    cp      (hl)
    inc     hl
    jr      z, tt_found
    inc     hl
    inc     hl
    bit     7, (hl)             ; the last is for all others
    jr      z, tt_find
    inc     hl
tt_found:
    ld      a, (hl)
    inc     hl
    ld      h, (hl)
    ld      l, a
    jr      tt_ask

target_in:                      ; Z = the target is in the drive, and has the marker
    call    drive_ready
    ret     nz
    call    fd_protected
    ret     nz
    ld      a, (marked)
    or      a
    jp      nz, has_marker
    call    use_source          ; the first time. It must not be the source
    call    same_prints
    ld      hl, msg_same
    jr      z, ti_ask
    cp      FE_WRONG
    jr      nz, stop_here
    call    use_target
    call    has_data
    jr      z, ti_go
    cp      FE_HAS_DATA
    jr      nz, stop_here
    ld      hl, msg_erase
ti_ask:
    push    hl
    call    use_target
    pop     hl
    call    ask
    ret     nz
ti_go:
    call    poll
    ret     nz
    call    use_target
    ld      a, (format)
    call    fd_use_format
    call    put_marker
    ret     nz
    ld      a, 1
    ld      (marked), a
    xor     a
    ret

ask_disk:                       ; HL = message. Until a disk is put in. NZ = stopped
    ld      de, swap_keys
    ld      a, 2
    call    wait_key
    ret     nz
    call    fd_forget           ; (the head may have been moved)
    ld      hl, msg_look
    call    say
    xor     a
    ld      (asked), a
    ret

; -----------------------------------------------------------------------------
; The marker: the same 128 bytes all over START's side 0. IX = medium, with the format.
; A = result.
; -----------------------------------------------------------------------------
put_marker:
    ld      a, 1
    ld      (written), a
    call    fd_select
    ret     nz
    call    marker_place
    call    fd_format_track
    ret     nz
    call    marker_page
    call    marker_place
    ld      hl, 0
    call    fd_write_track
    jr      nz, pm_done
    call    marker_place
    ld      hl, 0
    call    fd_verify_track
pm_done:
    push    af
    call    clear_page
    pop     af
    ret

marker_place:
    ld      a, (start_track)
    ld      d, a
    ld      e, 0
    ret

has_marker:                     ; Z = it is there, FE_WRONG = it is not
    call    fd_select
    ret     nz
    call    marker_page
    ld      a, ID_TRIES
    ld      (fd_tries), a
    call    marker_place
    ld      hl, 0
    call    fd_verify_track
    ld      c, a
    ld      a, NORMAL_TRIES
    ld      (fd_tries), a
    push    bc
    call    clear_page
    pop     bc
    ld      a, c
    cp      FE_READY
    jr      z, hm_done
    cp      FE_STOPPED
    jr      z, hm_done
    ld      hl, fd_errors       ; one good sector is enough
    ld      b, (ix + MD_SECS)
hm_find:
    ld      a, (hl)
    or      a
    ret     z
    inc     hl
    djnz    hm_find
    ld      a, FE_WRONG
hm_done:
    or      a
    ret

marker_page:                    ; fills PAGE with it, and all sectors are there
    ld      hl, marker
    ld      de, PAGE
    ld      bc, 128
    ldir
    ld      hl, PAGE
    ld      bc, 512 - 128
    ldir
    call    page_units
    push    ix
    call    map_track
    pop     ix
    ret
page_units:                     ; all of the track is PAGE
    ld      hl, units
    ld      b, 10
mp_unit:
    ld      (hl), PAGE / 256
    inc     hl
    djnz    mp_unit
    ret

; -----------------------------------------------------------------------------
; The source's prints: for each sector on track 0 and the directory's track a sum, if it
; can be read. PAGE is full of E5 again afterwards.
; -----------------------------------------------------------------------------
take_prints:                    ; NZ = the disk cannot be read there
    ld      hl, prints
    ld      b, 2 * MAX_SECS * 3
tp_clear:
    ld      (hl), 0
    inc     hl
    djnz    tp_clear
    ld      hl, tp_sector
    call    both_tracks
    ret     nz
    ld      a, (matches)
    or      a
    ld      a, FE_NOTHING
    jr      z, tp_none
    xor     a
tp_none:
    or      a
    ret
tp_sector:                      ; from look: A = result, HL = its print
    or      a
    jr      nz, tp_next
    push    hl
    call    page_sum
    pop     hl
    ld      (hl), 1
    inc     hl
    ld      (hl), e
    inc     hl
    ld      (hl), d
    ld      hl, matches
    inc     (hl)
tp_next:
    xor     a
    ret

; Z = the disk in the drive has the same, as far as both can be read. FE_WRONG = it has
; not. IX = the source's medium.
same_prints:
    ld      hl, sp_sector
    call    both_tracks
    ret     nz
    ld      a, (matches)
    or      a
    jp      z, wrong_disk
    xor     a
    ret
sp_sector:
    or      a
    jr      nz, tp_next
    bit     0, (hl)
    jr      z, tp_next
    push    hl
    call    page_sum
    pop     hl
    inc     hl
    ld      a, (hl)
    cp      e
    jp      nz, wrong_disk
    inc     hl
    ld      a, (hl)
    cp      d
    jp      nz, wrong_disk
    ld      hl, matches
    inc     (hl)
    jr      tp_next

both_tracks:                    ; HL = what to do with each sector. A = result
    ld      (bt_do), hl
    xor     a
    ld      (matches), a
    ld      hl, prints
    ld      (print_at), hl
    ld      d, a
    call    bt_track
    jr      nz, bt_done
    ld      hl, prints + MAX_SECS * 3
    ld      (print_at), hl
    ld      a, (src_format)
    ld      hl, dir_tracks
    call    add_hl_a
    ld      d, (hl)
    call    bt_track
bt_done:
    push    af
    call    clear_page
    pop     af
    or      a
    ret
bt_track:
    ld      hl, bt_sector
    jr      look
bt_sector:
    ld      hl, (print_at)
    push    hl
    ld      de, (bt_do)
    ex      de, hl
    call    bt_jump
    pop     hl
    inc     hl
    inc     hl
    inc     hl
    ld      (print_at), hl
    ret
bt_jump:
    push    hl
    ex      de, hl
    ret

page_sum:                       ; DE = the sum of a sector in PAGE
    ld      hl, PAGE
    ld      de, 0
    ld      a, (ix + MD_SIZE)
    or      a
    ld      bc, $8001           ; 128, or two rounds of 256
    jr      z, ps_byte
    ld      bc, $0002
sum_bytes:                      ; of B bytes at HL, in C rounds, added to DE
ps_byte:
    ld      a, (hl)
    inc     hl
    add     a, e
    ld      e, a
    add     a, d
    rlca
    ld      d, a
    djnz    ps_byte
    dec     c
    jr      nz, ps_byte
    ret

; -----------------------------------------------------------------------------
; look: reads side 0 of track D, a sector at a time, to PAGE, and calls HL for each with A
; = its result. NZ from there ends it, and so does a drive that is not ready or BRYT. In
; the order of their numbers another one passes between two, which gives the time.
; -----------------------------------------------------------------------------
look:
    ld      (lk_do), hl
    push    de
    call    fd_select
    pop     de
    ret     nz
    ld      e, 0
    call    fd_seek
    ret     nz
    ld      a, 3
    ld      (lk_missing), a
    ld      c, 1
lk_sector:
    ld      b, ID_TRIES
lk_try:
    push    bc
    ld      hl, PAGE
    ld      e, 0
    call    fd_read_sector
    pop     bc
    jr      z, lk_have
    cp      FE_READY
    jr      z, lk_end
    cp      FE_TIMEOUT
    jr      z, lk_end
    cp      FE_NOSEC            ; a second each: not many of them
    jr      z, lk_none
    djnz    lk_try
    jr      lk_have
lk_none:
    ld      hl, lk_missing
    dec     (hl)
    jr      z, lk_enough
    push    af
    push    bc
    ld      e, 0
    call    fd_read_id          ; no headers at all?
    pop     bc
    pop     hl
    cp      FE_NOSEC
    jr      z, lk_enough
    ld      a, h
lk_have:
    push    bc
    ld      hl, (lk_do)
    push    ix
    call    bt_jump
    pop     ix
    push    af
    call    poll
    jr      nz, lk_stopped
    pop     af
    pop     bc
    jr      nz, lk_end
    inc     c
    ld      a, (ix + MD_SECS)
    cp      c
    jr      nc, lk_sector
    xor     a
    ret
lk_enough:                      ; the rest are as good as missing: HL is told once
    ld      a, FE_NOSEC
    ld      hl, (lk_do)
    jp      bt_jump
lk_stopped:
    pop     bc
    pop     bc
lk_end:
    or      a
    ret

    SECTION low_data
; It starts when the ROM reads it as a boot sector: at BOOT_AT, with a copy at 0080. For the
; user it says that the copy is not finished, and it starts the next disk.
marker:
    ld      hl, BOOT_AT + mk_text - marker
mk_next:
    ld      a, (hl)
    inc     hl
    or      a
    jr      z, mk_wait
    call    ROM_CONOUT
    jr      mk_next
mk_wait:
    call    ROM_CONIN
    jp      ROM_BOOT
mk_text:
    defb    13, 10, "T-COPY: THIS COPY IS NOT FINISHED.", 13, 10
    defb    "Change the disk and press a key.", 13, 10, 0
    defs    marker + 124 - ASMPC
mk_id:      defs 4              ; differs between copies

data:       defw BUFFER         ; for the driver: a track in one piece, or 0 = in slots

swap_keys:
    defb    KEY_SPACE
    defw    key_yes
    defb    KEY_BRYT
    defw    key_break
    defb    255
    defw    0

tt_reasons:                     ; what is wrong with the disk that came as the target
    defb    FE_READY
    defw    msg_empty
    defb    FE_WPROT
    defw    msg_locked
    defb    FE_KEPT
    defw    msg_put
    defb    FE_WRONG
    defw    msg_wrong
    defb    255
    defw    msg_bad


    SECTION data
name_source: defb "SOURCE", 0
name_target: defb "TARGET", 0
msg_which:  defw name_source

    SECTION bss
left:       defs 1              ; tracks that are not read yet
held:       defs 1              ; ... and that are in memory
read_at:    defs 2              ; side, track
write_at:   defs 2
marked:     defs 1              ; 1 = the target has the marker
asked:      defs 1
slot_count: defs 1
slot_next:  defs 1
slot_after: defs 1              ; ... when the track that is written is done
hidden:     defs 1              ; slots that are in video RAM
hide_at:    defs 1              ; the next one to go there
mask_at:    defs 2
held_mask:  defs 2              ; of the track that is written: 0 = all of it is empty
units:      defs 10             ; the high bytes of the current track's slots
prints:     defs 2 * MAX_SECS * 3 ; 1 = read, sum
print_at:   defs 2
matches:    defs 1
bt_do:      defs 2
lk_do:      defs 2
lk_missing: defs 1
