; T-COPY - disk/detect.asm: which drive, and which disk is in it.
; IX = medium with MD_DRIVE set. As in fdc.asm, the result is in A, 0 = OK.

    INCLUDE "tiki.inc"
    INCLUDE "disk/disk.inc"

    PUBLIC  fd_measure, fd_detect, fd_two_sides, fd_found, dir_kind
    EXTERN  fd_select, fd_home, fd_seek, seek_to, step_command, pos_ptr
    EXTERN  fd_read_id, fd_read_sector, fd_use_format, fd_id, fd_status

FAR             equ 48          ; past the last track of a 40-track drive
BEYOND_40       equ 44          ; a track only an 80-track disk has

    SECTION disk_code

; -----------------------------------------------------------------------------
; fd_measure: MD_DTRACKS = 40 or 80. Goes 48 tracks in and counts the steps back
; to track 0: a 40-track drive stops at 41 or so and comes back too soon.
; There must be a disk in the drive, formatted or not.
; -----------------------------------------------------------------------------
fd_measure:
    ld      (ix + MD_DTRACKS), 0
    call    fd_select
    ret     nz
    call    fd_home
    ret     nz
    ld      a, FAR
    call    seek_to
    ret     nz
    ld      c, 0
ms_back:
    push    bc
    ld      b, $68              ; STEP OUT, track register unchanged
    call    step_command
    pop     bc
    ret     nz
    inc     c
    ld      a, (fd_status)
    and     4
    jr      nz, ms_home
    ld      a, c
    cp      FAR + 8
    jr      c, ms_back
    call    pos_ptr
    ld      (hl), $FF
    ld      a, FE_SEEK
    or      a
    ret
ms_home:
    call    pos_ptr
    ld      (hl), 0
    ld      a, c
    cp      FAR - 1
    ld      a, 80
    jr      nc, ms_set
    ld      a, 40
ms_set:
    ld      (ix + MD_DTRACKS), a
    xor     a
    ret

; -----------------------------------------------------------------------------
; fd_detect: fills in the medium from the disk. HL = 512 bytes to work in.
; FE_NOSEC = not formatted, FE_UNKNOWN = another computer's format.
; fd_found = the format, 0-3 for 90, 200, 400, 800 KB.
; -----------------------------------------------------------------------------
fd_detect:
    ld      (dt_work), hl
    ld      (ix + MD_FLAGS), 0
    ld      (ix + MD_DSTEP), 0
    ld      (ix + MD_FM), 0
    ld      (ix + MD_SIZE), 2
    call    header_at_0
    jr      z, dt_double
    cp      FE_READY
    jp      z, dt_bad
    ld      (ix + MD_FM), $10
    call    header_at_0
    jp      nz, dt_bad
    ld      a, (fd_id + 3)
    or      a
    jp      nz, dt_unknown
    ld      (dt_format), a      ; 90 KB
    call    spacing
    jp      nz, dt_bad
    jp      dt_store
dt_double:
    ld      a, (fd_id + 3)
    cp      2
    jp      nz, dt_unknown
    call    spacing
    jp      nz, dt_bad
    ld      a, 1                ; 200 KB until the other side is seen
    ld      (dt_format), a
    ld      e, 1
    call    find_header
    jp      nz, dt_store
    ld      a, (fd_id + 1)      ; (a drive with one head finds side 0's here)
    dec     a
    jp      nz, dt_store
    ld      a, (fd_id + 3)
    cp      2
    jp      nz, dt_store
    ld      a, (dt_track)
    ld      hl, fd_id
    cp      (hl)
    jp      nz, dt_store
    ld      a, 2                ; 400 KB
    ld      (dt_format), a
    bit     0, (ix + MD_DSTEP)
    jr      nz, dt_sides
    ld      a, (ix + MD_DTRACKS)
    cp      40
    jr      z, dt_sides
    ld      a, BEYOND_40
    call    seek_to
    jp      nz, dt_bad
    ld      e, 0
    call    find_header
    jr      nz, dt_forty
    ld      a, (fd_id)
    cp      BEYOND_40
    jr      nz, dt_forty
    ld      a, 3                ; 800 KB
    ld      (dt_format), a
    jr      dt_store
dt_forty:                       ; the head may not have come that far
    call    fd_home
    jp      nz, dt_bad
dt_sides:
    ; Side 1 may have headers from an earlier format. The directory tells: a 400 KB
    ; disk has it on track 1, a 200 KB disk on track 2 with the system before it.
    ld      d, 1
    call    dir_at
    jr      nz, dt_store
    ld      a, b
    cp      2
    jr      z, dt_store
    ld      (dt_dir), a
    ld      d, 2
    call    dir_at
    jr      nz, dt_store
    ld      a, b
    or      a
    jr      z, dt_store
    cp      2
    jr      z, dt_old
    ld      a, (dt_dir)
    or      a
    jr      nz, dt_store
dt_old:
    ld      a, 1
    ld      (dt_format), a
    set     MF_OLD_SIDE, (ix + MD_FLAGS)
dt_store:
    ld      c, (ix + MD_DSTEP)
    push    bc
    ld      a, (dt_format)
    ld      (fd_found), a
    call    fd_use_format
    pop     bc
    ld      (ix + MD_DSTEP), c
    xor     a
    ret
dt_unknown:
    ld      a, FE_UNKNOWN
dt_bad:
    or      a
    ret

header_at_0:
    call    fd_select
    ret     nz
    call    fd_home
    ret     nz
    ld      e, 0
find_header:                    ; a good header on side E, in three tries
    ld      b, 3
fh_loop:
    push    bc
    call    fd_read_id
    pop     bc
    ret     z
    cp      FE_READY
    jr      z, fh_end
    djnz    fh_loop
fh_end:
    or      a
    ret

; The drive's track 2 is the disk's track 2, or its track 1 if this is a 40-track
; disk in an 80-track drive.
spacing:
    ld      a, 2
    call    seek_to
    ret     nz
    ld      e, 0
    call    find_header
    ret     nz
    ld      a, (fd_id)
    ld      (dt_track), a
    cp      2
    jr      z, sp_ok
    dec     a
    ld      a, FE_UNKNOWN
    jr      nz, fh_end
    ld      (ix + MD_DSTEP), 1
    ld      (ix + MD_DTRACKS), 80
sp_ok:
    xor     a
    ret

; Sector 1 of track D, side 0: B = its kind as a directory. NZ = not read.
dir_at:
    ld      e, 0
    push    de
    call    fd_seek
    pop     de
    ret     nz
    ld      b, 3
da_try:
    push    bc
    push    de
    ld      hl, (dt_work)
    ld      c, 1
    call    fd_read_sector
    pop     de
    pop     bc
    jr      z, da_read
    djnz    da_try
    or      a
    ret
da_read:
    ld      hl, (dt_work)
; dir_kind: the 512 bytes at HL: B = 0 not a directory, 1 empty, 2 with files.
dir_kind:
    ld      bc, 16 * 256 + 1    ; C = the answer so far
dk_entry:
    push    bc
    push    hl
    ld      a, (hl)
    cp      $E5
    jr      z, dk_free
    cp      $20                 ; user number
    jr      nc, dk_not
    ld      b, 11
dk_name:
    inc     hl
    ld      a, (hl)
    and     $7F
    cp      $20
    jr      c, dk_not
    djnz    dk_name
    pop     hl
    pop     bc
    ld      c, 2
    jr      dk_next
dk_free:
    pop     hl
    pop     bc
dk_next:
    ld      de, 32
    add     hl, de
    djnz    dk_entry
    ld      b, c
    xor     a
    ret
dk_not:
    pop     hl
    pop     bc
    ld      b, 0
    xor     a
    ret

; -----------------------------------------------------------------------------
; fd_two_sides: after track D of a double-sided disk is formatted on both sides:
; is side 0 still there? A drive with one head has written side 1 over it.
; -----------------------------------------------------------------------------
fd_two_sides:
    call    fd_seek
    ret     nz
    ld      e, 0
    call    find_header
    ret     nz
    ld      a, (fd_id + 1)
    or      a
    ret     z
    ld      a, FE_ONESIDE
    or      a
    ret

    SECTION disk_bss
fd_found:   defs 1
dt_work:    defs 2
dt_format:  defs 1
dt_track:   defs 1
dt_dir:     defs 1
