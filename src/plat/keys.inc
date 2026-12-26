; TIKI-100 keyboard matrix: key codes for kbd_test.
;
; Code = (column - 1) * 8 + bit, where column is Y1-Y12 in the order port $00
; returns them after a reset, and bit is the active-low bit in that column.
; The "keys" step of tools\mame-drive.lua lists the same matrix from MAME.

; --- Y1 ----------------------------------------------------------------------
KEY_CTRL        equ  0*8 + 0
KEY_SHIFT       equ  0*8 + 1
KEY_BRYT        equ  0*8 + 2    ; ESC on a PC keyboard
KEY_RETUR       equ  0*8 + 3
KEY_SPACE       equ  0*8 + 4    ; MELLOMROM
KEY_KP_SLASH    equ  0*8 + 5
KEY_SLETT       equ  0*8 + 6    ; delete
; --- Y2 ----------------------------------------------------------------------
KEY_GRAFIKK     equ  1*8 + 0
KEY_1           equ  1*8 + 1
KEY_ANGRE       equ  1*8 + 2
KEY_A           equ  1*8 + 3
KEY_LESS        equ  1*8 + 4    ; < >
KEY_Z           equ  1*8 + 5
KEY_Q           equ  1*8 + 6
KEY_LOCK        equ  1*8 + 7
; --- Y3 ----------------------------------------------------------------------
KEY_2           equ  2*8 + 0
KEY_W           equ  2*8 + 1
KEY_S           equ  2*8 + 2
KEY_X           equ  2*8 + 3
KEY_3           equ  2*8 + 4
KEY_E           equ  2*8 + 5
KEY_D           equ  2*8 + 6
KEY_C           equ  2*8 + 7
; --- Y4 ----------------------------------------------------------------------
KEY_4           equ  3*8 + 0
KEY_R           equ  3*8 + 1
KEY_F           equ  3*8 + 2
KEY_V           equ  3*8 + 3
KEY_5           equ  3*8 + 4
KEY_T           equ  3*8 + 5
KEY_G           equ  3*8 + 6
KEY_B           equ  3*8 + 7
; --- Y5 ----------------------------------------------------------------------
KEY_6           equ  4*8 + 0
KEY_Y           equ  4*8 + 1
KEY_H           equ  4*8 + 2
KEY_N           equ  4*8 + 3
KEY_7           equ  4*8 + 4
KEY_U           equ  4*8 + 5
KEY_J           equ  4*8 + 6
KEY_M           equ  4*8 + 7
; --- Y6 ----------------------------------------------------------------------
KEY_8           equ  5*8 + 0
KEY_I           equ  5*8 + 1
KEY_K           equ  5*8 + 2
KEY_COMMA       equ  5*8 + 3    ; , ;
KEY_9           equ  5*8 + 4
KEY_O           equ  5*8 + 5
KEY_L           equ  5*8 + 6
KEY_PERIOD      equ  5*8 + 7    ; . :
; --- Y7 ----------------------------------------------------------------------
KEY_0           equ  6*8 + 0
KEY_P           equ  6*8 + 1
KEY_OE          equ  6*8 + 2    ; ø Ø
KEY_MINUS       equ  6*8 + 3    ; - _
KEY_PLUS        equ  6*8 + 4    ; + ?
KEY_AA          equ  6*8 + 5    ; å Å
KEY_AE          equ  6*8 + 6    ; æ Æ
KEY_HJELP       equ  6*8 + 7
; --- Y8 ----------------------------------------------------------------------
KEY_AT          equ  7*8 + 0    ; @ `
KEY_CARET       equ  7*8 + 1    ; ^ |
KEY_APOS        equ  7*8 + 2    ; ' *
KEY_LEFT        equ  7*8 + 3
KEY_UTVID       equ  7*8 + 4
KEY_F1          equ  7*8 + 5
KEY_F4          equ  7*8 + 6
KEY_SIDEOPP     equ  7*8 + 7    ; page up
; --- Y9 ----------------------------------------------------------------------
KEY_F2          equ  8*8 + 0
KEY_F3          equ  8*8 + 1
KEY_F5          equ  8*8 + 2
KEY_F6          equ  8*8 + 3
KEY_UP          equ  8*8 + 4
KEY_SIDENED     equ  8*8 + 5    ; page down
KEY_VTAB        equ  8*8 + 6
KEY_DOWN        equ  8*8 + 7
; --- Y10 (keypad) ------------------------------------------------------------
KEY_KP_PLUS     equ  9*8 + 0
KEY_KP_MINUS    equ  9*8 + 1
KEY_KP_STAR     equ  9*8 + 2
KEY_KP_7        equ  9*8 + 3
KEY_KP_8        equ  9*8 + 4
KEY_KP_9        equ  9*8 + 5
KEY_KP_PERCENT  equ  9*8 + 6
KEY_KP_EQUALS   equ  9*8 + 7
; --- Y11 ---------------------------------------------------------------------
KEY_KP_4        equ 10*8 + 0
KEY_KP_5        equ 10*8 + 1
KEY_KP_6        equ 10*8 + 2
KEY_HTAB        equ 10*8 + 3    ; tab
KEY_KP_1        equ 10*8 + 4
KEY_KP_0        equ 10*8 + 5
KEY_KP_POINT    equ 10*8 + 6
; --- Y12 ---------------------------------------------------------------------
KEY_HJEM        equ 11*8 + 0    ; home
KEY_RIGHT       equ 11*8 + 1
KEY_KP_2        equ 11*8 + 2
KEY_KP_3        equ 11*8 + 3
KEY_KP_ENTER    equ 11*8 + 4

KBD_COLUMNS     equ 12
