; T-COPY - disk/fdc.asm: the floppy driver, for the FD1767/FD1797.
;
; The ROM's own driver cannot format, does not tell what went wrong, and can
; wait for ever. This one shares nothing with it but the port copy in SYS_COPY.
;
; Unless noted, IX = medium (disk.inc), D = track, E = side, the result is in A
; with the flags set from it (Z = OK), and BC, DE, HL are changed.
; Interrupts are off while data moves: a byte comes every 32 us. The ROM's clock and
; keyboard stand still then, so fd_lost gets the time, and fd_hook is called for each
; sector.

    INCLUDE "tiki.inc"
    INCLUDE "disk/disk.inc"

    PUBLIC  fd_init, fd_exit, fd_select, fd_stop, fd_forget, fd_protected
    PUBLIC  fd_seek, fd_home, fd_read_id, fd_read_sector
    PUBLIC  fd_read_track, fd_write_track, fd_verify_track, fd_format_track
    PUBLIC  seek_to, step_command, pos_ptr
    PUBLIC  fd_scan, fd_grade, fd_use_format, fd_formats, fd_fill_missing
    PUBLIC  fd_hook, fd_lost, fd_tick, fd_where
    PUBLIC  fd_status, fd_id, fd_ids, fd_id_count, fd_errors, fd_tries, fd_pos

    SECTION disk_code

; -----------------------------------------------------------------------------
; fd_init: take over from the ROM. fd_exit: give back.
; -----------------------------------------------------------------------------
fd_init:
    xor     a
    ld      (ROM_FD_MOTOR), a   ; the ROM's timer leaves the motor alone from now on
    ld      (fd_settle), a
    ld      (fd_halt), a
    ld      (sr_ms), a
    ld      h, a
    ld      l, a
    ld      (fd_lost), hl
    ld      a, 10
    ld      (fd_tries), a
    ld      a, 8
    ld      (fd_tick), a
    ld      hl, no_hook
    ld      (fd_hook), hl
fd_forget:                      ; the heads may be anywhere
    ld      hl, $FFFF
    ld      (fd_pos), hl
    ret
no_hook:
    xor     a
    ret

fd_exit:
    call    fd_stop
    ld      hl, $FFFF           ; the ROM must select and home again
    ld      (ROM_FD_DRIVE), hl
    ld      (ROM_FD_DRIVE + 1), hl
    ret

fd_stop:                        ; motor off, no drive
    di
    ld      a, (SYS_COPY)
    and     $BC
    ld      (SYS_COPY), a
    out     (PORT_SYSTEM), a
    ei
    ret

; -----------------------------------------------------------------------------
; fd_select: the medium's drive and density, with the motor at speed.
; -----------------------------------------------------------------------------
fd_select:
    xor     a
    ld      (ROM_FD_MOTOR), a
    ld      a, (ix + MD_DRIVE)
    inc     a                   ; 0, 1 -> select bits 1, 2
    or      (ix + MD_FM)
    or      $40
    ld      b, a
    di
    ld      a, (SYS_COPY)
    ld      c, a
    and     $AC
    or      b
    ld      (SYS_COPY), a
    out     (PORT_SYSTEM), a
    ei
    xor     c
    and     $43
    jr      z, sel_check        ; the same drive, and it runs
    ld      b, a                ; what changed
    push    bc
    ld      a, 4
    ld      (fd_settle), a
    ld      b, 100              ; at most a second until it is ready
sel_wait:
    call    fd_idle
    and     $80
    jr      z, sel_ready
    call    wait_10ms
    djnz    sel_wait
    pop     bc
    jr      sel_check
sel_ready:
    pop     bc
    bit     6, b
    jr      z, sel_check
    ld      b, 40               ; just started: up to speed, also in a drive that always
sel_speed:                      ; says it is ready
    call    wait_10ms
    djnz    sel_speed
sel_check:
    call    fd_idle
    and     $80
    ret     z
    ld      a, FE_READY
    or      a
    ret

; Z = the disk may be written to. The drive must be selected.
fd_protected:
    call    fd_idle
    and     $40
    ret     z
    ld      a, FE_WPROT
    or      a
    ret

; Stop any command and get the drive's status (type I) in A.
fd_idle:
    ld      a, $D0
    call    command
    in      a, (FDC_CMD)
    ret

command:                        ; the status is good about 50 us later
    out     (FDC_CMD), a
    push    bc
    ld      b, 16
cm_wait:
    djnz    cm_wait
    pop     bc
    ret

wait_10ms:
    push    bc
    ld      bc, 1330
wt_loop:
    dec     bc
    ld      a, b
    or      c
    jr      nz, wt_loop
    pop     bc
    ret

; Wait for the controller, at most 3 seconds. Status in fd_status and A; carry
; = it never finished, and was stopped.
wait_done:
    push    bc
    ld      bc, 0
    ld      a, 3
wd_outer:
    push    af
wd_loop:
    in      a, (FDC_CMD)
    rra
    jr      nc, wd_done
    ex      (sp), hl
    ex      (sp), hl
    dec     bc
    ld      a, b
    or      c
    jr      nz, wd_loop
    pop     af
    dec     a
    jr      nz, wd_outer
    pop     bc
    ld      a, $D0
    call    command
    ld      (fd_status), a
    scf
    ret
wd_done:
    pop     af
    pop     bc
    in      a, (FDC_CMD)
    ld      (fd_status), a
    or      a
    ret

; -----------------------------------------------------------------------------
; Moving the head. fd_seek: to track D of the disk, which is every second one of
; the drive's if MD_DSTEP is set. The controller's track register is then D.
; -----------------------------------------------------------------------------
fd_seek:
    push    de
    ld      a, d
    bit     0, (ix + MD_DSTEP)
    jr      z, sk_go
    add     a, a
sk_go:
    call    seek_to
    pop     de
    push    af
    ld      a, d
    out     (FDC_TRACK), a
    pop     af
    or      a
    ret

seek_to:                        ; A = the drive's own track
    ld      c, a
    call    pos_ptr
    ld      a, (hl)
    inc     a
    jr      nz, st_known
    push    bc
    call    fd_home
    pop     bc
    ret     nz
    call    pos_ptr
st_known:
    ld      a, (hl)
    cp      c
    jr      z, st_there
    out     (FDC_TRACK), a
    ld      a, c
    out     (FDC_DATA), a
    ld      (hl), c
    ld      b, $18              ; SEEK, no verify: the disk may count differently
    call    step_command
    ret     nz
st_there:
    xor     a
    ret

fd_home:
    ld      b, $08              ; RESTORE
    call    step_command
    ret     nz
    ld      a, (fd_status)
    and     4                   ; on track 0?
    ld      a, FE_SEEK
    jr      z, hm_lost
    call    pos_ptr
    ld      (hl), 0
    xor     a
    out     (FDC_TRACK), a
    ret
hm_lost:
    or      a
    ret

step_command:                   ; B = command
    ld      a, 4                ; let the head settle before the next sector
    ld      (fd_settle), a
    ld      a, (ROM_FD_STEP)
    and     3
    or      b
    call    command
    call    wait_done
    ld      a, FE_TIMEOUT
    jr      c, sc_bad
    ld      a, (fd_status)
    and     $80
    ret     z
    ld      a, FE_READY
sc_bad:
    push    af
    call    pos_ptr
    ld      (hl), $FF
    pop     af
    or      a
    ret

pos_ptr:                        ; HL = where the drive's head is
    ld      hl, fd_pos
    ld      a, (ix + MD_DRIVE)
    or      a
    ret     z
    inc     hl
    ret

; -----------------------------------------------------------------------------
; fd_read_id: the next sector header that passes on side E, to fd_id: track,
; side, sector, size code, checksum. Gives up after half a second.
; -----------------------------------------------------------------------------
fd_read_id:
    ld      hl, fd_id
fd_read_id_to:
    call    last_sector
    ld      a, 1
    ld      (xf_rounds), a
    ld      a, e
    add     a, a
    or      $C0                 ; READ ADDRESS
    call    settle
    ld      b, 6
    push    de
    ld      de, 22000           ; 22 us each
    di
    call    command
    call    move_in
    ld      bc, 22000           ; (the sector's data passes now: there is time)
    ld      de, 0
    call    account
    call    ask_hook
    ei
    pop     de
    ld      a, (xf_kind)
    call    result
    jr      z, ri_check
    cp      FE_DATACRC
    jr      z, ri_check
    cp      FE_TIMEOUT          ; no header came
    jr      nz, ri_done
    ld      a, FE_NOSEC
ri_done:
    or      a
    ret
ri_check:                       ; The checksum is worked out here. MAME's status bit is
    push    de                  ; still set from an earlier sector.
    dec     hl                  ; HL = past the six bytes
    dec     hl
    dec     hl
    dec     hl
    dec     hl
    dec     hl
    ld      de, $B230           ; the sum of the mark: A1 A1 A1 FE in double density,
    ld      a, (ix + MD_FM)
    or      a
    jr      z, ri_sum
    ld      de, $EF21           ; FE in single
ri_sum:
    ld      b, 6
ri_byte:
    ld      a, (hl)
    inc     hl
    xor     d
    ld      d, a
    ld      c, 8
ri_bit:
    sla     e
    rl      d
    jr      nc, ri_zero
    ld      a, d
    xor     $10
    ld      d, a
    ld      a, e
    xor     $21
    ld      e, a
ri_zero:
    dec     c
    jr      nz, ri_bit
    djnz    ri_byte
    ld      a, d                ; with its own checksum, the sum is 0
    or      e
    pop     de
    ret     z
    ld      a, FE_DATACRC
    or      a
    ret

settle:                         ; add the head's settling time to command A, once
    push    hl
    ld      hl, fd_settle
    or      (hl)
    ld      (hl), 0
    pop     hl
    ret

; -----------------------------------------------------------------------------
; One sector: C = its number, HL = data (moved past it). The head is in place.
; -----------------------------------------------------------------------------
fd_read_sector:
    ld      a, $88
    ld      iy, move_in
    jr      sector
write_sector:
    ld      a, $A8
    ld      iy, move_out
    jr      sector
verify_sector:                  ; compares with the data at HL
    ld      a, $88
    ld      iy, move_compare
sector:
    push    de
    ld      b, a
    ld      a, e
    add     a, a                ; bit 1: side
    or      b
    call    settle
    ld      e, a
    ld      a, c
    out     (FDC_SECTOR), a
    ld      a, (ix + MD_SIZE)   ; 128 = one round of 128; else rounds of 256
    ld      bc, $8001
    or      a
    jr      z, sr_go
    ld      b, 0
    dec     a
    jr      z, sr_go
sr_double:
    rl      c
    dec     a
    jr      nz, sr_double
sr_go:
    ld      a, c
    ld      (xf_rounds), a
    ld      a, e
    di
    call    command
    push    bc                  ; The next header may come right after the last data, but
    call    last_sector         ; from there to the first byte it is at least 1 ms, also
                                ; for a write: time to do the last one's accounts.
    call    ask_hook
    ld      a, 17               ; ms: this, and 512 bytes, or 128 in single density
    bit     4, (ix + MD_FM)
    jr      z, sr_ready
    ld      a, 9
sr_ready:
    ld      (sr_ms), a
    pop     bc
    ld      de, 0               ; at most 1.5 s for the first byte; the controller
    call    jump_iy             ; gives up a missing sector after 5 turns, 1 s
    ei
    pop     de
    ld      a, (xf_kind)
    jp      result

last_sector:                    ; the account of the last sector, if it is not made
    ld      a, (sr_ms)
    or      a
    ret     z
    push    de
    ld      e, a
    xor     a
    ld      (sr_ms), a
    ld      d, a
    ld      b, a
    ld      c, a
    call    account
    pop     de
    ret

; The time of a transfer: BC = the patience it began with, DE = ms that the data took.
; Keeps HL.
account:
    push    hl
    ld      h, b
    ld      l, c
    ld      bc, (xf_wait)
    or      a
    sbc     hl, bc              ; rounds of 23 us, or 26 with the TIKI's wait states:
    ld      bc, 20              ; 40 to a ms
    add     hl, bc
    ld      bc, 40 * 32         ; in steps of 32 ms first: after a long wait there must
ac_32:                          ; still be time before the next sector's first byte
    or      a
    sbc     hl, bc
    jr      c, ac_rest
    ld      a, e
    add     a, 32
    ld      e, a
    jr      nc, ac_32
    inc     d
    jr      ac_32
ac_rest:
    add     hl, bc
    ld      bc, -40 & $FFFF
ac_ms:
    add     hl, bc
    jr      nc, ac_add
    inc     de
    jr      ac_ms
ac_add:
    call    lost
    pop     hl
    ret

ask_hook:                       ; keeps HL
    push    hl
    ld      hl, (fd_hook)
    call    jump_hl
    pop     hl
    ret     z
    ld      (fd_halt), a
    ret
jump_hl:
    jp      (hl)

lost:                           ; DE ms, but one tick has waited until now
    ld      a, (fd_tick)
    ld      c, a
    ld      b, 0
    ex      de, hl
    or      a
    sbc     hl, bc
    ret     c
    ld      bc, (fd_lost)
    add     hl, bc
    ld      (fd_lost), hl
    ret
jump_iy:
    jp      (iy)

; The three loops. DE = patience for the first byte, B = bytes in a round
; (0 = 256), xf_rounds = rounds. A byte must be taken within 128 cycles, and the
; first one comes without warning, so it is moved before anything else is done.
FIRST_BYTE MACRO here
    LOCAL   loop
loop:
    in      a, (FDC_CMD)
    rra
    rra
    jr      c, here
    in      a, (FDC_CMD)
    rra
    rra
    jr      c, here
    add     a, a                ; busy?
    jp      nc, early
    dec     de
    ld      a, d
    or      e
    jr      nz, loop
    jp      nothing
ENDM

move_in:
    ld      c, FDC_DATA
    xor     a
    ld      (xf_kind), a
    FIRST_BYTE mi_first
mi_first:
    ini
    ld      (xf_wait), de
    ld      a, (xf_rounds)
    ld      d, a
    jr      mi_loop
mi_last:                        ; it has finished; the last byte of a header may still
    rra                         ; be there
    jr      nc, short
    jr      mi_byte
mi_loop:
    in      a, (FDC_CMD)
    rra
    jr      nc, mi_last
    rra
    jr      nc, mi_loop
mi_byte:
    ini
    jr      nz, mi_loop
    dec     d
    jr      nz, mi_loop
    ret

move_out:
    ld      c, FDC_DATA
    ld      a, 1
    ld      (xf_kind), a
    FIRST_BYTE mo_first
mo_first:
    outi
    ld      (xf_wait), de
    ld      a, (xf_rounds)
    ld      d, a
mo_loop:
    in      a, (FDC_CMD)
    rra
    jr      nc, short
    rra
    jr      nc, mo_loop
    outi
    jr      nz, mo_loop
    dec     d
    jr      nz, mo_loop
    ret

nothing:                        ; no turns, or no headers: stop it
    ld      a, $D0
    call    command
    ld      (xf_wait), de
    ld      a, 8
    jr      note
early:
    ld      (xf_wait), de
short:
    ld      a, 4
note:
    ld      hl, xf_kind
    or      (hl)
    ld      (hl), a
    ret

move_compare:                   ; E collects the differences
    xor     a
    ld      (xf_kind), a
    FIRST_BYTE mc_first
mc_first:
    in      a, (FDC_DATA)
    xor     (hl)
    ld      (xf_wait), de
    ld      e, a
    ld      a, (xf_rounds)
    ld      d, a
    inc     hl
    dec     b
mc_loop:
    in      a, (FDC_CMD)
    rra
    jr      nc, short
    rra
    jr      nc, mc_loop
    in      a, (FDC_DATA)
    xor     (hl)
    or      e
    ld      e, a
    inc     hl
    djnz    mc_loop
    dec     d
    jr      nz, mc_loop
    ld      a, e
    or      a
    ret     z
    ld      a, 2
    ld      (xf_kind), a
    ret

; What came of it. A, from xf_kind: bit 0 = write, 1 = read and different, 2 = it
; stopped before all was moved, 3 = nothing came, and it was stopped.
result:
    ld      c, a
    call    wait_done
    ld      a, FE_TIMEOUT
    jr      c, rs_done
    ld      a, (fd_status)
    ld      b, a
    and     $80
    ld      a, FE_READY
    jr      nz, rs_done
    bit     4, b                ; not found
    jr      z, rs_found
    ld      a, FE_NOSEC
    bit     3, b
    jr      z, rs_done
    ld      a, FE_HDRCRC
    jr      rs_done
rs_found:
    bit     2, b
    ld      a, FE_LOST
    jr      nz, rs_done
    bit     0, c                ; (a write has no data checksum to be wrong. In MAME the
    jr      nz, rs_write        ; bit can still be set from an earlier read)
    bit     3, b
    ld      a, FE_DATACRC
    jr      nz, rs_done
rs_write:
    bit     6, b
    ld      a, FE_WPROT
    jr      nz, rs_done
    bit     0, c
    jr      z, rs_read
    bit     5, b
    ld      a, FE_FAULT
    jr      nz, rs_done
rs_read:
    bit     3, c
    ld      a, FE_TIMEOUT
    jr      nz, rs_done
    bit     2, c                ; a sector shorter than it should be
    ld      a, FE_NOSEC
    jr      nz, rs_done
    bit     1, c
    ld      a, FE_VERIFY
    jr      nz, rs_done
    xor     a
rs_done:
    or      a
    ret

; -----------------------------------------------------------------------------
; Whole tracks: HL = data, sector 1 first, or HL = 0: fd_where has each one's address, and
; those with 0 as the high byte are left out. The sectors are taken in the order they pass
; the head, about one turn a track, and those that failed are tried again, up to fd_tries
; times in all, fewer if they are missing. fd_errors gets a result for each sector, and A the
; worst (the last that is not OK).
; -----------------------------------------------------------------------------
fd_read_track:
    ld      bc, fd_read_sector
    jr      track
fd_write_track:
    ld      bc, write_sector
    jr      track
fd_verify_track:
    ld      bc, verify_sector
track:
    ld      (tr_op), bc
    ld      (tr_place), de
    ld      a, h
    or      a
    jr      z, tr_seek
    ld      bc, 128             ; the sectors are one after the other
    ld      a, (ix + MD_SIZE)
    or      a
    jr      z, tr_table
tr_size:
    sla     c
    rl      b
    dec     a
    jr      nz, tr_size
tr_table:
    ex      de, hl
    ld      hl, fd_where
    ld      a, (ix + MD_SECS)
tr_where:
    ld      (hl), e
    inc     hl
    ld      (hl), d
    inc     hl
    ex      de, hl
    add     hl, bc
    ex      de, hl
    dec     a
    jr      nz, tr_where
    ld      de, (tr_place)
tr_seek:
    call    fd_seek
    ret     nz
    ld      hl, fd_errors       ; all that have an address are still to be done
    ld      de, fd_where + 1
    ld      b, MAX_SECS
tr_clear:
    ld      a, (de)
    or      a
    jr      z, tr_done
    ld      a, $FF
tr_done:
    ld      (hl), a
    inc     hl
    inc     de
    inc     de
    djnz    tr_clear
    ld      a, (fd_tries)
tr_round:
    ld      (tr_left), a
    call    all_sectors
    ret     z
    call    hopeless
    jr      z, tr_end
    ld      a, (tr_left)
    dec     a
    jr      z, tr_failed
    ld      b, a
    and     3                   ; now and then, come back to the track from another
    jr      nz, tr_again
    push    bc
    call    nudge
    pop     bc
    jr      nz, tr_end
tr_again:
    ld      a, b
    jr      tr_round
tr_failed:
    ld      a, (tr_worst)
tr_end:
    or      a
    ret

all_sectors:                    ; those that are not done, from the next that passes
    xor     a
    ld      (tr_worst), a
    ld      de, (tr_place)
    call    fd_read_id          ; which one is there now?
    ld      l, (ix + MD_ORDER)
    ld      h, (ix + MD_ORDER + 1)
    ld      b, (ix + MD_SECS)
    ld      c, b                ; C = how many are left before the list starts over
    jr      nz, as_loop
    push    hl
    ld      a, (fd_id + 2)
as_find:
    cp      (hl)
    inc     hl
    jr      z, as_found
    dec     c
    jr      nz, as_find
as_first:                       ; not in the list, or the last: from the start
    pop     hl
    ld      c, b
    jr      as_loop
as_found:
    dec     c
    jr      z, as_first
    pop     af
as_loop:
    push    bc
    push    hl
    ld      c, (hl)
    ld      b, 0
    ld      hl, fd_errors - 1
    add     hl, bc
    ld      a, (hl)
    or      a
    jr      z, as_next
    push    hl
    call    sector_data
    ld      de, (tr_place)
    ld      iy, (tr_op)
    call    jump_iy
    pop     hl
    ld      (hl), a
    jr      z, as_next
    ld      (tr_worst), a
    call    hopeless
    jr      z, as_stop
    cp      FE_NOSEC            ; a second each: not so many tries
    jr      nz, as_next
    ld      a, (tr_left)
    sub     2
    jr      z, as_least
    jr      nc, as_left
as_least:
    ld      a, 1
as_left:
    ld      (tr_left), a
    ld      de, (tr_place)      ; no headers at all? Then the other sectors are not
    call    fd_read_id          ; there either
    jr      z, as_next
    cp      FE_DATACRC          ; (one with a bad checksum is also one)
    jr      z, as_next
    ld      a, FE_NOSEC
as_stop:
    pop     hl
    pop     bc
    or      a
    ret
as_next:
    ld      a, (fd_halt)
    or      a
    ld      a, FE_STOPPED
    jr      nz, as_stop
    pop     hl
    inc     hl
    pop     bc
    dec     c
    jr      nz, as_more
    ld      l, (ix + MD_ORDER)
    ld      h, (ix + MD_ORDER + 1)
as_more:
    djnz    as_loop
    ld      a, (tr_worst)
    or      a
    ret

hopeless:                       ; Z = trying again will not help with A
    cp      FE_READY
    ret     z
    cp      FE_WPROT
    ret     z
    cp      FE_STOPPED
    ret     z
    cp      FE_TIMEOUT
    ret

; fd_fill_missing: after fd_read_track: E5 in the sectors that were not read. One with a
; bad checksum is left as it came.
fd_fill_missing:
    ld      b, (ix + MD_SECS)
    ld      c, 1
fm_loop:
    push    bc
    ld      b, 0
    ld      hl, fd_errors - 1
    add     hl, bc
    ld      a, (hl)
    or      a
    jr      z, fm_next
    cp      FE_DATACRC
    jr      z, fm_next
    ld      b, 0
    call    sector_data
    push    hl
    ld      hl, 128
    ld      a, (ix + MD_SIZE)
    or      a
    jr      z, fm_fill
fm_size:
    add     hl, hl
    dec     a
    jr      nz, fm_size
fm_fill:
    dec     hl
    ld      b, h
    ld      c, l
    pop     hl
    ld      (hl), $E5
    ld      d, h
    ld      e, l
    inc     de
    ldir
fm_next:
    pop     bc
    inc     c
    djnz    fm_loop
    ret

sector_data:                    ; HL = the data of sector C, with B = 0. There is little time
    ld      hl, fd_where - 2
    add     hl, bc
    add     hl, bc
    ld      a, (hl)
    inc     hl
    ld      h, (hl)
    ld      l, a
    ret

nudge:                          ; away and back, over track 0 every second time
    ld      a, (tr_left)
    and     4
    call    z, fd_home
    ld      de, (tr_place)
    ld      a, d
    inc     d
    or      a
    jr      z, ng_away
    dec     d
    dec     d
ng_away:
    call    fd_seek
    ret     nz
    ld      de, (tr_place)
    jp      fd_seek

; -----------------------------------------------------------------------------
; fd_format_track: writes track D, side E anew, with E5 in all sectors.
; The track is a list of runs (count, byte), made first. The stack pointer
; reads the list, since the shortest runs leave no time for anything slower.
; -----------------------------------------------------------------------------
fd_format_track:
    ld      (tr_place), de
    call    fd_seek
    ret     nz
    call    make_list
    ld      a, (tr_place)       ; side
    add     a, a
    or      $F0                 ; WRITE TRACK
    call    settle
    di
    ld      (ft_sp), sp
    ld      sp, fd_list
    ld      c, FDC_DATA
    out     (FDC_CMD), a        ; (the stack cannot be used: no command)
    ld      b, 16
ft_wait:
    djnz    ft_wait
    ld      hl, 0
    pop     de                  ; the first run
    ld      b, e
ft_first:                       ; the controller asks for one byte at once, and for the
    in      a, (FDC_CMD)        ; next when the index hole comes
    rra
    jr      nc, ft_end
    inc     hl                  ; (it lets the head settle first)
    rra
    jr      nc, ft_first
    out     (c), d
    dec     b
ft_hole:                        ; HL = rounds of 15 us, or 17 with the wait states
    in      a, (FDC_CMD)
    rra
    jr      nc, ft_end
    rra
    jr      c, ft_begin
    inc     hl
    bit     7, h
    jr      z, ft_hole
    jr      ft_never            ; no hole in half a second: the disk does not turn
ft_begin:
    out     (c), d
    dec     b
ft_loop:
    in      a, (FDC_CMD)
    rra
    jr      nc, ft_end          ; the index hole: done
    rra
    jr      nc, ft_loop
    out     (c), d
    djnz    ft_loop
ft_run:
    pop     de                  ; E = count, D = byte
    ld      b, e
    inc     e
    jp      nz, ft_loop         ; count FF ends the list: more than a turn and no hole
ft_never:
    ld      a, $D0
    out     (FDC_CMD), a
    ld      sp, (ft_sp)
    ei
    call    fd_idle
    ld      a, FE_TIMEOUT
    or      a
    ret
ft_end:
    ld      sp, (ft_sp)
    ei
    ld      l, h                ; 4 ms for each 256 rounds, and the turn itself
    ld      h, 0
    add     hl, hl
    add     hl, hl
    ld      de, 200
    add     hl, de
    ex      de, hl
    call    lost
    ld      a, 1
    jp      result

make_list:
    ld      hl, fd_list
    ld      a, (ix + MD_FM)
    or      a
    ld      de, head_mfm
    jr      z, ml_head
    ld      de, head_fm
ml_head:
    call    copy_runs
    ld      c, (ix + MD_ORDER)
    ld      b, (ix + MD_ORDER + 1)
    ld      a, (ix + MD_SECS)
ml_sector:
    push    af
    ld      a, (ix + MD_FM)
    or      a
    ld      de, id_mfm
    jr      z, ml_id
    ld      de, id_fm
ml_id:
    call    copy_runs
    ld      a, (tr_place + 1)
    call    one_byte
    ld      a, (tr_place)
    call    one_byte
    ld      a, (bc)
    inc     bc
    call    one_byte
    ld      a, (ix + MD_SIZE)
    call    one_byte
    ld      a, (ix + MD_FM)
    or      a
    ld      de, data_mfm
    jr      z, ml_data
    ld      de, data_fm
ml_data:
    call    copy_runs
    push    bc                  ; the data
    ld      a, (ix + MD_SIZE)
    ld      bc, $80E5           ; 128
    ld      d, 1
    or      a
    jr      z, ml_fill
    ld      b, 0                ; or rounds of 256
ml_rounds:
    dec     a
    jr      z, ml_fill
    sla     d
    jr      ml_rounds
ml_fill:
    ld      (hl), b
    inc     hl
    ld      (hl), c
    inc     hl
    dec     d
    jr      nz, ml_fill
    pop     bc
    ld      a, (ix + MD_FM)
    or      a
    ld      de, end_mfm
    jr      z, ml_end
    ld      de, end_fm
ml_end:
    call    copy_runs
    pop     af
    dec     a
    jr      nz, ml_sector
    ld      a, (ix + MD_FM)
    or      a
    ld      de, tail_mfm
    jr      z, copy_runs
    ld      de, tail_fm
copy_runs:                      ; pairs from DE to HL; a byte FE as the count ends them
    ld      a, (de)
    cp      $FE
    ret     z
    ld      (hl), a
    inc     hl
    inc     de
    ld      a, (de)
    ld      (hl), a
    inc     hl
    inc     de
    jr      copy_runs
one_byte:
    ld      (hl), 1
    inc     hl
    ld      (hl), a
    inc     hl
    ret

; The controller writes F5 as a sync mark, F7 as the checksum, and FE and FB as
; the marks of a header and of data. A turn is 6250 bytes in double density:
; this is 6072 + the tail, so the drive may be 2.8 % fast. 3042 of 3125 in single.
head_mfm:   defb 32, $4E, $FE
id_mfm:     defb 12, 0, 3, $F5, 1, $FE, $FE
data_mfm:   defb 1, $F7, 22, $4E, 12, 0, 3, $F5, 1, $FB, $FE
end_mfm:    defb 1, $F7, 30, $4E, $FE
tail_mfm:   defb 0, $4E, 0, $4E, 0, $4E, 0, $4E, $FF, $FF, $FE
head_fm:    defb 18, $FF, $FE
id_fm:      defb 6, 0, 1, $FE, $FE
data_fm:    defb 1, $F7, 11, $FF, 6, 0, 1, $FB, $FE
end_fm:     defb 1, $F7, 7, $FF, $FE
tail_fm:    defb 0, $FF, 0, $FF, $FF, $FF, $FE

; -----------------------------------------------------------------------------
; fd_scan: the headers on track D, side E, to fd_ids, as they pass: about two
; turns of them. fd_id_count = how many. The head is moved there.
; -----------------------------------------------------------------------------
fd_scan:
    push    de
    xor     a
    ld      (fd_id_count), a
    call    fd_seek
    pop     de
    ret     nz
    ld      hl, fd_ids
    ld      b, MAX_IDS
sn_loop:
    push    bc
    push    hl
    call    fd_read_id_to
    pop     hl
    pop     bc
    jr      z, sn_good
    cp      FE_DATACRC          ; a bad checksum: note it as an impossible size
    jr      z, sn_bad
    cp      FE_NOSEC
    jr      z, sn_none
    cp      FE_HDRCRC
    ret     nz
sn_none:
    xor     a                   ; no more headers
    ret
sn_bad:
    push    hl
    inc     hl
    inc     hl
    inc     hl
    ld      (hl), $FF
    pop     hl
sn_good:
    push    de
    ld      de, 6
    add     hl, de
    pop     de
    ld      a, (fd_id_count)
    inc     a
    ld      (fd_id_count), a
    djnz    sn_loop
    xor     a
    ret

; -----------------------------------------------------------------------------
; fd_grade: after a track operation on D, E that gave A: the digit for the grid,
; GR_... It looks at the headers when that can tell more.
; -----------------------------------------------------------------------------
fd_grade:
    or      a
    ret     z
    ld      c, GR_VERIFY
    cp      FE_VERIFY
    jr      z, gr_done
    ld      c, GR_DATACRC
    cp      FE_DATACRC
    jr      z, gr_done
    ld      c, GR_HDRCRC
    cp      FE_HDRCRC
    jr      z, gr_headers
    ld      c, GR_MISSING
    cp      FE_NOSEC
    jr      z, gr_headers
gr_drive:
    ld      c, GR_DRIVE
    jr      gr_done
gr_headers:
    push    bc
    push    de
    call    fd_scan
    pop     de
    pop     bc
    jr      nz, gr_drive
    ld      a, (fd_id_count)
    or      a
    jr      nz, gr_look
    ld      c, GR_BLANK
    jr      gr_done
gr_look:
    ld      b, a                ; is a header for a sector that failed there after all?
    ld      hl, fd_ids
gr_loop:
    push    bc
    push    hl
    call    one_id
    pop     hl
    pop     bc
    cp      GR_MISSING
    jr      z, gr_next
    ld      c, a
gr_next:
    push    de
    ld      de, 6
    add     hl, de
    pop     de
    djnz    gr_loop
gr_done:
    ld      a, c
    or      a
    ret

one_id:                         ; the header at HL: A = its grade, GR_MISSING = nothing wrong
    ld      a, (hl)
    cp      d
    jr      nz, oi_other
    inc     hl
    ld      a, (hl)
    cp      e
    jr      nz, oi_other
    inc     hl
    ld      c, (hl)
    inc     hl
    ld      a, (hl)
    inc     a
    ld      a, GR_HDRCRC
    ret     z
    ld      a, (hl)
    cp      (ix + MD_SIZE)
    jr      nz, oi_other
    ld      a, c
    dec     a
    cp      (ix + MD_SECS)
    jr      nc, oi_other
    ld      c, a
    ld      b, 0
    ld      hl, fd_errors
    add     hl, bc
    ld      a, (hl)
    cp      FE_NOSEC
    jr      z, oi_nodata
    cp      FE_HDRCRC           ; (the controller may say so when the data is missing)
    ld      a, GR_MISSING
    ret     nz
oi_nodata:
    ld      a, GR_NODATA
    ret
oi_other:
    ld      a, GR_HEADER
    ret

; -----------------------------------------------------------------------------
; fd_use_format: A = 0-3 for 90, 200, 400, 800 KB: puts it in the medium. Tracks
; are two steps apart if the format has 40 and the drive 80.
; -----------------------------------------------------------------------------
fd_use_format:
    ld      hl, fd_formats
    ld      bc, MD_FORMAT_LEN - 1
    or      a
uf_find:
    jr      z, uf_copy
    add     hl, bc
    dec     a
    jr      uf_find
uf_copy:
    push    ix
    pop     de
    inc     de
    ldir
    ld      (ix + MD_DSTEP), 0
    ld      a, (ix + MD_DTRACKS)
    cp      80
    ret     nz
    ld      a, (ix + MD_TRACKS)
    cp      80
    ret     z
    ld      (ix + MD_DSTEP), 1
    ret

    SECTION disk_data
; As a medium from MD_FM on.
fd_formats:
    defb    $10, 0, 18, 40, 1
    defw    order_fm, 90
    defb    0, 2, 10, 40, 1
    defw    order_mfm, 200
    defb    0, 2, 10, 40, 2
    defw    order_mfm, 400
    defb    0, 2, 10, 80, 2
    defw    order_mfm, 800
order_mfm:  defb 1, 6, 2, 7, 3, 8, 4, 9, 5, 10
order_fm:   defb 1, 10, 6, 15, 11, 2, 16, 7, 3, 12, 8, 17, 13, 4, 18, 9, 5, 14

    SECTION disk_bss
fd_pos:     defs 2              ; the drive's own track of A: and B:, FF = not known
fd_settle:  defs 1              ; 4 = the head has just moved
fd_hook:    defs 2              ; called for each sector, with interrupts off: NZ = stop.
                                ; It has 1000 cycles, and may change A, BC, DE, HL
fd_halt:    defs 1              ; it has said stop
fd_lost:    defs 2              ; ms that the ROM's clock has missed
fd_tick:    defs 1              ; ms in one of its ticks
fd_status:  defs 1              ; the controller's last status
fd_tries:   defs 1
fd_where:   defs 2 * MAX_SECS   ; where each sector is, sector 1 first
fd_id:      defs 6
fd_id_count: defs 1
fd_ids:     defs 6 * MAX_IDS
fd_errors:  defs MAX_SECS       ; a result for each sector, sector 1 first
xf_rounds:  defs 1
xf_kind:    defs 1
sr_ms:      defs 1              ; ms of the last sector that is not accounted for
xf_wait:    defs 2              ; what was left of the patience
tr_op:      defs 2
tr_place:   defs 2              ; side, track
tr_left:    defs 1
tr_worst:   defs 1
ft_sp:      defs 2
    SECTION disk_list           ; apart, so that a program can have it somewhere else
fd_list:    defs 2 * (4 + MAX_SECS * 16 + 8)
