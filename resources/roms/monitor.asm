; The Monitor for MacApple2: $F800 to $FFFF, for the II+ and (with iie = 1) for the IIe.
;
; It’s written from published descriptions of the interface: where each entry point is, what it’s given, what it
; gives back and what it may change, page zero, the vectors in page 3, and the commands. A first version came out
; too close to Apple’s, so this one was designed again from those descriptions. It hasn’t been compared with
; Apple’s ROM.
;
; Each .org with a number is a place programs were told to call. Blocks at at_something can go anywhere: place.py
; fits them into the gaps. How it hangs together:
;   - The screen’s rows come from a table, ROWS, a byte each.
;   - SWEEP is all the clearing and scrolling: each line from one so far below it, or blank if there’s none.
;   - ACT does the control characters and what comes after ESC, from one list.
;   - SAY prints from TEXTS, in which a small number is a byte of page zero to show in hex: registers, addresses,
;     what VERIFY finds and instructions are all printed by it.
;
; Copyright (c) 2026 the MacApple2 authors. GPL 3.

loc0    = $00
loc1    = $01
basl    = $28
bash    = $29
bas2l   = $2A
bas2h   = $2B
name    = $2C                   ;where an instruction’s name is in NAMES
opcode  = $2D
mask    = $2E
format  = $2E                   ;where what its operand looks like is in TEXTS, times 4, and its length
hex1    = $2E                   ;two for SAY to show
length  = $2F                   ;how long it is, less one
hex2    = $2F
far     = $2F                   ;the end of a lo-res line
mode    = $31
ysav    = $34
ysav1   = $35
shift   = $35                   ;how far down SWEEP looks
cswl    = $36
kswl    = $38
pcl     = $3A
pch     = $3B
a1h     = $3D
a2h     = $3F
a3l     = $40
a3h     = $41
a4l     = $42
a4h     = $43
acc     = $45
xreg    = $46
yreg    = $47
status  = $48
spnt    = $49
rndl    = $4E
rndh    = $4F
in      = $0200
brkv    = $03F0
usradr  = $03F8
nmiv    = $03FB
irqloc  = $03FE
mslot   = $07F8
tapeout = $C020
spkr    = $C030
tapein  = $C060
pb0     = $C061
paddl0  = $C064
ptrig   = $C070
intcxoff = $C006
intcxon = $C007
rdcxrom = $C015
rdalt   = $C01E
basic   = $E000
basic2  = $E003
fwmode  = $04FB                 ;what the 80 column firmware’s up to: bit 7 says it isn’t

; ----- Lo-res -----
; PLOT: a block at column Y, line A.
        .org $F800
plot_:  jsr half
        jmp plot1
; The row of blocks that line A’s in, and which half of them it is.
        .org at_half
half:   lsr a
        jsr gbascalc            ;(which leaves the carry)
        lda #$0F
        bcc half1
        lda #$F0
half1:  sta mask
        rts
; PLOT1: another in the same row. A hole’s made for it, and the colour put in.
        .org $F80E
plot1:  jmp plot2
        .org at_plot2
plot2:  lda mask
        eor #$FF
        and (gbasl),y
        sta (gbasl),y
        lda color
        and mask
        ora (gbasl),y
        sta (gbasl),y
        rts
; HLINE: from column Y to H2, on line A. The near end first, and then from the far end back to it.
        .org $F819
        jmp hlin1
        .org at_hlin1
hlin1:  jsr plot_
        sty far
        ldy h2
hlin2:  cpy far
        bcc hlinx
        jsr plot1
        dey
        bpl hlin2
hlinx:  rts
; VLINE: from line A to V2, at column Y, from the bottom up. (If V2’s above A, only A.)
        .org $F828
        jmp vlin1
        .org at_vlin1
vlin1:  sta far
        cmp v2
        bcs vlin2
        lda v2
vlin2:  pha
        jsr plot_
        pla
        cmp far
        beq vlinx
        sbc #1
        bcs vlin2
vlinx:  rts
; CLRSCR and CLRTOP: all of it black, and all but the four lines of text.
        .org $F832
        lda #23
        bne clr1
        .org $F836
clrtop: lda #19
clr1:
        .if iie
        tay
        lda #doclrscr
        jmp video
        .else
        jmp clr2
        .org at_clr2
clr2:   pha
        jsr gbascalc
        ldy #39
        lda #0
        sta color
clr3:   sta (gbasl),y
        dey
        bpl clr3
        pla
        sec
        sbc #1
        bpl clr2
        rts
        .endif
; GBASCALC: where row A of the 24 starts.
        .org $F847
gbascalc_: jsr rowof
        sta gbasl
        lda bas2h
        sta gbasl+1
        rts
; NXTCOL and SETCOL: the colour’s in both halves of COLOR.
        .org $F85F
        lda color
        clc
        adc #3
        .org $F864
        jmp setco1
        .org at_setco1
setco1: and #15
        sta color
        ora #$10                ;(comes out at the top when it’s gone four places)
setco2: asl a
        bcc setco2
        ora color
        sta color
        rts
; SCRN: the colour at column Y, line A.
        .org $F871
        jsr half
        and (gbasl),y
        bcc scrnx
        lsr a
        lsr a
        lsr a
        lsr a
scrnx:  rts

; Where the rows start, for text and lo-res. A row starts at a multiple of 8, so there’s room at the bottom of the
; low byte for the high one, which is 4 to 7. (The last eight aren’t on the screen but in the holes in it: shapes
; go there off the top and bottom.)
        .org at_rowof
rowof:  and #31                 ;to A and BAS2H, by way of BAS2L. X, Y and the carry are left alone
        sty bas2l
        tay
        lda rows,y
        ldy bas2l
        sta bas2l
        and #7
        sta bas2h
        eor bas2l
        rts
        .org at_rows
rows:   .byte $04,$84,$05,$85,$06,$86,$07,$87
        .byte $2C,$AC,$2D,$AD,$2E,$AE,$2F,$AF
        .byte $54,$D4,$55,$D5,$56,$D6,$57,$D7
        .byte $7C,$FC,$7D,$FD,$7E,$FE,$7F,$FF

; ----- Disassembling -----
; INSDS1: the address, and what’s there.  INSDS2: what opcode A is, to FORMAT and LENGTH.
        .org $F882
insds1: ldx #saypc-texts
        jsr say
        ldy #0
        lda (pcl),y
        jmp insds2
        .org $F88E
insds2:
        .if iie
        tay
        lda #dodecode
        jmp video
        .else
        jmp decode
        .endif
        .org $F8D0
        .if !iie
        jmp instdsp
        .org at_instdsp
        .endif
instdsp: jsr insds1
        ldy #0                  ;four columns: its bytes, and room for the ones it hasn’t got
instd1: ldx #3
        cpy length
        beq instd2
        bcs instd3
instd2: lda (pcl),y
        jsr prbyte
        ldx #1
instd3: jsr prbl2
        iny
        cpy #4
        bcc instd1
        .if iie
        jmp showop
        .org at_showop
showop:
        .endif
        ldy name
        ldx #3
instd4:
        .if iie
        lda #doletter
        jsr video
        .else
        lda names,y
        .endif
        jsr cout_
        iny
        dex
        bne instd4
        jsr prblnk
        lda format
        lsr a
        lsr a
        tax
        jmp say
; SAY: prints from X in TEXTS until a nought. With the top bit set it’s a character; below $10 it’s an operand, or
; where a branch goes, which ends it; and the rest are places in page zero, to show in hex.
        .org at_say
say:    lda texts,x
        beq sayx
        bpl say2
        jsr cout_
say1:   inx
        bne say
sayx:   rts
say2:   cmp #saybra
        beq say4
        bcc say3
        tay
        lda 0,y
        jsr prbyte
        jmp say1
say3:   ldy length              ;the high byte first
say3a:  lda (pcl),y
        jsr prbyte
        dey
        bne say3a
        beq say1
say4:   ldy #1
        lda (pcl),y
        sec
        jsr pcadj3              ;(it’s from the next instruction, one further on)
        clc
        adc #1
        bcc say5
        iny
say5:   tax
        jmp prntyx
        .org at_texts
sayop   = 1
saybra  = 2
texts:
; What operands look like. (These have to be in the first 64, for how FORMS has them.)
sayimm: .byte "#"|$80
sayabs: .byte "$"|$80,sayop
saynone: .byte 0
saycx:  .byte "$"|$80,sayop,","|$80,"X"|$80,0
saycy:  .byte "$"|$80,sayop,","|$80,"Y"|$80,0
sayind: .byte "("|$80,"$"|$80,sayop,")"|$80,0
sayinx: .byte "("|$80,"$"|$80,sayop,","|$80,"X"|$80,")"|$80,0
sayiny: .byte "("|$80,"$"|$80,sayop,")"|$80,","|$80,"Y"|$80,0
sayrel: .byte "$"|$80,saybra,0
; And the rest.
saypc:  .byte $8D,pch,pcl
        .asc "-   "
        .byte 0
sayvfy: .byte hex2,$A0,"("|$80,hex1,")"|$80,0
saysum: .byte $8D,"="|$80,hex1,0
sayreg: .asc "A="
        .byte acc
        .asc " X="
        .byte xreg
        .asc " Y="
        .byte yreg
        .asc " P="
        .byte status
        .asc " S="
        .byte spnt,0
sayerr: .asc "ERR"
        .byte $87,0
sayname:
        .if iie
        .asc "MacApple //e"
        .else
        .asc "MACAPPLE ]["
        .endif
sayend: .byte 0
        .if !iie
        .include "opcodes.asm"
        .endif

; PRNTYX, PRNTAX, PRNTX: registers in hex.  PRBLNK, PRBL2: three spaces, or X.
        .org $F940
prntyx: tya
prntax: jsr prbyte
        .org $F944
        txa
        jmp prbyte
        .org $F948
prblnk: ldx #3
        .org $F94A
prbl2:  jsr space
        dex
        bne prbl2
        rts
        .org at_space
space:  lda #" "|$80
        jmp cout_
; PCADJ: the address after this instruction, to A and Y.  PCADJ3: PC + A + the carry, where A’s -128 to 127. That’s
; done by adding 128 to it and then taking it off again.
        .org $F953
pcadj:  sec
        lda length
        .org $F956
pcadj3: ldy pch
        eor #$80
        adc pcl
        bcc pcadj5
        iny
pcadj5: eor #$80
        bpl pcadj6
        dey
pcadj6: rts
        .if iie
        .org at_nextpc
nextpc: jsr pcadj
        sta pcl
        sty pch
        rts
        .endif

; ----- Interrupts, BRK and RESET -----
        .org $FA40
        .if iie
        jmp irq2e
        .else
        jmp irq
        .endif
        .org $FA4C
        jmp break
        .org at_break
        .if !iie
irq:    sta acc                 ;(whoever has $3FE finds A here)
        pla
        pha
        and #$10
        bne break
        jmp (irqloc)
        .endif
break:  pla
        sta status
        stx xreg
        sty yreg
        pla
        sta pcl
        pla
        sta pch
        tsx                     ;(as it was before)
        stx spnt
        cld
        jmp (brkv)
        .org $FA59
oldbrk: jsr insds1
        jsr rgdsp1
        jmp mon
        .org $FA62
reset:  cld
        .if iie
        ldx #14                 ;everything it can switch, back as it was
reset2: sta $C000,x
        dex
        dex
        bpl reset2
        stx fwmode
        inx
        inx
        stx escing
        .endif
        jsr iniall
        sta kbdstrb
        jsr bell
        .if iie
        lda pb0                 ;(Open Apple starts it afresh)
        bmi pwrup
        .endif
        lda softev+1            ;does it know where to go?
        eor pwredup
        cmp #$A5
        bne pwrup
        lda softev+1
        eor #>basic
        ora softev
        bne reswrm
tobasic: lda #<basic2           ;(BASIC’s not been in yet: next time it’ll have been)
        sta softev
        jmp basic
reswrm: jmp (softev)
        .org $FAA6
pwrup:  jsr appleii
        ldx #5
vecst1: lda vectab-1,x
        sta brkv-1,x
        dex
        bne vecst1
        jmp boot
        .org at_vectab
vectab: .word oldbrk,basic
        .byte (>basic)^$A5
; Looks for a disc to start from, from slot 7 down: $20, $00 and $03 are at 1, 3 and 5 of its ROM. A card that can’t
; start comes back to SLOOP, for the next.
        .org $FABA
        jmp sloop
        .org at_boot
boot:   lda #0
        sta loc0
        lda #$C8
        sta loc1
sloop:  dec loc1
        ldx loc1
        cpx #$C0
        beq nodisc
        ldy #1
        lda (loc0),y
        eor #$20
        bne sloop
        ldy #3
        ora (loc0),y
        bne sloop
        ldy #5
        lda (loc0),y
        cmp #3
        bne sloop
        stx mslot
        jmp (loc0)
nodisc: jmp tobasic

; ----- The registers -----
        .org $FAD7
regdsp: jsr crout
        .org $FADA
rgdsp1: ldx #sayreg-texts
        jmp say

; PREAD: paddle X, to Y. 11 cycles for each.
        .org $FB1E
        .if iie
        lda #dopaddle
        jmp video
        .else
        jmp paddle
        .endif

; ----- The screen -----
        .org $FB2F
init:   bit lores
        bit lowscr
        lda #0
        sta status
        .org $FB39
        bit txtset
        lda #0
        beq setwnd
        .org $FB40
        jsr clrtop              ;(before it’s shown)
        bit txtclr
        bit mixset
        lda #20
; SETWND: the window, from line A down, and the cursor at the bottom.  TABV: to line A.
        .org $FB4B
setwnd: sta wndtop
        .if iie
        lda #dowindow
        jmp video
        .else
        ldy #0
        sty wndlft
        lda #40
        sta wndwdth
        ldy #24
        sty wndbtm
        dey
        tya
        .endif
        .org $FB5B
        sta cv
        jmp vtab_
; APPLEII: a clear screen, with the machine’s name.
        .org $FB60
appleii: jsr home_
        ldx #sayname-texts
        jsr say
        jmp topleft
; SETPWRC: says that SOFTEV’s good.
        .org $FB6F
        lda softev+1
        eor #$A5
        sta pwredup
        rts
; VIDWAIT: Control-S at the end of a line waits for a key. If it’s Control-C, it’s left for whoever’s printing.
        .org $FB78
vidwait: cmp #$8D
        bne vidwt1
        .if iie
        lda #dopause
        jsr video
        .else
        jsr pause
        .endif
        lda #$8D
vidwt1: jmp vidout
        .if !iie
        .org at_pause
pause:  lda kbd
        cmp #$93
        bne pause1
        sta kbdstrb
        jmp kbdwait
pause1: rts
        .endif
        .org $FB88
kbdwait: lda kbd
        bpl kbdwait
        cmp #$83
        beq pausex
        sta kbdstrb
pausex: rts
; What it is, for programs that want to know.
        .org $FBB3
        .if iie
        .byte $06
        .else
        .byte $EA
        .endif
        .org $FBC0
        .if iie
        .byte $E0
        .else
        .byte $EA
        .endif
; BASCALC: where line A starts.
        .org $FBC1
bascalc: jsr rowof
        sta basl
        lda bas2h
        sta bash
        rts
; BELL1: Control-G beeps, at 1 kHz for a tenth of a second.
        .org $FBD9
        cmp #$87
        bne pausex
        .org $FBDD
bell1:  ldy #192
        bne bell2
        .org $FBE4
bell2:  lda spkr
        lda #12
        jsr wait_
        dey
        bne bell2
        rts
; STORADV: puts A on the screen.  ADVANCE: on one.
        .org $FBF0
storadv: ldy ch
        sta (basl),y
        .org $FBF4
advance: ldy ch
        iny
        jmp advan1
        .org at_advan1
advan1: sty ch
        cpy wndwdth
        bcc advan2
        jmp cr
advan2: rts
; VIDOUT: puts A on the screen, or does what it says if it’s $80 to $9F.
        .org $FBFD
vidout: tay
        eor #$80
        cmp #$20
        tya
        bcs storadv
        ldy #keyend-keys
        jmp act
; ACT: does what character A is for, if it’s one of the first Y in KEYS. They’re all in this page.
        .org at_act
act:    dey
        bmi actx
        cmp keys,y
        bne act
        lda #>bs
        pha
        lda acts,y
        pha
actx:   rts
        .org at_keys
keys:   .asc "@ABCDEFIJKM"      ;after ESC
keyesc: .byte $88,$8A,$8D,$87   ;and what VIDOUT knows
keyend:
        .org at_acts
acts:   .byte <(home_-1),<(toadv-1),<(bs-1),<(lf-1),<(up-1),<(clreol-1),<(clreop-1),<(up-1),<(bs-1),<(toadv-1),<(lf-1)
        .byte <(bs-1),<(lf-1),<(cr-1),<(tobell-1)
; The cursor. Each works out where it’s to be in Y, and then it’s put there.
        .org $FC10
bs:     jmp bs1
toadv:  jmp advance
tobell: jmp bell1
        .org at_bs1
bs1:    ldy ch
        bne bs2
        jsr up
        ldy wndwdth
bs2:    dey
        sty ch
        rts
        .org $FC1A
up:     ldy cv
        dey
        jmp up1
        .org $FC20
toline: sty cv
        .org $FC22
vtab_:  lda cv
        .org $FC24
vtabz:  jsr bascalc
        jmp addlft
        .org at_up1
up1:    cpy wndtop
        bmi upx
        jmp toline
upx:    rts
        .org at_addlft
addlft:
        .if iie
        lda wndlft
        bit rd80vid
        bpl addlf1
        lsr a
addlf1: clc
        .else
        clc
        lda wndlft
        .endif
        adc basl
        sta basl
        rts
; ESC1: what a character after ESC does. I, J, K and M go on: there’ll be another.
        .org $FC2C
esc1:   jmp esc2
        .org at_esc2
esc2:   pha
        ldy #keyesc-keys
        jsr act
        pla
        cmp #"L"|$80
        beq escx
        sbc #"H"|$80            ;(the carry’s set if it’s more than L: M is 5 then, and I to K 0 to 2)
        cmp #6
        bcs escx
        jsr esckey
        jmp esc2
escx:   rts
; CLREOP: clears to the end of the window.
        .org $FC42
clreop: ldy ch
        lda cv
clrfrom: pha                    ;from line A, column Y
        lda #$80
        sta shift               ;(there’s nothing that far down)
        pla
        jmp sweep
; HOME
        .org $FC58
home_:  ldy #0
        lda wndtop
        jsr clrfrom
        jmp topleft
        .org at_topleft
topleft: ldy #0
        sty ch
        ldy wndtop
        jmp toline
        .org $FC62
cr:     lda #0
        sta ch
        .org $FC66
lf:     ldy cv
        iny
        cpy wndbtm
        bcc toline
        bcs scroll
; SCROLL: the window, up a line.
        .org $FC70
scroll: lda #1
        sta shift
        ldy #0
        lda wndtop
        jmp sweep
; From line A to the bottom of the window, each line’s given what’s on the one SHIFT below. If there’s no such line
; it’s cleared, from column Y on the first and all of the rest. Then BASL’s put back to the cursor’s line.
        .org at_sweep
        .if iie
sweep:  sta savea
        lda #dosweep
        jmp video
        .else
sweep:  sta bas2l               ;(X counts lines, and goes back as it was)
        txa
        pha
        ldx bas2l
sweep1: txa
        clc
        adc shift
        cmp wndbtm
        bcs sweep3
        jsr vtabz               ;from here
        txa
        jsr rowof               ;to here (the carry’s clear, from VTABZ)
        adc wndlft
        sta bas2l
        ldy #0
sweep2: lda (basl),y
        sta (bas2l),y
        iny
        cpy wndwdth
        bcc sweep2
        bcs sweep4
sweep3: txa
        jsr vtabz
        jsr cleolz
sweep4: ldy #0
        inx
        cpx wndbtm
        bcc sweep1
        pla
        tax
        jmp vtab_
        .endif
; CLREOL, CLEOLZ: clears the line from here, or from column Y.
        .org $FC9C
clreol: ldy ch
        .org $FC9E
cleolz:
        .if iie
        lda #doclear
        jmp video
; What the IIe does in its other ROM: number A, with X and Y.
        .org at_video
video:  bit rdcxrom
        bmi video1
        sta intcxon
        jsr screen
        sta intcxoff
        rts
video1: jmp screen
        .else
        jmp wipe
        .org at_wipe
wipe:   sty bas2l               ;from the right hand end, back to here
        ldy wndwdth
wipe1: dey
        cpy bas2l
        bcc wipe2
        lda #" "|$80
        sta (basl),y
        tya
        bne wipe1
wipe2: rts
        .endif
; WAIT: (26 + 27A + 5A²) / 2 cycles.
        .org $FCA8
wait_:  sec
wait2:  pha
wait3:  sbc #1
        bne wait3
        pla
        sbc #1
        bne wait2
        rts
; NXTA4, NXTA1: on to the next address, with the carry set when A1 was as far as A2.
        .org $FCB4
nxta4:  inc a4l
        bne nxta1
        inc a4h
        .org $FCBA
nxta1:  jmp nxt1
        .org at_nxt1
nxt1:   lda a1h
        cmp a2h
        bne nxt2                ;(that’s settled it, nearly always)
        lda a1l
        cmp a2l
nxt2:   inc a1l
        bne nxt3
        inc a1h
nxt3:   rts

; ----- Tape -----
; The II+’s hasn’t room, and there’s no tape recorder: READ and WRITE say ERR. On the IIe it’s in the other ROM.
        .org $FCC9
headr:
        .if iie
        sta savea
        lda #doleader
        jmp video
        .else
        rts
        .endif
        .org $FCEC
        .if iie
        lda #dobyte
        jmp video
        .org $FCFA
        lda #dobit
        jmp video
        .endif

; ----- Typing -----
; RDKEY: a key, from whatever IN# says, with the cursor showing: what’s there, flashing.
        .org $FD0C
        .if iie
        jmp rdkey
        .org at_rdkey
        .endif
rdkey:  ldy ch
        lda (basl),y
        .if iie
        bit rd80vid
        bmi rdkey2
        bit rdalt               ;(the firmware shows its own)
        bmi rdkey2
        .endif
        pha
        ora #$C0
        eor #$80
        sta (basl),y
        pla
rdkey2: jmp (kswl)
; KEYIN: a key from the keyboard. The time it takes is what BASIC’s and others’ random numbers come from.
        .org $FD1B
keyin:
        .if iie
        bit rd80vid
        bmi keyin3
        sta (basl),y
keyin3: lda #dokey
        jmp video
        .else
        pha                     ;what was under the cursor
keyin2: lda kbd
        bmi keyin3
        inc rndl
        bne keyin2
        inc rndh
        jmp keyin2
keyin3: pla
        sta (basl),y
        lda kbd
        sta kbdstrb
        rts
        .endif
; RDCHAR: a key, once ESC’s been seen to.
        .org $FD35
rdchar: jsr rdkey
        cmp #$9B
        beq escs
        rts
escs:   jsr esckey
        jsr esc1
        jmp rdchar
        .if iie
        .org at_esckey
esckey: lda #doesc
        jsr video               ;(a “+” for a cursor)
        jsr rdkey
        tay
        lda #doescaped          ;(it knows a few more)
        jmp video
        .else
esckey  = rdkey
        .endif
; GETLN: a line, to $0200, and how long it is to X. Control-H goes back, Control-X starts again, and from the 249th
; it beeps.
        .org $FD67
getlnz: jsr crout
        .org $FD6A
        lda prompt
        jsr cout_
        .org $FD6F
getln1: ldx #0
        beq nxtchar
        .org $FD75
nxtchar: jsr rdchar
        jmp typed
        .org at_typed
typed:  cmp #$8D
        beq typcr
        cmp #$95
        bne typed1
        .if iie                 ;the right arrow has what’s on the screen
        lda #doscreen
        jsr video
typed1:
        .else
        ldy ch
        lda (basl),y
typed1: cmp #$E0
        bcc typed2
        sbc #$20
typed2:
        .endif
        sta in,x
        tay                     ;it’s seen as normal, whatever INVERSE has done
        lda invflg
        pha
        lda #$FF
        sta invflg
        tya
        jsr cout_
        pla
        sta invflg
        cpy #$88
        beq typed5
        inx
        beq cancel
        cpy #$98
        beq cancel
        cpx #249
        bcc typed4
        jsr bell
typed4: jmp nxtchar
typed5: txa
        beq typed6              ;(back past the start: it’s a new line)
        dex
        bcs typed4
cancel: lda #$DC                ;“\”
        jsr cout_
typed6: jmp getlnz
typcr:  sta in,x
        jmp crout1
        .org $FD8B
crout1: jsr clreol
        .org $FD8E
crout:  lda #$8D
        bne cout_
; PRA1: a new line, A1 and a dash.  PRYX2: with Y and X instead.
        .org $FD92
pra1:   ldx a1l
        ldy a1h
        .org $FD96
pryx2:  jsr crout
        jsr prntyx
        lda #"-"|$80
        jmp cout_
; XAM8: memory from A1 to the end of its row of eight.  XAM: from A1 to A2.
        .org $FDA3
xam8:   ldx a1h
        stx a2h
        lda a1l
        ora #7
        sta a2l
        bne xam                 ;(it’s 7 at least)
        .org $FDB3
xam:    jsr pra1
xam1:   jsr space
        ldy #0
        lda (a1l),y
        jsr prbyte
        jsr nxta1
        bcs xamx
        lda a1l
        and #7
        beq xam
        bne xam1
xamx:   rts
; PRBYTE, PRHEX: A in hex, and its low half.
        .org $FDDA
prbyte: pha
        jsr prhigh
        pla
        jmp prhex
        .org at_prhigh
prhigh: lsr a
        lsr a
        lsr a
        lsr a
        jmp prhex
        .org $FDE3
prhex:  and #15
        cmp #10
        bcc prhex1
        adc #6                  ;(and the carry)
prhex1: adc #"0"|$80
; COUT: a character, to whatever PR# says.  COUT1: to the screen.
        .org $FDED
cout_:  jmp (cswl)
        .org $FDF0
cout1:
        .if iie
        jsr shade
        jmp coutz
        .else
        cmp #$A0                ;INVERSE and FLASH don’t do anything to the control characters
        bcc coutz
        and invflg
        .endif
        .org $FDF6
coutz:  sta ysav1               ;(the screen’s routines have that for their own)
        pha
        tya
        pha
        lda ysav1
        jsr vidwait
        pla
        tay
        pla
        rts
        .if iie
; What INVERSE and FLASH do to a character.
        .org at_shade
shade:  cmp #$A0
        bcc shade2
        cmp #$E0                ;(inverse has no small letters: they’d come out as signs)
        bcc shade1
        bit invflg              ;(but BASIC’s FLASH has made figures into what look like them)
        bvs shade1
        and #$DF
shade1: and invflg
shade2: rts
        .endif

; ----- The commands -----
        .org $FE1F
        rts
; MOVE: A1 to A2, to A4.  VERIFY: shows what’s different.
        .org $FE2C
move:   ldx #0
        jmp walk
        .org $FE36
vfy:    ldx #sayvfy-texts
walk:   lda (a1l),y
        cpx #0
        beq walk1
        cmp (a4l),y
        beq walk2               ;(and if not, it’s left alone)
        sta hex2
        lda (a4l),y
        sta hex1
        jsr pra1
        ldx #sayvfy-texts
        jsr say
        ldx #sayvfy-texts
        ldy #0
        beq walk2
walk1:  sta (a4l),y
walk2:  jsr nxta4
        bcc walk
        rts
; LIST: twenty instructions.
        .org $FE5E
list_:  jsr a1pc
        lda #20
        .org $FE63
list2:  sta a2l
list3:  jsr instdsp
        .if iie
        jsr nextpc
        .else
        jsr pcadj
        sta pcl
        sty pch
        .endif
        dec a2l
        bne list3
        rts
; A1PC: the PC, if an address was typed.
        .org $FE75
a1pc:   txa
        bne a1pc1
        rts
a1pc1:  jmp topc
        .org at_topc
topc:   ldx a1h
        stx pch
        ldx a1l
        stx pcl
        rts
        .org $FE80
setinv: ldy #$3F
        bne setifl_
        .org $FE84
setnorm: ldy #$FF
        .org $FE86
setifl_: sty invflg
        rts
; SETKBD, SETVID, and IN# and PR# with A: a slot’s ROM, or our own for 0.
        .org $FE89
setkbd: lda #0
        .org $FE8B
inport_: ldx #kswl-cswl
        bne port
        .org $FE93
setvid: lda #0
        .org $FE95
outport_: ldx #0
port:   and #15                 ;($Cn00, and then it’s put right if that’s $C000)
        ora #$C0
        sta cswl+1,x
        ldy #0
        sty cswl,x
        cmp #$C0
        bne portx
        lda ours,x
        sta cswl,x
        lda ours+1,x
        sta cswl+1,x
portx:  rts
        .org at_ours
ours:   .word cout1,keyin
        .org $FEB0
xbasic: jmp basic
        .org $FEB3
bascont: jmp basic2
        .org $FEB6
go_:    jsr a1pc
        jsr restore
        jmp (pcl)
        .org $FECD
write_:
        .if iie
        lda #dowrite
        jsr video
        jmp bell
        .else
        jmp prerr
        .endif
        .org $FEFD
read_:
        .if iie
        lda #doread
        jsr video
        bcs prerr
        jmp bell
        .else
        jmp prerr
        .endif
        .org $FF2D
prerr:  ldx #sayerr-texts
        jmp say
        .org $FF3A
        lda #$87
        jmp cout_
; RESTORE and SAVE: the registers, from and to $45 on.
        .org $FF3F
restore: ldx xreg
        ldy yreg
        lda status
        pha
        lda acc
        plp
        rts
        .org $FF4A
        php
        sta acc
        pla
        sta status
        stx xreg
        sty yreg
        tsx
        stx spnt
        cld
        .org $FF58
        rts
        .org $FF59
        jsr iniall
        jmp mon
inout:  jsr setkbd
        jmp setvid
        .org at_iniall
iniall: jsr init
        jsr setnorm
        jmp inout
        .org $FF65
mon:    cld
        jsr bell
        .org $FF69
monz:   jsr zmode
        lda #"*"|$80
        sta prompt
        jsr getlnz
        ldy #0
        jmp mon2
; A line’s hex numbers, with a character after each that says what to do. Each command comes back to MON1. When it
; goes to one, X is nought if there wasn’t a number to do it with, and Y is 0.
        .org at_mon1
mon0:   jsr mon5
mon1:   ldy ysav
mon2:
        jsr gethex
        sty ysav
        pha
        txa
        beq mon3
        jsr number
mon3:   pla
        ldy #0
mon4:   cmp cmds,y
        beq mon0
        iny
        cpy #cmdend-cmds
        bcc mon4
        jmp mon                 ;it’s nothing we know
        .org at_mon5
mon5:   cpy #cmdgo-cmds
        bcs mon5a
        ldy ysav                ;what to do with the next number
        lda in-1,y
        sta mode
        rts
mon5a:  lda cmdhi+cmds-cmdgo,y
        pha
        lda cmdlo+cmds-cmdgo,y
        pha
        cpy #cmdnew-cmds
        ldy #0
        bcc mon6
        jmp zmode
mon6:   rts
; ZMODE: forgets what the last “.”, “:”, “+” or “-” was.
        .org $FFC7
zmode:  ldy #0
        sty mode
        rts
; What there is: the four that say what to do with the next number, one that leaves that alone, and the rest. Where
; they go is in the same order.
        .org at_cmds
cmds:   .asc ".:+-"
cmdgo:  .asc " "
cmdnew: .byte $8D
        .asc "<MVLGIN"
        .byte $82,$83,$85,$8B,$90,$99   ;Control-B, C, E, K, P and Y
        .if iie
        .asc "WR!"
        .endif
cmdend:
        .org at_cmdlo
cmdlo:  .byte <(show-1),<(return_-1),<(to_-1),<(move-1),<(vfy-1),<(list_-1),<(go_-1),<(setinv-1),<(setnorm-1)
        .byte <(xbasic-1),<(bascont-1),<(regs_-1),<(inslot-1),<(outslot-1),<(usradr-1)
        .if iie
        .byte <(write_-1),<(read_-1),<(minias-1)
        .endif
        .org at_cmdhi
cmdhi:  .byte >(show-1),>(return_-1),>(to_-1),>(move-1),>(vfy-1),>(list_-1),>(go_-1),>(setinv-1),>(setnorm-1)
        .byte >(xbasic-1),>(bascont-1),>(regs_-1),>(inslot-1),>(outslot-1),>(usradr-1)
        .if iie
        .byte >(write_-1),>(read_-1),>(minias-1)
        .endif
; A number: what MODE says to do with it. X is nought afterwards if that’s the end of it.
        .org at_number
number: ldy mode
        beq number1
        cpy #"."|$80
        beq numx                ;(it’s in A2, and that’s all there is to it)
        cpy #":"|$80
        beq numsto
        jmp sum
numsto: ldx #0
        lda a2l
        sta (a3l,x)
        inc a3l
        bne numx
        inc a3h
numx:   rts
number1: ldx #a1l
        jsr copya2
        ldx #a3l
        jmp copya2
        .org at_sum
sum:    lda a2l
        cpy #"-"|$80
        bcc sum1                ;(“+” is one less)
        eor #$FF
sum1:   adc a1l
        sta hex1
        ldx #saysum-texts
        jsr say
        ldx #0
        jmp zmode
        .org at_to_
to_:    ldx #a4l                ;“<”
copya2: lda a2l                 ;A2, to X and the next (and X isn’t nought)
        sta 0,x
        lda a2h
        sta 1,x
        rts
; The end of the line: shows what the number asked for. If it’s empty, goes on from where it was.
        .org at_return_
return_: jsr show
        dec ysav
        bne return1
        jsr xam8
return1: pla                    ;(not back to MON1)
        pla
        jmp monz
show:   txa                     ;(a space does as well)
        beq showx
        jsr xam
        jmp zmode
showx:  rts
; Control-E: the registers, and then “:” changes them.
        .org at_regs_
regs_:  lda #acc
        sta a3l
        sty a3h
        jmp regdsp
        .org at_inslot
inslot: lda a2l
        jmp inport_
        .org at_outslot
outslot: lda a2l
        jmp outport_
; GETNUM is in opcodes.asm.
        .org $FFA7
gethex:
        .if iie
        lda #dohex
        jmp video
; “!”: the assembler, a line at a time, until there’s an empty one.
        .org at_minias
minias: lda #"!"|$80
        sta prompt
minia1: jsr getlnz
        txa
        bne minia2
        jmp monz
minia2: lda #doasm
        jsr video
        bcs minia1
        jsr instdsp
        jsr nextpc
        jmp minia1
        .org at_irq2e
irq2e:  pha
        lda rdcxrom
        sta intcxon
        jmp irqin
        .org at_brk2e
brk2e:  sta acc
        jmp break
        .else
        jmp gethx
        .endif
        .org $FFFA
        .word nmiv,reset,$FA40
