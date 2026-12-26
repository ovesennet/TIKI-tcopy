; T-COPY - boot/boot.asm: the boot sector of T-COPY's own disks. There is no TIKO on them.
;
; The ROM reads the first sector of the disk to BOOT_AT and runs it. This one reads
; TCOPY.COM, which is the first file on the disk and in one piece, and starts it. On a
; 90 KB disk a sector is 128 bytes, so it must not be longer. tools\make-disks.py puts in
; the values that differ between the sizes.

BOOT_AT         equ $FB00
TPA             equ $0100       ; where a program is loaded, and starts
COMMAND         equ $005D       ; its first parameter: none
ROM_BOOT        equ $F003       ; starts from the disk in A:
ROM_SELECT      equ $F01B       ; drive C, 0 = A:. NZ = error, also from those below
ROM_HOME        equ $F01E       ; to track 0
ROM_SEEK        equ $F021       ; to track C
ROM_READ        equ $F024       ; sector C (+ 128: side 1) to HL, in as many tries as it takes
ROM_CONIN       equ $F05D
ROM_CONOUT      equ $F060

    ORG     BOOT_AT
    ld      sp, TPA
    ld      c, 0
    call    ROM_SELECT
    call    z, ROM_HOME
    ld      hl, TPA
    ld      de, 0               ; D = track, E = sector and side of the file's first part
first       equ $ - 2
    ld      b, 0                ; sectors in the file
count       equ $ - 1
track:
    jr      nz, failed
    push    hl
    push    de
    push    bc
    ld      c, d
    call    ROM_SEEK
    pop     bc
    pop     de
    pop     hl
sector:
    jr      nz, failed
    push    hl
    push    de
    push    bc
    ld      c, e
    call    ROM_READ
    pop     bc
    pop     de
    pop     hl
    jr      nz, failed
    push    de
    ld      de, 0               ; bytes in a sector
size        equ $ - 2
    add     hl, de
    pop     de
    dec     b
    jr      z, start
    ld      a, e                ; the file's next one on the track
    add     a, 0
step        equ $ - 1
    ld      e, a
    and     $7F
    sub     0                   ; past the last?
last        equ $ - 1
    jr      z, sector_ok
    jr      c, sector_ok
    ld      c, a
    ld      a, e
    and     $80
    or      c
    ld      e, a
    dec     c                   ; back at the first: that was all of them
    jr      nz, sector_ok
    xor     0                   ; the other side, if there are two
sides       equ $ - 1
    ld      e, a
    jp      m, sector_ok
    inc     d
    xor     a
    jr      track
sector_ok:
    xor     a
    jr      sector
start:
    xor     a
    ld      (COMMAND), a
    jp      TPA
failed:
    ld      a, '?'
    call    ROM_CONOUT
    call    ROM_CONIN           ; a key tries again
    jp      ROM_BOOT
end:

    PUBLIC  first, count, size, step, last, sides, end
