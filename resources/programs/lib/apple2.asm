; What the included programs all want: where things are, and the lines of the hi-res screen.

KBD     = $C000                 ; the last key, with the top bit set until STROBE's touched
STROBE  = $C010
SPEAKER = $C030
GRAPHICS = $C050
TEXTON  = $C051
FULL    = $C052
PAGE1   = $C054
PAGE2   = $C055
HIRES   = $C057
BUTTON0 = $C061
BUTTON1 = $C062

SETTEXT = $FB39
HOME    = $FC58
PREAD   = $FB1E
BASIC   = $E003

ESC     = $9B
LEFTKEY = $88
RIGHTKEY = $95

; Fills in ROWLO and ROWHI, 192 bytes each, for the screen at $2000. Uses X, Y and A.
rows:
        ldx #0
@row    txa
        and #$C0
        lsr a
        sta rowlo,x
        lsr a
        lsr a
        ora rowlo,x             ; 40 for each third of the screen
        sta rowlo,x
        txa
        and #$08
        beq @even
        lda #$80
@even   ora rowlo,x
        sta rowlo,x
        txa
        and #$30
        lsr a
        lsr a
        lsr a
        lsr a
        sta rowhi,x
        txa
        and #$07
        asl a
        asl a
        ora rowhi,x
        ora #$20
        sta rowhi,x
        inx
        cpx #192
        bne @row
        rts

; Back to BASIC, from anywhere.
leave:
        sta STROBE
        lda PAGE1
        jsr SETTEXT
        jsr HOME
        jmp BASIC
