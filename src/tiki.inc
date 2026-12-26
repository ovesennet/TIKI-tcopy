; TIKI-100 hardware and ROM variables.
PORT_KBD        equ $00
PORT_MODE       equ $0C
FDC_CMD         equ $10         ; read: status
FDC_TRACK       equ $11
FDC_SECTOR      equ $12
FDC_DATA        equ $13
PORT_PALETTE    equ $14
PORT_PSG_REG    equ $16
PORT_PSG_DATA   equ $17
PORT_SYSTEM     equ $1C         ; 6 motor, 4 single density, 3 video RAM, 1-0 drive

SYS_COPY        equ $FFC8       ; the ROM's copy of PORT_SYSTEM
ROM_FD_DRIVE    equ $FF65       ; the ROM's drive (1, 2), and its two tracks; FF = not known
ROM_FD_STEP     equ $FF6A       ; step rate, bits 1-0 of the command
ROM_FD_MOTOR    equ $FF6C       ; seconds until the ROM stops the motor; 0 = leaves it alone
