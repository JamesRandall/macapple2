; A sine for each of 256 places round a circle, 1 to 255 with 128 in the middle. SINES fills in SINE, 256 bytes.
sines:
        ldx #1
        ldy #63
@each   lda quarter,x
        ora #$80
        sta sine,x              ; up,
        sta sine+64,y           ; down again (from the other end),
        lda #$80
        sec
        sbc quarter,x
        sta sine+128,x          ; and the same below the middle
        sta sine+192,y
        inx
        dey
        bne @each
        lda #$80 + 127
        sta sine+64
        lda #1
        sta sine+192
        lda #$80
        sta sine
        sta sine+128
        rts
quarter:
        .byte 0,3,6,9,12,16,19,22,25,28,31,34,37,40,43,46
        .byte 49,51,54,57,60,63,65,68,71,73,76,78,81,83,85,88
        .byte 90,92,94,96,98,100,102,104,106,107,109,111,112,113,115,116
        .byte 117,118,120,121,122,122,123,124,125,125,126,126,126,127,127,127
        .byte 127
