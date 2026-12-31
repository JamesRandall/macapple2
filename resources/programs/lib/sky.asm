; A sky, and shapes to put in front of it, for hi-res. The program has BANDS, STEEP and COLOURS for how the sky
; goes, BLOBS and WIDTHS for the shapes, and its working places: ROW, BACK, LINE, COLUMN and the rest. What's
; drawn goes in the clean copy, SKY pages further on, too.
;
; A colour's bit 0 is for its even dots, 1 for its odd ones, and 7 for which four it's from: $00 black, $01 violet,
; $02 green, $03 white, $80 black, $81 blue, $82 orange and $83 white.

SKY     = $40

; The sky goes from one colour to another and then the next, by how many of each four by four lot of dots are
; the second one.
dusk:
        lda #0
        sta line
@line   ldx #0
@band   inx                     ; which two colours is it between?
        lda line
        cmp bands,x
        bcs @band
        sec
        sbc bands-1,x
        sta level
        lda colours-1,x
        sta first
        lda colours,x
        sta second
        ldy steep-1,x           ; how far between them: 0 to 15
        beq @flat
@halve  lsr level
        dey
        bne @halve
@flat   ldy line
        lda rowlo,y
        sta row
        sta back
        lda rowhi,y
        sta row+1
        ora #SKY
        sta back+1
        lda line
        and #3
        asl a
        asl a
        sta part                ; which row of the four
        ldy #0
        ldx #0
@byte   stx column
        lda #0
        sta temp
        lda #7                  ; a dot at a time: each colour's two of them, lit or not
        sta count
        sty from
@dot    txa
        lsr a
        and #3
        ora part
        tay
        lda level
        cmp dither,y
        lda first
        bcc @use
        lda second
@use    sta from+1
        txa
        lsr a
        bcc @even
        lsr from+1
@even   lsr from+1
        ror temp                ; in at the top, so the first ends up lowest
        inx
        cpx #28
        bne @on
        ldx #0
@on     dec count
        bne @dot
        lda second
        and #$80
        asl a
        ror temp
        ldy from
        lda temp
        sta (row),y
        sta (back),y
        iny
        cpy #40
        bne @byte
        inc line
        lda line
        cmp #192
        beq @done
        jmp @line
@done   rts

; Something as wide each way as WIDTHS says, from BLOBS,X: where its middle and its top are, which width it starts
; at (or $80 and a width, for the same all the way down), how many lines, and its colour. X is left at the next.
blob:
        ldy #0
@get    lda blobs,x
        sta middle,y
        inx
        iny
        cpy #5
        bne @get
        stx aimx
@line   ldy top
        lda rowlo,y
        sta row
        sta back
        lda rowhi,y
        sta row+1
        ora #SKY
        sta back+1
        lda width
        and #$7F
        ldy width
        bmi @same
        inc width
        lda widths,y
@same   sta count
        lda middle
        sec
        sbc count
        tax
        asl count
@dot    ldy bits,x
        lda onebit,y
        and #$7F
        sta temp
        eor #$7F
        ldy bytes,x
        and (row),y
        sta (row),y             ; the dot's out
        txa                     ; (12 in, so it's odd if X is)
        lsr a
        lda light
        bcc @even
        lsr a
@even   lsr a                   ; is it one that's lit?
        lda light
        and #$80
        bcc @dark
        ora temp
@dark   sta temp
        lda (row),y
        and #$7F
        ora temp                ; (the top bit's the whole byte's)
        sta (row),y
        sta (back),y
        inx
        dec count
        bne @dot
        inc top
        dec lines
        bne @line
        ldx aimx
        rts


; From the clean copy to the second screen, or to whichever starts at page A.
copies:
        lda #$40
copyto:
        sta row+1
        lda #$60
        sta from+1
        ldx #$20
        ldy #0
        sty from
        sty row
@copy   lda (from),y
        sta (row),y
        iny
        bne @copy
        inc from+1
        inc row+1
        dex
        bne @copy
        rts


; Fills in BYTES and BITS: which byte, and which dot in it, each place across is. They start 12 dots in.
places:
        ldx #0
        ldy #1
        lda #5
        sta temp
@place  tya
        sta bytes,x
        lda temp
        sta bits,x
        inc temp
        lda temp
        cmp #7
        bne @next
        lda #0
        sta temp
        iny
@next   inx
        bne @place
        rts

dither: .byte 1,9,3,11,13,5,15,7,4,12,2,10,16,8,14,6
onebit: .byte $81,$82,$84,$88,$90,$A0,$C0
