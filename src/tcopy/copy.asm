; T-COPY - tcopy/copy.asm: the work on the disks: COPY, FORMAT and CHECK, a track at a
; time. swap.asm has what is different with one drive. This and the disk driver stay in the
; memory that video RAM covers: the parts that draw map it only while they are called.

    INCLUDE "tiki.inc"
    INCLUDE "disk/disk.inc"
    INCLUDE "tcopy/tcopy.inc"

    PUBLIC  key_go, key_quit, side_hand, t_runs, t_asking
    PUBLIC  use_source, use_target, drive_ready, has_data, ask, wait_key, key_yes, key_break
    PUBLIC  one_read, one_write, show_place, set_cell, poll, format, grade, written
    PUBLIC  dir_tracks, error_no, good, src, take_drives, names, qu_sector
    PUBLIC  place, there, read_there, set_range, is_hopeless
    PUBLIC  run, run_ended, finished, end_hand
    EXTERN  swap_begin, swap_copy, ask_disk, asked, look, all_e5, held_mask, data
    EXTERN  clear_page, fill_e5, map_track, units, is_blank, no_units
    EXTERN  files_used, files_big, big_read, src_format, big, boots, buffer_units
    EXTERN  vid_shutdown, key_flush, cells
    EXTERN  fd_init, fd_exit, fd_stop, fd_forget, fd_select, fd_protected, fd_measure, fd_detect
    EXTERN  fd_two_sides, fd_use_format, fd_found, fd_grade, fd_fill_missing
    EXTERN  fd_read_track, fd_write_track, fd_verify_track, fd_format_track
    EXTERN  fd_hook, fd_tick
    EXTERN  mode, start_track, end_track, sides, verify, copy_size, format_size
    EXTERN  source, target, disk_text, minutes, seconds, errors
    EXTERN  message, msg_track, msg_side, msg_drive, stopped
    EXTERN  uses_source, uses_target, no_results, keys, say, key_stop, key_colours, key_dark
    EXTERN  scr_value, scr_grids, scr_cell, scr_disk, scr_time, scr_errors, cell_ptr
    EXTERN  key_watch, clock_start, clock_stop, clock_go, clock, clock_runs, tick_ms
    EXTERN  msg_blank, msg_checking, msg_choice, msg_copying, msg_done, msg_erase, msg_errors
    EXTERN  msg_foreign, msg_formatting, msg_forty, msg_half, msg_kept, msg_look, msg_no_answer
    EXTERN  msg_no_dir, msg_no_disk, msg_no_fit, msg_no_start, msg_no_system, msg_one_head, msg_part
    EXTERN  msg_protected, msg_range, msg_small, msg_spaced, msg_stopped, msg_unfinished, msg_unreadable
    INCLUDE "plat/keys.inc"

ROUNDS          equ 3           ; times a track is written, if it does not come out right
ON_TARGET       equ $80         ; with a number in the grid's cells: the error was there

    SECTION low
; -----------------------------------------------------------------------------
; key_go: G and R. Everything that goes on is shown; at the end the message says
; how it went.
; -----------------------------------------------------------------------------
key_go:
    call    take_drives
    call    run
    push    hl
    call    fd_exit
    pop     hl
    call    say
run_ended:
    ld      hl, t_runs
    inc     (hl)
    ret

take_drives:                    ; the driver, with the keys and the clock. A = 0
    call    fd_init
    ld      hl, key_watch
    ld      (fd_hook), hl
    ld      a, (tick_ms)
    ld      (fd_tick), a
    xor     a
    ld      (stopped), a
    ret

fresh:                          ; no results, and TIME is 00:00
    call    no_results
    ld      (big), a
    ld      (boots), a
    ld      (skip_all), a
    ld      (finished), a
    ld      (clock_runs), a
    ld      (minutes), a
    ld      (seconds), a
    call    scr_errors
    call    scr_time
    jp      scr_grids

run:                            ; HL = the message to end with
    xor     a
    ld      (written), a
    call    fresh
    call    one_drive
    jr      nz, wk_begin
    call    swap_begin
    jp      nz, wy_ends
wk_begin:
    call    uses_source
    jr      z, wk_format
    call    use_source
    ld      hl, msg_look
    call    say
    call    drive_ready
    jp      nz, why
    ld      hl, BUFFER
    call    fd_detect
    jp      nz, why
    call    poll
    jp      nz, why
    call    set_range
    jp      nz, wk_range
    ld      a, (fd_found)
    ld      (src_format), a
    ld      (format), a
    ld      a, (mode)
    cp      M_CHECK
    jr      z, wk_start
    ld      a, (copy_size)      ; SAME, or the size that it is
    or      a
    jr      z, wk_same
    ld      hl, format
    cp      (hl)
    jr      z, wk_same
    ld      (hl), a
    ld      a, FE_SMALL
    jp      c, wy_look
    call    one_drive           ; (the other drive is looked at later)
    jr      nz, wk_big
    call    fits
    jp      nz, why
wk_big:
    call    files_big
    jr      wk_files
wk_same:
    ld      a, (mode)
    cp      M_USED
    jr      nz, wk_go
    call    files_used
wk_files:
    jp      nz, why
wk_go:
    call    one_drive
    jr      nz, wk_target
    call    swap_copy
    jr      z, wk_done
    push    af
    call    not_done
    pop     af
    jp      wy_ends
wk_format:
    ld      a, (format_size)
    ld      (format), a
wk_target:
    call    use_target
    call    prepare
    jp      nz, why
    ld      a, (mode)
    cp      M_FORMAT
    jr      nz, wk_start
    call    set_range
    jp      nz, wk_range
    ld      hl, BUFFER          ; what the sectors of a new disk hold
    ld      bc, TRACK_BYTES
    call    fill_e5
wk_start:
    call    clear_page
    call    clock_start
    ld      a, (start_track)
    ld      d, a
wk_track:
    ld      e, 0
wk_side:
    push    de
    call    one_track
    pop     de
    jr      nz, wk_gave_up
    inc     e
    ld      a, (sides)
    dec     a
    cp      e
    jr      nc, wk_side
    inc     d
    ld      a, (end_track)
    cp      d
    jr      nc, wk_track
wk_done:                        ; what is there to say about it?
    ld      a, 1
    ld      (finished), a
    ld      a, (errors)
    or      a
    ld      hl, msg_errors
    ret     nz
    ld      a, (boots)
    cp      2
    ld      hl, msg_no_start
    ret     z
    ld      a, (start_track)
    or      a
    ld      hl, msg_part
    ret     nz
    ld      a, (end_track)
    inc     a
    cp      (ix + MD_TRACKS)
    ret     nz
    ld      a, (sides)
    cp      (ix + MD_SIDES)
    ret     nz
    ld      hl, msg_done
    call    uses_target
    ret     z
    bit     0, (ix + MD_DSTEP)
    ret     z
    ld      hl, msg_spaced
    ret
wk_range:
    ld      hl, msg_range
    ret
wk_gave_up:                     ; the cell shows nothing, as it is not done
    push    af
    ld      c, ' '
    call    set_cell
    pop     af

; Result A ends the work: HL = the message. But if there is no disk, or it is protected,
; that can be put right. Nobody knows then if it is the same disk as before: start over.
why:
    ld      hl, msg_no_disk
    cp      FE_READY
    jr      z, wy_ask
    ld      hl, msg_protected
    cp      FE_WPROT
    jr      nz, wy_ends
wy_ask:
    call    ask_disk
    jr      nz, wy_ends
    call    fresh
    jp      wk_begin
wy_ends:
    cp      FE_WPROT + 1        ; (the last track with one drive, when the marker is gone)
    jr      nc, wy_look
    ld      a, FE_STOPPED
wy_look:
    ld      hl, reasons
    ld      b, REASONS
wy_find:
    cp      (hl)
    inc     hl
    jr      z, wy_found
    inc     hl
    inc     hl
    djnz    wy_find
wy_found:                       ; (the last one fits all that are not in the list)
    cp      FE_STOPPED
    ld      a, (hl)
    inc     hl
    ld      h, (hl)
    ld      l, a
    ret     nz
    call    uses_target         ; stopped. How is the target?
    ret     z
    ld      hl, msg_kept
    ld      a, (written)
    or      a
    ret     z
    call    one_drive
    ld      hl, msg_half
    ret     z
    ld      hl, msg_unfinished
    ret

one_drive:                      ; Z = it copies to the drive it copies from
    ld      a, (mode)
    cp      M_USED + 1
    jr      c, od_copy
    or      a
    ret
od_copy:
    ld      a, (source)
    ld      hl, target
    cp      (hl)
    ret

not_done:                       ; the tracks in memory, and the one that was at work
    ld      hl, cells
    ld      b, 2 * TRACKS
nd_cell:
    ld      a, (hl)
    and     $7F
    cp      '9'
    jr      c, nd_next
    ld      (hl), ' '
nd_next:
    inc     hl
    djnz    nd_cell
    jp      scr_grids

; -----------------------------------------------------------------------------
; Drives
; -----------------------------------------------------------------------------
use_source:                     ; IX = the medium, for the messages too. Keeps DE
    ld      ix, src
    ld      a, (source)
    jr      us_set
use_target:
    ld      ix, tgt
    ld      a, (target)
us_set:
    ld      (ix + MD_DRIVE), a
    ld      (msg_drive), a
    ret

drive_ready:                    ; there is a disk, and MD_DTRACKS is set. A = result
    ld      e, (ix + MD_DRIVE)
    ld      d, 0
    ld      hl, drive_tracks
    add     hl, de
    ld      a, (hl)
    or      a
    jr      z, dr_measure
    ld      (ix + MD_DTRACKS), a
    jp      fd_select
dr_measure:                     ; once for each drive
    push    hl
    call    fd_measure
    pop     hl
    ret     nz
    ld      a, (ix + MD_DTRACKS)
    ld      (hl), a
    xor     a
    ret

; prepare: the target for (format). Z = it may be written to, else A = why not.
prepare:
    ld      hl, msg_look
    call    say
    call    drive_ready
    ret     nz
    call    fd_protected
    ret     nz
    call    fits
    ret     nz
    call    has_data
    jr      z, pr_go
    cp      FE_HAS_DATA
    jr      nz, pr_no
    ld      hl, msg_erase
    call    ask
    ret     nz
pr_go:
    call    poll
    ret     nz
    ld      a, (format)
    call    fd_use_format
    ld      (ix + MD_FLAGS), 0
    call    disk_name
    xor     a
    ret
pr_no:
    or      a
    ret
fits:                           ; Z = the medium's drive has the tracks that (format) needs
    ld      a, (format)
    cp      3                   ; 800 KB
    jr      nz, ft_yes
    ld      a, (ix + MD_DTRACKS)
    cp      80
    ld      a, FE_FORTY
    ret     nz
ft_yes:
    xor     a
    ret

; has_data: is there something on the disk in the medium's drive? Z = no, FE_HAS_DATA = yes,
; or why it is not known. Uses PAGE and the medium.
has_data:
    ld      hl, PAGE
    call    fd_detect
    jr      z, hd_directory
    cp      FE_NOSEC
    ret     z                   ; not formatted
    cp      FE_READY
    jr      z, pr_no
    cp      FE_SEEK
    jr      z, pr_no
    cp      FE_TIMEOUT
    jr      z, pr_no
hd_yes:
    ld      a, FE_HAS_DATA
    or      a
    ret
hd_directory:                   ; it is empty if there is only E5 on the directory's
    ld      a, (fd_found)       ; track, where the first files are too
    ld      e, a
    ld      d, 0
    ld      hl, dir_tracks
    add     hl, de
    ld      d, (hl)
    ld      hl, hd_sector
    jp      look
hd_sector:
    or      a
    jr      nz, hd_yes
    ld      hl, PAGE
    ld      bc, 512
    ld      a, (ix + MD_SIZE)
    or      a
    jr      nz, hd_size
    ld      bc, 128
hd_size:
    call    all_e5
    jr      nz, hd_yes
    ret

; ask: HL = a question with Y or N. Z = yes, FE_KEPT = no, FE_STOPPED = BRYT.
; wait_key: the same with the keys at DE, which set answer. A = what t_asking shows.
; The clock does not run meanwhile.
ask:
    ld      de, ask_keys
    ld      a, 1
wait_key:
    push    af
    push    de
    push    hl
    call    poll
    jr      nz, wa_stopped
    call    clock_stop
    pop     hl
    pop     de
    ld      b, a
    pop     af
    push    bc
    push    af
    push    de
    push    hl
    call    fd_stop
    pop     hl
    call    say
    xor     a
    ld      (answer), a
    pop     hl
    pop     af
    ld      (t_asking), a
wa_key:
    push    hl
    call    keys
    pop     hl
    ld      a, (answer)
    or      a
    jr      z, wa_key
    xor     a
    ld      (t_asking), a
    pop     af
    call    clock_go
    ld      a, (answer)
    dec     a
    ret     z
    dec     a
    ld      a, FE_KEPT
    jp      z, pr_no
    ld      a, FE_STOPPED
    jp      pr_no
wa_stopped:
    pop     hl
    pop     hl
    pop     hl
    or      a
    ret

key_yes:
    ld      a, 1
    jr      an_set
key_no:
    ld      a, 2
    jr      an_set
key_break:
    ld      a, 3
an_set:
    ld      (answer), a
    ret

; -----------------------------------------------------------------------------
; set_range: SIDE and END follow the disk in IX, unless they are set by hand to less
; than all of it. SIDE BOTH by hand also means that the headers on side 1 are right,
; where fd_detect found a 200 KB disk with old ones. NZ = START is past the end.
; -----------------------------------------------------------------------------
set_range:
    ld      a, (side_hand)
    or      a
    jr      z, sr_sides
    ld      a, (sides)
    dec     a
    jr      z, sr_one
    bit     MF_OLD_SIDE, (ix + MD_FLAGS)
    jr      z, sr_sides
    ld      a, (ix + MD_DSTEP)
    push    af
    ld      a, 2                ; 400 KB
    ld      (fd_found), a
    call    fd_use_format
    pop     af
    ld      (ix + MD_DSTEP), a
    jr      sr_tracks
sr_one:
    ld      a, (ix + MD_SIDES)
    dec     a
    jr      nz, sr_tracks
sr_sides:
    ld      a, (ix + MD_SIDES)
    ld      (sides), a
    xor     a
    ld      (side_hand), a
sr_tracks:
    ld      c, (ix + MD_TRACKS)
    dec     c
    ld      a, (end_hand)
    or      a
    jr      z, sr_end
    ld      a, (end_track)
    cp      c
    jr      c, sr_show
sr_end:
    ld      a, c
    ld      (end_track), a
    xor     a
    ld      (end_hand), a
sr_show:
    call    disk_name
    ld      a, F_END
    call    scr_value
    ld      a, F_SIDE
    call    scr_value
    call    scr_grids
    ld      a, (start_track)
    ld      c, a
    ld      a, (end_track)
    cp      c
    ld      a, 1
    jr      c, sr_done
    dec     a
sr_done:
    or      a
    ret

disk_name:                      ; the disk's size, on the line of facts
    ld      hl, names
    ld      de, 7
    ld      a, (ix + MD_KB)     ; 90, 200, 400, 800: the low bytes differ
    cp      90
    jr      z, dn_show
    add     hl, de
    cp      200
    jr      z, dn_show
    add     hl, de
    cp      400 & 255
    jr      z, dn_show
    add     hl, de
dn_show:
    ld      (disk_text), hl
    jp      scr_disk

; -----------------------------------------------------------------------------
; one_track: track D, side E: read, format, write, verify, as the mode wants. The cell
; gets its digit. A track with errors is copied as well as it goes. NZ = give up:
; A = why. IX = the medium that was last in use.
; -----------------------------------------------------------------------------
one_track:
    ld      a, (mode)           ; one text for all of it: to draw more takes so long that
    ld      hl, msg_copying     ; the disk makes a turn more. The cell tells the rest
    cp      M_USED + 1
    jr      c, ot_say
    ld      hl, msg_checking
    cp      M_CHECK
    jr      z, ot_say
    ld      hl, msg_formatting
ot_say:
    call    show_place
    ld      hl, BUFFER
    ld      (data), hl
    ld      de, (place)
    call    is_blank
    jr      z, ot_blank
    call    uses_source
    jr      z, one_write
    ld      a, (big)            ; its parts are read one by one
    or      a
    jr      z, ot_read
    ld      (held_mask), a
    ld      h, 0
    ld      (data), hl
    call    buffer_units
ot_read:
    call    one_read
    ret     nz
    call    uses_target
    jp      z, ot_end
    ld      a, (big)
    or      a
    call    nz, map_track
    jr      one_write
ot_blank:                       ; nothing on the source belongs there: format only
    call    no_units

one_write:                      ; formats, writes, verifies (place), for which grade is set
    ld      a, ROUNDS
ow_round:
    ld      (rounds), a
    call    use_target
    ld      c, 'w'
    call    begin
    ret     nz
    ld      (there), de
    ld      a, 1
    ld      (written), a
    call    fd_format_track
    jr      nz, ow_bad
    call    poll
    ret     nz
    ld      de, (place)         ; the first time on side 1: is it one?
    ld      a, (start_track)
    cp      d
    jr      nz, ot_write
    ld      a, e
    or      a
    jr      z, ot_write
    call    fd_two_sides
    cp      FE_ONESIDE          ; (a bad track will show later)
    jr      nz, ot_write
    or      a
    ret
ot_write:
    ld      a, (mode)
    cp      M_FORMAT
    jr      z, ot_verify
    ld      hl, (data)          ; formatting has made it full of E5: is that all?
    ld      a, h
    or      a
    jr      nz, ot_data
    ld      de, (held_mask)
    ld      a, d
    or      e
    jr      z, ot_verify
ot_data:
    ld      de, (place)
    call    fd_write_track
    jr      nz, ow_bad
    call    poll
    ret     nz
ot_verify:
    ld      a, (verify)
    or      a
    jr      z, ot_end
    ld      c, 'v'
    call    begin
    ret     nz
    ld      hl, (data)
    call    fd_verify_track
    jr      z, ot_end
ow_bad:                         ; all of it again, before anybody is asked
    call    is_hopeless
    jr      z, ow_ask
    ld      c, a
    ld      a, (rounds)
    dec     a
    jr      nz, ow_round
    ld      a, c
ow_ask:
    call    trouble
    jr      z, one_write
    cp      FE_KEPT
    ret     nz
    ld      hl, grade           ; what was wrong on the source stays there
    ld      a, (hl)
    or      a
    jr      nz, ot_end
    ld      a, (error_no)
    or      ON_TARGET
    ld      (hl), a
ot_end:
    ld      a, (grade)
    or      a
    jr      z, ot_digit
    ld      hl, errors
    inc     (hl)
    push    af
    call    scr_errors
    ld      a, '0'
    ld      (good), a
    pop     af
ot_digit:
    ld      c, a
    ld      a, (good)
    add     a, c
    ld      c, a
    ld      de, (place)
    call    set_cell
    jp      poll

one_read:                       ; reads (place) as well as it goes; grade tells how
    call    use_source
    ld      a, (big)
    or      a
    jp      nz, big_read
    ld      de, (place)
    ld      (there), de
    ld      hl, (data)
read_there:                     ; reads track (there), as fd_read_track with HL
    push    hl
    ld      c, 'r'
    call    begin
    pop     hl
    ret     nz
    push    hl
    ld      de, (there)
    call    fd_read_track
    pop     hl
    jp      z, poll
    push    hl
    call    trouble
    pop     hl
    jr      z, read_there
    cp      FE_KEPT
    ret     nz
    ld      a, (error_no)
    ld      (grade), a
    call    fd_fill_missing
    jp      poll

show_place:                     ; HL = message for track D, side E, the next to work on
    ld      (place), de
    ld      a, d
    ld      (msg_track), a
    ld      a, e
    ld      (msg_side), a
    xor     a
    ld      (grade), a
    jp      say

begin:                          ; C in the cell, and the medium's drive is ready. DE =
    ld      de, (place)         ; the place
    call    set_cell
    call    fd_select
    ld      de, (place)
    ret

; trouble: result A of an operation on the track. error_no = its number for the grid. Then the
; user chooses: Z = try again, FE_KEPT = go on without. Another A = the work ends here. With
; one drive, FE_AGAIN = try again, and asked is set: the disk can have been changed meanwhile.
trouble:
    call    is_hopeless
    jr      z, tb_end
    ld      de, (there)
    call    fd_grade
    ld      (error_no), a
    add     a, '0'
    ld      c, a
    ld      a, (mode)           ; CHECK only tells
    cp      M_CHECK
    jr      z, tb_skip
    ld      a, (skip_all)
    or      a
    jr      nz, tb_skip
    ld      de, (place)
    call    set_cell
    ld      hl, (message)
    push    hl
    ld      hl, msg_choice
    ld      de, choice_keys
    ld      a, 3
    ld      (asked), a
    call    wait_key
    pop     hl
    push    af
    call    say
    call    fd_forget           ; to try again, find the track from track 0
    pop     af
    ret     nz
    call    one_drive
    ld      a, FE_AGAIN
    jr      z, tb_end
    xor     a
    ret
tb_skip:
    ld      a, FE_KEPT
tb_end:
    or      a
    ret
is_hopeless:                    ; Z = neither trying again nor going on will help. Keeps A
    ld      hl, hopeless
    ld      bc, HOPELESS
    cpir
    ret
key_all:
    ld      a, 1
    ld      (skip_all), a
    jp      key_no

set_cell:                       ; C in the cell of track D, side E. Keeps DE, IX
    call    cell_ptr
    ld      (hl), c
    push    de
    call    scr_cell
    pop     de
    ret

poll:                           ; the clock and the keys. NZ = BRYT, A = FE_STOPPED
    call    clock
    ld      hl, run_keys
    call    keys
    ld      a, (stopped)
    or      a
    ret     z
    ld      a, FE_STOPPED
    or      a
    ret

; -----------------------------------------------------------------------------
; key_quit: there is no TIKO to go back to: the TIKI starts from the disk in A:. The ROM
; would run a boot sector with nothing in it too, and hang, so that is looked for.
; -----------------------------------------------------------------------------
key_quit:
    call    fd_init
    ld      ix, src
    xor     a
    ld      (ix + MD_DRIVE), a
    ld      (msg_drive), a
    ld      hl, msg_look
    call    say
    call    drive_ready
    jr      nz, qu_quit         ; the ROM asks for a disk
    ld      hl, PAGE
    call    fd_detect
    jr      nz, qu_quit
    ld      d, 0
    ld      hl, qu_sector
    call    look
    cp      FE_NOTHING
    jr      nz, qu_quit
    call    fd_exit
    ld      hl, msg_no_system
    jp      say
qu_quit:
    call    fd_exit
    call    vid_shutdown
    call    key_flush
    jp      ROM_BOOT
qu_sector:                      ; only the first: are 128 bytes of it the same?
    or      a
    jr      nz, qu_end
    ld      hl, PAGE
    ld      a, (hl)
    ld      b, 127
qu_byte:
    inc     hl
    cp      (hl)
    jr      nz, qu_end
    djnz    qu_byte
    ld      a, FE_NOTHING
    or      a
    ret
qu_end:
    ld      a, FE_KEPT
    or      a
    ret

    SECTION data                ; (the ROM's interrupts cover low memory now and then)
t_runs:     defb 0              ; for the tests: runs that have ended
t_asking:   defb 0              ; ... and that it waits: 1 = for Y or N, 2 = for a disk, 3 = R, S or A
error_no:   defb 0              ; the last error's number, for the message

    SECTION low_data
end_hand:   defb 0              ; 1 = END and SIDE are set by hand
side_hand:  defb 0
drive_tracks: defb 0, 0         ; A:, B:: 40, 80, 0 = not measured
written:    defb 0              ; something has been written to the target
finished:   defb 0              ; it went on to the last track
answer:     defb 0              ; 1 = yes, 2 = no, 3 = stop
format:     defb 0              ; the target's
grade:      defb 0              ; the track's number so far
rounds:     defb 0
skip_all:   defb 0              ; 1 = no more questions about errors
good:       defb '0'            ; for the cell of a track without errors: '-' = it is empty
place:      defw 0              ; side, track: the one at work, in the grid
there:      defw 0              ; the same on the disk in use. Differs if the files get new places
src:        defs MD_LEN
tgt:        defs MD_LEN

dir_tracks: defb 3, 2, 1, 1     ; 90, 200, 400, 800
names:      defb "90 KB", 0, 0, "200 KB", 0, "400 KB", 0, "800 KB", 0
hopeless:   defb FE_READY, FE_WPROT, FE_TIMEOUT, FE_SEEK, FE_ONESIDE, FE_STOPPED
HOPELESS    equ 6

run_keys:
    defb    KEY_BRYT
    defw    key_stop
    defb    KEY_C
    defw    key_colours
    defb    KEY_D
    defw    key_dark
    defb    255
    defw    0
ask_keys:
    defb    KEY_Y
    defw    key_yes
    defb    KEY_N
    defw    key_no
    defb    KEY_BRYT
    defw    key_break
    defb    KEY_C
    defw    key_colours
    defb    KEY_D
    defw    key_dark
    defb    255
    defw    0

choice_keys:
    defb    KEY_R
    defw    key_yes
    defb    KEY_S
    defw    key_no
    defb    KEY_A
    defw    key_all
    defb    KEY_BRYT
    defw    key_break
    defb    KEY_C
    defw    key_colours
    defb    KEY_D
    defw    key_dark
    defb    255
    defw    0

reasons:                        ; result, message; the last is for all others
    defb    FE_NOSEC
    defw    msg_blank
    defb    FE_UNKNOWN
    defw    msg_foreign
    defb    FE_ONESIDE
    defw    msg_one_head
    defb    FE_STOPPED
    defw    msg_stopped
    defb    FE_TIMEOUT
    defw    msg_no_answer
    defb    FE_SEEK
    defw    msg_no_answer
    defb    FE_KEPT
    defw    msg_kept
    defb    FE_FORTY
    defw    msg_forty
    defb    FE_SMALL
    defw    msg_small
    defb    FE_NODIR
    defw    msg_no_dir
    defb    FE_NOFIT
    defw    msg_no_fit
REASONS     equ 11
    defw    msg_unreadable
