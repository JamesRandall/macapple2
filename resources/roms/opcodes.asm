; What’s in the Monitor on a II+, and the other ROM on a IIe: what each opcode is, for LIST and the IIe’s assembler;
; reading hex; and the paddles.
;
; Copyright (c) 2026 the MacApple2 authors. GPL 3.

; RULES says it all, and the first that fits is the one. Each has some of an opcode’s bits, then which name is the
; first of a run of eight (the top three bits say how far along it is), and then two numbers: which bits it’s
; about, from MASKS, and how it’s written, from FORMS.
        .org at_decode
decode: sta opcode
        ldx #$FD
decod1: inx
        inx
        inx
        cpx #rulend-rules
        beq decbad
        lda rules+2,x
        lsr a
        lsr a
        lsr a
        lsr a
        tay
        lda masks,y
        and opcode
        cmp rules,x
        bne decod1
        lda opcode              ;three letters for each
        lsr a
        lsr a
        lsr a
        lsr a
        lsr a
        sta name
        asl a
        adc name
        adc rules+1,x
        sta name
        lda rules+2,x
        and #15
        bne decod3
        lda opcode              ;(0 is for the usual: the next three bits say)
        lsr a
        lsr a
        and #7
decod3: tax
        lda forms,x
decset: sta format
        and #3
        sta length
        rts
decbad: lda #nobody-names
        sta name
        lda #(saynone-texts)*4
        bne decset
        .org at_masks
masks:  .byte $FF,$DF,$FD,$1F,$03,$9F,$07,$F7,$97
        .if iie
        .byte $E7,$EF
        .endif
; Where it is in TEXTS, and how many bytes there are after the opcode.
        .org at_forms
forms:  .byte (sayinx-texts)*4+1,(sayabs-texts)*4+1,(sayimm-texts)*4+1,(sayabs-texts)*4+2  ;0 to 3: (,X), page zero, # and not
        .byte (sayiny-texts)*4+1,(saycx-texts)*4+1,(saycy-texts)*4+2,(saycx-texts)*4+2   ;4 to 7: the same with Y or X
        .byte (saynone-texts)*4,(saycy-texts)*4+1,(sayind-texts)*4+2,(sayrel-texts)*4+1 ;8 to 11: alone, page zero with Y, () and branches
        .if iie
        .byte (sayabs-texts)*4+1,(sayind-texts)*4+1,(sayinx-texts)*4+2   ;12 to 14: page zero, () in it, and (,X) that isn’t
        .endif
        .if iie
        .org at_names
        .include "names.asm"
        .endif                  ;(on a II+ they’re among BASIC, where there’s room)
        .org at_rules
rules:
        .if iie
        .byte $04,newer-names,$70                       ;TSB
        .byte $14,newer-names+3,$0C                     ;TRB
        .byte $1C,newer-names+3,$03
        .byte $1A,shifts-names+21,$08                   ;INC and DEC
        .byte $3A,shifts-names+15,$08
        .byte $24,odd-names+3,$90                     ;BIT
        .byte $89,odd-names-6,$02
        .byte $5A,newer-names+6,$18                  ;PHY, PLY, PHX and PLX
        .byte $DA,newer-names,$18
        .byte $64,newer-names-3,$A0                   ;STZ
        .byte $9C,newer-names-6,$03
        .byte $9E,newer-names-6,$07
        .byte $7C,odd-names,$0E                     ;JMP
        .byte $80,newer-names-3,$0B                  ;BRA
        .byte $12,sums-names,$3D
        .else
        .byte $89,nobody-names-12,$08             ;(there aren’t any of these)
        .byte $9C,nobody-names-12,$28
        .byte $80,nobody-names-12,$08
        .byte $24,odd-names+3,$70                     ;BIT
        .endif
        .byte $A2,shifts-names,$02                ;LDX and STX, which have Y where others have X
        .byte $96,shifts-names,$19
        .byte $BE,shifts-names,$06
        .byte $9A,odd-names-12,$18                      ;TXS and TSX
        .byte $20,others-names,$03                      ;JSR and JMP
        .byte $6C,odd-names,$0A
        .byte $4C,odd-names+3,$03
        .byte $01,sums-names,$40                        ;ORA and so on
        .byte $8A,moves-names-12,$58                    ;(alone)
        .byte $0A,shifts-names,$58
        .byte $06,shifts-names,$60
        .byte $10,jumps-names,$3B
        .byte $08,stacks-names,$38
        .byte $18,flags-names,$38
        .byte $00,others-names,$58                      ;BRK, RTI and RTS
        .byte $80,others-names,$52                      ;LDY and its like
        .byte $84,others-names,$80
        .byte $94,others-names,$10
        .byte $BC,others-names,$07
rulend:

; GETNUM: hex from the line at Y, to A2. X is nought if there wasn’t any. A’s the character after it, and Y the one
; after that.
        .org at_gethx
gethx:  ldx #0
        stx a2l
        stx a2h
getnu1:
        .if iie
        jsr upchar
        .else
        lda in,y
        .endif
        iny
        sec
        sbc #"0"|$80
        cmp #10
        bcc getnu2
        sbc #17                 ;from “0” to “A”
        cmp #6
        bcs getnux
        adc #10
getnu2: ldx #4
getnu3: asl a2l
        rol a2h
        dex
        bne getnu3
        ora a2l
        sta a2l
        inx                     ;(there’s been one)
        bne getnu1
getnux:
        .if iie
        dey
        jsr upchar
        iny
        rts
upchar: lda in,y                ;(small letters do as well)
        cmp #$E1
        bcc upchr1
        and #$DF
upchr1: rts
        .else
        lda in-1,y
        rts
        .endif

; Paddle X, to Y. 11 cycles for each.
        .org at_paddle
paddle:
        .if iie
        ldx savex
        .endif
        ldy #0
        lda ptrig
pread1: dey                     ;(down from 256, which is 255 when it’s turned over, as far as it goes)
        beq pread2
        lda paddl0,x
        bmi pread1
pread2: tya
        eor #$FF
        tay
        rts
