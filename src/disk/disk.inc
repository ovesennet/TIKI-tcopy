; The disk driver's records and codes. See fdc.asm.

; A medium: a drive, and the format of the disk in it. IX points to one.
MD_DRIVE        equ 0           ; 0 = A:, 1 = B:
MD_FM           equ 1           ; $10 = single density (bit 4 of PORT_SYSTEM), 0 = double
MD_SIZE         equ 2           ; size code: 0-3 = 128, 256, 512, 1024 bytes
MD_SECS         equ 3           ; sectors on a track
MD_TRACKS       equ 4           ; tracks on a side
MD_SIDES        equ 5           ; 1, 2
MD_ORDER        equ 6           ; 2: the sector numbers in the order they pass the head
MD_KB           equ 8           ; 2: 90, 200, 400, 800
MD_FORMAT_LEN   equ 10          ; bytes 1 to 9 come from a format
MD_DSTEP        equ 10          ; 1 = 40-track disk in an 80-track drive: two steps a track
MD_DTRACKS      equ 11          ; the drive: 40, 80, or 0 = not measured
MD_FLAGS        equ 12          ; what fd_detect found, MF_...
MD_LEN          equ 13

MF_OLD_SIDE     equ 0           ; bit: headers on side 1, but the directory is a 200 KB disk's

; Results of one operation, in A. 0 = OK.
FE_READY        equ 1           ; no disk, or the drive is not ready
FE_WPROT        equ 2           ; write protected
FE_NOSEC        equ 3           ; the sector was not found
FE_HDRCRC       equ 4           ; ... and there was a bad checksum in a header
FE_DATACRC      equ 5           ; bad checksum in the data
FE_LOST         equ 6           ; a byte came too late
FE_FAULT        equ 7           ; write fault
FE_VERIFY       equ 8           ; read back, but not what was written
FE_TIMEOUT      equ 9           ; the controller did not answer
FE_SEEK         equ 10          ; track 0 was not found
FE_UNKNOWN      equ 11          ; fd_detect: formatted, but not in one of the TIKI's formats
FE_ONESIDE      equ 12          ; fd_two_sides: the drive has one head
FE_STOPPED      equ 13          ; fd_hook asked for it
; ... and those that are not the driver's, but T-COPY's own
FE_KEPT         equ 14          ; the answer was not to erase the disk
FE_FORTY        equ 15          ; an 800 KB disk in a 40-track drive
FE_WRONG        equ 16          ; not the disk that was asked for
FE_HAS_DATA     equ 17          ; the target is not empty
FE_NOTHING      equ 18          ; nothing on the source can be read
FE_AGAIN        equ 19          ; with one drive: do the track again, when the disk is checked
FE_SMALL        equ 20          ; the target is to be smaller than the source
FE_NODIR        equ 21          ; the source has no directory that can be used
FE_NOFIT        equ 22          ; the new directory is too small

; What fd_grade makes of a track: the digits in the grid
GR_OK           equ 0
GR_MISSING      equ 1           ; some of the sectors are missing
GR_BLANK        equ 2           ; no sector headers: not formatted
GR_NODATA       equ 3           ; a header without data
GR_HDRCRC       equ 4
GR_HEADER       equ 5           ; headers of another track, side or size
GR_DATACRC      equ 6
GR_DRIVE        equ 7           ; the drive or the controller
GR_VERIFY       equ 8

MAX_SECS        equ 18
MAX_IDS         equ 24          ; headers fd_scan reads
