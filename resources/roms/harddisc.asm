; The hard disc card's ROM for MacApple2: $C700 to $C7FF. The card does the work (README.md has its registers).
; This is its way in, for starting, for ProDOS, and for programs that call it as a SmartPort.
;
; Written from published descriptions of those. Copyright (c) 2026 the MacApple2 authors. GPL 3.

command = $42                   ;ProDOS's: then the unit, buffer and block, as the card has them
list    = $42                   ;(borrowed)
loc0    = $00
card    = $C0F0
run     = card
order   = card+2
address = card+4
smart   = card+8
count   = card+9
discs   = card+11
sloop   = $FABA
basic   = $E000

        .org $C700
        lda #$20                ;$20, $00, $03 and $00: it can start, and it's a SmartPort
        ldx #$00
        ldy #$03
        ldy #$00
; Block 0 of the first, to $0800.
        lda discs
        beq none
        ldx #5
start1: lda first,x
        sta order,x
        dex
        bpl start1
        lda run
        bne none
        ldx $0800               ;(1, if there's something to start)
        dex
        bne none
        ldx #$70
        jmp $0801
; Nothing here. If the Monitor's looking for something to start, it can go on looking.
none:   lda loc0
        bne quit
        lda loc0+1
        cmp #$C7
        bne quit
        jmp sloop
quit:   jmp basic
first:  .byte 1,$70,$00,$08,$00,$00

; ProDOS comes here, and a SmartPort's callers three bytes on.
driver: jmp block
        cld
; What's wanted is after the JSR: the command, and where its list is.
        pla
        tay
        pla
        tax
        lda list
        pha
        lda list+1
        pha
        sty list
        stx list+1
        ldy #1
        lda (list),y
        sta order
        iny
        lda (list),y
        sta address
        iny
        lda (list),y
        sta address+1
        tya                     ;and go back past them
        clc
        adc list
        tay
        lda #0
        adc list+1
        tax
        pla
        sta list+1
        pla
        sta list
        txa
        pha
        tya
        pha
        lda smart
        jmp done
block:  ldx #5
block1: lda command,x
        sta order,x
        dex
        bpl block1
        lda run
done:   ldx count
        ldy count+1
        cmp #1                  ;the carry's set if it's an error
        rts

        .org $C7FB
        .byte 0                 ;nothing special
        .word 0                 ;how many blocks: ask
        .byte $9F               ;discs can be changed; two; format, write, read and status
        .byte <driver
