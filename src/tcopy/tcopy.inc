; T-COPY: memory, and what the parts share.
PROG            equ $8000       ; the program: video RAM covers all below while drawing
STACK_TOP       equ $FAE0       ; the free part after the ROM's own code, from F9E9
FREE_END        equ $E000       ; the ROM's console. What was below it, TIKO, is overwritten
BOOT_AT         equ $FB00       ; free until the ROM reads a boot sector there
MASKS           equ $FAE0       ; 2 bytes for each track in memory, at most 160
SLOTS           equ $FC20       ; 1 for each slot, at most SLOTS_MOST
SLOTS_MOST      equ 112
LIST_AT         equ $FC90       ; the driver's list, to FEF8. The interrupt vectors are at FF00
UPRIGHT         equ LIST_AT     ; 44. It is made anew for each track that is formatted, so what is only
CELL_BOX        equ UPRIGHT + 44 ; 36   needed while a text or a cell is drawn can be there too
TEXT_LINE       equ CELL_BOX + 36 ; 32
HOLD            equ LIST_AT     ; 512. A sector on its way to or from video RAM can too
PAGE            equ $7E00       ; one sector to work in; with one drive full of E5

; Places for 512 bytes that are hidden in video RAM (see hide in video.asm). In SLOTS they are
; 224-255: that is where the ROM's part is, so no slot in main memory has such a high byte.
HIDE_AT         equ FREE_END / 256
HIDE_MOST       equ 32

ROM_BOOT        equ $F003       ; starts from the disk in A:
ROM_CONST       equ $F006       ; NZ = there is a key
ROM_CONIN       equ $F05D       ; A = key, the other registers are kept
ROM_CONOUT      equ $F060       ; writes A, all are kept
ROM_CONRESET    equ $F03C       ; the console's own mode and scroll, screen cleared
ROM_FONT_PTR    equ $F04B
MODE_COPY       equ $F04D       ; the ROM's copy of PORT_MODE
BLINK_HOOK      equ $F057       ; the ROM's cursor blink, called from its timer
ROM_TICKS       equ $FF8C       ; 2: counted by the ROM's timer
ROM_SECONDS     equ $FF92       ; 1: the same

LEFT            equ 4           ; bytes to the left of the layout, as in tools\screen.py
BUFFER          equ $6000       ; a track
TRACK_BYTES     equ 10 * 512
; When the files get new places, on a bigger disk. The new directory lies in the last slots:
; it is on the third track, which is read before those are in use.
NEW_DIR         equ $CE00
NEW_DIR_LEN     equ 4096
MAP             equ $DE00       ; 512 bytes: see files_big

M_COPY          equ 0           ; modes
M_USED          equ 1
M_FORMAT        equ 2
M_CHECK         equ 3
F_MODE          equ 0           ; fields
F_START         equ 1
F_END           equ 2
F_SIDE          equ 3
F_VERIFY        equ 4
F_TARGET        equ 5

TRACKS          equ 80          ; most on a side
GRID_Y          equ 116         ; the first line of the grids
GRID_X0         equ 36          ; byte of the upper side's first cell
GRID_X1         equ 80          ; ... and the lower's
LIST_Y          equ 109         ; the list of errors and the pages: the first line
HELP_AT         equ 240         ; list_at, when help is shown: + the page
HELP_PAGES      equ 4
FORMAT_AT       equ 254         ; ... the FORMAT command
INFO_AT         equ 255         ; ... and disk info
DISK_VARS       equ $0008       ; the driver's variables, 235 bytes: free, since there is no TIKO
