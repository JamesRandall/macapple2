; The Disk II card's ROM for MacApple2: $C600 to $C6FF. It reads the start of a disc and goes to it.
;
; Written from published descriptions: the controller's switches, how a sector's laid out on a 16-sector disc, the
; bytes that mark a card that starts, and what's agreed with the program that's started. That's this:
;   - Track 0's sector 0 goes to $0800, and as many after it as the byte at $0800 says, less one. Then $0801 is
;     gone to, with the slot times 16 in X and at $2B, and the next sector and page in $3D and $27.
;   - $C65C reads more: sector $3D of track $41 (the arm's not moved) to the page at $26, and on as above. DOS and
;     ProDOS start themselves with it.
; Nothing else is promised. It uses $3C, and $0300 to $03BF. It only knows about slot 6. It hasn't been compared
; with Apple’s.
;
; Copyright (c) 2026 the MacApple2 authors. GPL 3.

buffer  = $26
slot    = $2B
part    = $3C
bits    = $3C
sector  = $3D
track   = $41
pairs   = $0300                 ;each sector byte's two bottom bits, three bytes' to one
field   = $0300                 ;(and first, 1 to 3: the sector, track and volume it's come to)
values  = $0356-$96             ;what each byte on the disc is worth, 0 to 63
wait    = $FCA8
q6      = $C0EC
onoff   = $C0E0                 ;a pair for each magnet: off, and on

        .org $C600
        ldy #$20                ;$20, $00, $03 and $3C here are how a Monitor knows it can start
        ldx #$00
        ldy #$03
        stx $3C
        stx buffer
        stx sector
        lda #$08
        sta buffer+1
        jsr first
        bit $C0E9               ;and round it goes
; The arm, out to its stop, wherever it was: each magnet's on for a moment, from the third to track 0's, twenty times.
        ldx #20
round:  ldy #8
magnet: lda onoff-1,y
        lda #75
        jsr wait
        lda onoff-2,y
        dey
        dey
        bne magnet
        dex
        bne round
; VALUES, from the top down. A bit of USED is on for each byte that's used. TRACK counts them, and ends at 0. (Y is.)
        lda #64
        sta track
        ldx #13
eight:  lda used,x
        sec                     ;(comes out last, to say that's all eight)
        rol a
        sta bits
one:    dey
        bcc skip
        dec track
        lda track
        sta values,y
skip:   asl bits
        bne one
        dex
        bpl eight
        bmi read
; $90 to $97, and so on, from the bottom bit up.
used:   .byte $C0,$EC,$C0,$F8,$FC,$FE,$00,$E8,$C8,$FE,$E0,$FE,$FC,$FE
        .org $C65C
read:   jsr mark
        cmp #$96
        bne read
        ldy #3
halves: jsr byte                ;odd bits, then even ones
        sec
        rol a
        sta part
        jsr byte
        and part
        sta field,y
        dey
        bne halves
        lda field+1
        cmp sector
        bne read
        lda field+2
        cmp track
        bne read
        jsr mark
        cmp #$AD
        bne read
; Each byte's been mixed with the one before it. The pairs come first.
        lda #0
        tay
get1:   ldx q6
        bpl get1
        eor values,x
        sta pairs,y
        iny
        cpy #86
        bne get1
        ldy #0
get2:   ldx q6
        bpl get2
        eor values,x
        sta (buffer),y
        iny
        bne get2
get3:   ldx q6                  ;and what they should all come to
        bpl get3
        eor values,x
        bne read
join1:  ldx #0
join2:  lda (buffer),y
        lsr pairs,x
        rol a
        lsr pairs,x
        rol a
        sta (buffer),y
        iny
        beq joined
        inx
        cpx #86
        bne join2
        beq join1
joined: inc buffer+1
        inc sector
        lda sector
        cmp $0800
        bcc read
        ldx #$60
        stx slot
        jmp $0801
; The byte after the next $D5 and $AA.
mark:   jsr byte
mark1:  cmp #$D5
        bne mark
        jsr byte
        cmp #$AA
        bne mark1
byte:   lda q6
        bpl byte
        rts
first:  bit $C0EE               ;reading
        bit $C0EA               ;drive 1
        rts
        .org $C6FF
        .byte 0                 ;(ProDOS: this is a Disk II)
