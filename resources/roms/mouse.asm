; The mouse card's ROM for MacApple2: $C200 to $C2FF. The card does the work (README.md has its registers); this is
; its way in. Programs find it by five bytes, and its routines by the table at $C212, which are as they're published.
;
; It's not for BASIC's PR#2 and IN#2, which only do what they do without it.
;
; Copyright (c) 2026 the MacApple2 authors. GPL 3.

kswh    = $39
does    = $C0A0
with    = $C0A1

        .org $C200
        jmp basic
        .byte 0,0,$38,0,$18,0,0,0,$01,$20
        .byte <pascal,<pascal,<pascal,<pascal,0
        .byte <set,<serve,<read,<clear,<pos,<clamp,<home,<init

set:    ldy #0
        beq go
serve:  ldy #1
        bne go
read:   ldy #2
        bne go
clear:  ldy #3
        bne go
pos:    ldy #4
        bne go
clamp:  ldy #5
        bne go
home:   ldy #6
        bne go
init:   ldy #7
go:     sta with
        sty does
        pha
        lda does                ;the top bit's for the carry
        asl a
        pla
        rts
pascal: ldx #3                  ;there's nothing to read or write
        sec
        rts
; A character, to print or to get.
basic:  pha
        lda kswh
        cmp #$C2
        beq key
        pla
        jmp $FDF0
key:    pla
        jmp $FD1B
        .org $C2FB
        .byte $D6
        .org $C2FF
        .byte 0
