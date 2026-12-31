; The IIe’s other ROM: $C100 to $CFFF for MacApple2. The 80 column firmware’s at $C300, and behind it is what the
; Monitor does with a screen that may be 40 or 80 across, interrupts, and the assembler.
;
; It’s written from published descriptions of the interface, and, like the Monitor, was written again after a first
; version came out too close to Apple’s. It hasn’t been compared with Apple’s ROM. It’s for both sorts of IIe, so
; it’s all in 6502 code. Blocks at at_something can go anywhere there’s room.
;
; Copyright (c) 2026 the MacApple2 authors. GPL 3.

; What’s in the holes in the screen that are slot 3’s.
oldch   = $047B                 ;CH as we left it: if OURCH isn’t the same, a program’s moved it
ourcv   = $05FB
escing  = $06FB                 ;1 while ESC’s been typed; or a GOTOXY’s X, plus 1
gotox   = $067B
savea   = $077B
savex   = $07FB
clr80st = $C000
set80st = $C001
rdmain  = $C002
rdaux   = $C003
wrmain  = $C004
wraux   = $C005
mainzp  = $C008
auxzp   = $C009
clr80   = $C00C
set80   = $C00D
clralt  = $C00E
setalt  = $C00F
rdbank2 = $C011
rdlcram = $C012
rdramrd = $C013
rdramwr = $C014
rd80st  = $C018
rdpage2 = $C01C
page1   = $C054
page2   = $C055

; ----- $C300 -----
; Three ways in: to start, for a key, and with a character. $C305 to $C30C are what programs look at to see what
; sort of card it is. The $18 at $C307 is two things: CLC for whoever comes in there, and how far on the branch
; before it goes.
        .org $C300
        jmp c3new
        .org $C305
c3sec:  sec
        bcs c3in
c3clc   = *-1
        .org $C308
        jmp c3out
        .org $C30B
        .byte $01,$88           ;an 80 column card, to Pascal
        .byte <pascin,<pascrd,<pascwr,<pascst
        .org $C311
        jmp auxmove
        .org $C314
        jmp xfer
        .org $C320
c3in:   sta savea               ;(it’s given what’s under the cursor)
        txa
        pha
        ldx #2
        bne c3go
c3new:  sta savea
        txa
        pha
        ldx #0
        beq c3go
c3out:  sta savea
        txa
        pha
        ldx #1
        bne c3go
; Pascal’s four, which give back X as nought: nothing’s wrong.
pascin: ldx #3
        bne pascal
pascrd: ldx #4
        bne pascal
pascwr: ldx #5
        bne pascal
pascst: ldx #6
pascal: sta savea
        lda #0
        pha
; Does number X, with the rest of the ROM switched in.
c3go:   tya
        pha
        lda rdcxrom
        pha
        sta intcxon
        jsr c3do
        sta savea
        pla
        bmi c3go1
        sta intcxoff
c3go1:  pla
        tay
        pla
        tax
        lda savea
        rts

; Interrupts. The accumulator’s kept on the stack and not at $45, and whatever’s switched in is put back after.
; This much is in slot 3’s page, as it’s the only ROM that’s always there: $C3FA’s where the language card’s
; vector goes.
irqc3:  pha
        lda rdcxrom
        sta intcxon
irqin:  pha
        txa
        pha
        tsx
        lda $0104,x
        and #$10
        bne irqbrk
        jmp irqsav
irqgo:  lda #>irqbak
        pha
        lda #<irqbak
        pha
        php
        lda savea
        sta intcxoff
        jmp (irqloc)
irqbak: sta intcxon
        jmp irqres
irqbrk: pla
        tax
        pla
        bmi irqbr1
        sta intcxoff
irqbr1: pla
        jmp brk2e
irqend: pla
        tax
        pla
        bmi irqen1
        sta intcxoff
irqen1: pla
        rti
        .org $C3FA
        jmp irqc3

        .org at_irqsav
irqsav: lda rdramrd
        pha
        lda rdramwr
        pha
        lda rdbank2
        pha
        lda rdlcram
        pha
        lda rd80st
        and rdpage2
        pha
        bpl irqsa1
        sta page1
irqsa1: sta rdmain
        sta wrmain
        lda $C082
        jmp irqgo
irqres: pla
        bpl irqre1
        sta page2
irqre1: pla
        tax
        pla
        cpx #$80
        bcc irqre3              ;(it was the ROM)
        asl a
        bcc irqre2
        lda $C083
        lda $C083
        jmp irqre3
irqre2: lda $C08B
        lda $C08B
irqre3: pla
        bpl irqre4
        sta wraux
irqre4: pla
        bpl irqre5
        sta rdaux
irqre5: jmp irqend

; ----- Between the two memories -----
; Which memory’s read and which is written, by the top two bits of A: set for auxiliary. X goes.
        .org at_banks
banks:  ldx #0
        asl a
        bcc banks1
        inx
banks1: sta rdmain,x
        ldx #0
        asl a
        bcc banks2
        inx
banks2: sta wrmain,x
        rts
; AUXMOVE: A1 to A2, to A4: with the carry set, from main memory to auxiliary; clear, the other way.
        .org at_auxmove
auxmove: pha
        txa
        pha
        tya
        pha
        php
        lda rdramwr             ;how it was, as BANKS has it
        asl a
        lda rdramrd
        and #$80
        bcc auxmv1
        ora #$40
auxmv1: plp
        pha
        lda #$80
        bcc auxmv2
        lsr a
auxmv2: jsr banks
        ldy #0
auxmv3: lda (a1l),y
        sta (a4l),y
        jsr nxta4
        bcc auxmv3
        pla
        jsr banks
        pla
        tay
        pla
        tax
        pla
        rts
; XFER: goes to where $3ED says: in auxiliary memory if the carry’s set, and with its page zero and stack if V is.
; It goes by RTI, which takes the address as it is, and the flags with it.
        .org at_xfer
xfer:   bvs xfer1
        sta mainzp
        bvc xfer2
xfer1:  sta auxzp
xfer2:  pha                     ;(room for the address)
        pha
        php
        pha
        txa
        pha
        tsx
        lda $03EE
        sta $0105,x
        lda $03ED
        sta $0104,x
        lda #0
        bcc xfer3
        lda #$C0
xfer3:  jsr banks
        pla
        tax
        pla
        rti

; ----- What the Monitor asks for -----
; Number A. X comes back as it was.
dodecode = 0
dosweep = 1
doclear = 2
dokey   = 3
doscreen = 4
doesc   = 5
doescaped = 6
doasm   = 7
doleader = 8
dobyte  = 9
dobit   = 10
dowrite = 11
doread  = 12
dowindow = 14
doclrscr = 15
dopause = 16
dopaddle = 17
doletter = 18
dohex   = 13
        .org at_screen
screen: stx savex
        tax
        lda savex
        pha
        jsr screen1
        sta savex
        pla
        tax
        lda savex
        rts
screen1: lda dohigh,x
        pha
        lda dolow,x
        pha
        rts
        .org at_dolow
dolow:  .byte <(dec2-1),<(sweep80-1),<(clrlin-1),<(keywait-1),<(under-1),<(escon-1),<(escwas-1),<(asmlin-1)
        .byte <(leader-1),<(tpbyte-1),<(tpbit-1),<(tpsave-1),<(tpload-1),<(dohx-1),<(window-1),<(clrscr-1),<(pause-1),<(paddle-1),<(letter-1)
        .org at_dohigh
dohigh: .byte >(dec2-1),>(sweep80-1),>(clrlin-1),>(keywait-1),>(under-1),>(escon-1),>(escwas-1),>(asmlin-1)
        .byte >(leader-1),>(tpbyte-1),>(tpbit-1),>(tpsave-1),>(tpload-1),>(dohx-1),>(window-1),>(clrscr-1),>(pause-1),>(paddle-1),>(letter-1)
        .org at_dec2
dec2:   tya
        jmp decode
letter: lda names,y             ;(that’s only there with this ROM switched in)
        rts

dohx:   jsr gethx               ;this one does give X back: it goes where SCREEN’s kept the old one
        sta savea
        txa
        tsx
        sta $0103,x
        lda savea
        rts

; Column Y of 80: every other one’s in auxiliary memory, starting with the first. Leaves Y, and PAGE2 set for those.
        .org at_cursor
cursor: ldy ch
        bit rd80vid
        bpl placed
place80: pha
        tya
        lsr a
        tay
        pla
        bcs placed
        sta page2
placed: rts
; What’s at the cursor, and putting A there.
getch:  jsr cursor
        lda (basl),y
        jmp back1
putch:  jsr cursor
        sta (basl),y
back1:  bit rd80vid
        bpl placed
        sta page1
        rts
; Clears the line from column Y.
        .org at_clrlin
clrlin: bit rd80vid
        bmi clrli1
        sty bas2l
        ldy wndwdth
        jmp blank
clrli1: sta page2               ;the even ones, and then the odd
        lda #1
        jsr clrli2
        sta page1
        lda #0
clrli2: sta bas2h
        tya
        pha
        clc
        adc bas2h
        lsr a
        sta bas2l
        lda wndwdth
        clc
        adc bas2h
        lsr a
        tay
        jsr blank
        pla
        tay
        rts
; From Y back to BAS2L.
blank:  lda #" "|$80
blank1: cpy bas2l
        beq blankx
        bcc blankx
        dey
        sta (basl),y
        bcs blank1
blankx: rts
; SWEEP: from line SAVEA down (see the Monitor).
        .org at_dosweep
sweep80: ldx savea
swp801: txa
        clc
        adc shift
        cmp wndbtm
        bcs swp802
        jsr vtabz
        txa
        jsr copylin
        jmp swp803
swp802: txa
        jsr vtabz
        jsr clrlin
swp803: ldy #0
        inx
        cpx wndbtm
        bcc swp801
        jmp vtab_
; Lo-res, black from row Y up.
        .org at_clrscr
clrscr: lda #0
        sta color
        tya
clrsc1: pha
        jsr gbascalc
        ldy #39
        lda #0
clrsc2: sta (gbasl),y
        dey
        bpl clrsc2
        pla
        sec
        sbc #1
        bpl clrsc1
        rts
; Control-S stops it until there’s a key.
        .org at_pause80
pause:  lda kbd
        cmp #$93
        bne pause1
        sta kbdstrb
        jmp kbdwait
pause1: rts
; The line at BASL, as much as is in the window, to line A.
        .org at_copylin
copylin: jsr rowof
        sta bas2l
        lda wndlft
        bit rd80vid
        bpl copyl1
        lsr a
copyl1: clc
        adc bas2l
        sta bas2l
        ldy wndwdth
        bit rd80vid
        bpl copyl2
        iny
        tya
        lsr a
        tay
        sta page2
        jsr copyl2
        sta page1
        lda wndwdth
        lsr a
        tay
        beq copylx
copyl2: dey
        lda (basl),y
        sta (bas2l),y
        tya
        bne copyl2
copylx: rts
; All of the screen for a window, below WNDTOP, and the cursor at the bottom.
        .org at_window
window: lda #40
        bit rd80vid
        bpl windo1
        asl a
windo1: sta wndwdth
        lda #0
        sta wndlft
        lda #24
        sta wndbtm
        lda #23
        jmp tabv
; The window, down a line: each from the one above, from the bottom up.
        .org at_scrldn
scrldn: ldx wndbtm
scrld1: dex
        cpx wndtop
        beq scrld2
        txa
        sbc #1                  ;(the carry’s set: it’s below the top)
        jsr vtabz
        txa
        jsr copylin
        jmp scrld1
scrld2: txa
        jsr vtabz
        ldy #0
        jsr clrlin
        jmp vtab_

; ----- The keyboard -----
; A key, with the cursor showing. There are two characters for it, that take turns: what’s there and a chequered
; block, or both the same: a “+” after ESC, or, with the other letters in, what’s there the other way round.
        .org at_keywait
keywait: jsr getch
        sta savea
        ldx escing
        dex
        bne keywt1
        lda #"+"
        bne keywt2
keywt1: ldx #$FF
        bit rdalt
        bpl keywt3
        jsr invert
keywt2: tax
keywt3: pha
        jsr putch
keywt4: lda kbd
        bmi keywt5
        inc rndl
        bne keywt4
        inc rndh
        lda rndh
        and #$3F
        bne keywt4
        pla                     ;the other one’s turn
        tay
        txa
        pha
        tya
        tax
        pla
        jmp keywt3
keywt5: sta kbdstrb
        tax
        pla
        lda savea
        jsr putch
        txa
        rts
invert: eor #$80
        bmi invrtx
        tay
        and #$60
        cmp #$40                ;(capitals, not the pictures that are there)
        bne invrt1
        tya
        and #$1F
        rts
invrt1: tya
invrtx: rts
; What’s under the cursor, as it’d be typed.
        .org at_under
under:  jsr getch
        cmp #$A0
        bcs underx
        bit rdalt
        bmi under1
        and #$3F                ;(no small letters)
under1: ora #$80
        cmp #$A0
        bcs underx
        ora #$40
underx: rts
; ESC’s been typed; and then Y has. The arrows are I, J, K and M; and 4, 8 and Control-Q only the firmware does.
        .org at_escon
escon:  lda #1
        sta escing
        rts
escwas: ldx #0
        stx escing
        tya
        cmp #$E1
        bcc escwa1
        and #$DF
escwa1: cmp esctyp,x
        beq escwa2
        inx
        inx
        cpx #escend-esctyp
        bcc escwa1
        rts
escwa2: lda esctyp+1,x
        bmi escwa4
        bit fwmode
        bmi escwa3
        jsr control
escwa3: lda #0
escwa4: rts
esctyp: .byte $8B,"I"|$80,$88,"J"|$80,$95,"K"|$80,$8A,"M"|$80
        .byte "4"|$80,$11,"8"|$80,$12,$91,$15
escend:

; ----- The 80 column firmware -----
; What $C300 can be asked for: X, with A in SAVEA.
        .org at_c3do
c3do:   lda c3high,x
        pha
        lda c3low,x
        pha
        rts
c3low:  .byte <(fwnew-1),<(fwout-1),<(fwin-1),<(pasnew-1),<(pasrd-1),<(fwout-1),<(passt-1)
c3high: .byte >(fwnew-1),>(fwout-1),>(fwin-1),>(pasnew-1),>(pasrd-1),>(fwout-1),>(passt-1)
; PR#3 or IN#3: if PR# has just put $C300 in CSW, there’s a character to do, and if not, somebody wants a key.
fwnew:  lda cswl+1
        eor #$C3
        ora cswl
        tay
        lda savea
        pha
        tya
        pha
        jsr start80
        pla
        beq fwout1
        pla
        jmp fwin
fwout:  lda savea
        pha
fwout1:
        jsr chin
        pla
        pha
        jsr output
        jsr chout
        pla
        rts
fwin:   jsr chin
        jsr keywait
chout:  ldy cv                  ;CH and CV, for programs to see
        sty ourcv
        ldy ch
        sty ourch
        sty oldch
        rts
chin:   ldy ourch               ;and what they’ve made of it
        cpy oldch
        beq chinx
        sty ch
chinx:  rts
start80: ldx #0
        stx fwmode
        stx escing
        lda #<c3clc
        sta cswl
        lda #<c3sec
        sta kswl
        lda #$C3
        sta cswl+1
        sta kswl+1
        jsr on80
        txa
        jsr setwnd
        jsr home_
        jmp chout
on80:   sta set80st
        sta set80
        sta setalt
        rts
; Pascal: it starts, reads (without the top bit), and asks if it’s ready: 0 to write, which it always is, or 1 to
; read. Writing’s the same as anybody’s.
pasnew: jsr start80
        lda #2
        sta fwmode
        rts
pasrd:  jsr fwin
        and #$7F
        rts
passt:  lda savea
        eor #1                  ;(the carry’s the answer)
        bne passt1
        lda kbd
        asl a
        rts
passt1: sec
        rts
; Puts out A. FWMODE’s bit 0 is for MouseText, and bit 1 for Pascal.
        .org at_output
output: ora #$80
        ldx escing
        bne gotoxy
        cmp #$A0
        bcc outpt2
        bit invflg
        bmi outpt1
        and #$7F
        tay
        and #$60
        cmp #$40
        bne outpt3
        lda fwmode
        lsr a
        bcs outpt3
        tya
        and #$1F                ;(capitals)
        tay
outpt3: tya
outpt1: jsr putch
        jmp advance
outpt2: cmp #$8D
        bne control
        jsr pause
        lda #$8D
; The control characters. Each of the routines is somebody else’s or a few lines.
control: and #$1F
        asl a
        tax
        lda ctltab+1,x
        beq ctlrts
        pha
        lda ctltab,x
        pha
ctlrts: rts
; GOTOXY: the column and then the line, each with 32 added. X was 2 for the first, and it’s 3 for the second.
gotoxy: sec
        sbc #$A0
        cpx #3
        bcs gotox1
        sta gotox
        inc escing
        rts
gotox1: ldx #0
        stx escing
        ldx gotox
        stx ch
        sta cv
        jmp vtab_
        .org at_ctltab
ctltab: .word 0,0,0,0,0,0,0,bell1-1
        .word bs-1,0,lf-1,clreop-1,home_-1,ctlcr-1,setnorm-1,setinv-1
        .word 0,ctl40-1,ctl80-1,0,0,ctlquit-1,scrldn-1,scroll-1
        .word ctlnmt-1,ctlhom-1,ctllin-1,ctlmt-1,advance-1,clreol-1,ctlxy-1,up-1
        .org at_ctlcr
ctlcr:  lda fwmode
        and #2
        beq ctlcr1
        lda #0                  ;(Pascal does its own line feeds)
        sta ch
        rts
ctlcr1: jmp cr
ctlhom: jmp topleft
ctllin: ldy #0
        jmp clrlin
ctlmt:  lda #1
        ora fwmode
        bne ctlmt1
ctlnmt: lda #$FE
        and fwmode
ctlmt1: sta fwmode
        rts
ctlxy:  lda fwmode
        and #2
        beq ctlxyx
        sta escing
ctlxyx: rts
; Back to being without the firmware.
        .org at_ctlquit
ctlquit: jsr ctl40
        sta clr80st
        sta clralt
        ldx #$FF
        stx fwmode
        lda #$C3
        cmp cswl+1
        bne ctlqu1
        jsr setvid
        lda #$C3
ctlqu1: cmp kswl+1
        bne ctlqu2
        jsr setkbd
ctlqu2: rts
; To 40 columns, with what’s at the left of the screen still on it. From the right: what’s been moved is never on
; top of what hasn’t.
        .org at_ctl40
ctl40:  bit rd80vid
        bpl ctl40x
        ldx #23
ctl401: txa
        jsr bascalc
        ldy #39
ctl402: sty gotox
        jsr place80
        lda (basl),y
        sta page1
        ldy gotox
        sta (basl),y
        dey
        bpl ctl402
        dex
        bpl ctl401
        sta clr80
        lda ch
        cmp #40
        bcc ctlwid
        lda #39
        sta ch
; The whole screen for a window, as wide as it is now, and the cursor left on its line.
ctlwid: ldx cv
        lda #0
        jsr setwnd
        stx cv
        jmp vtab_
ctl40x: rts
; To 80, from the left, and spaces after.
        .org at_ctl80
ctl80:  bit rd80vid
        bmi ctl80x
        sta set80st
        ldx #23
ctl801: txa
        jsr bascalc
        ldy #0
ctl802: lda #" "|$80
        cpy #40
        bcs ctl803
        lda (basl),y
ctl803: sty gotox
        jsr place80
        sta (basl),y
        sta page1
        ldy gotox
        iny
        cpy #80
        bcc ctl802
        dex
        bpl ctl801
        jsr on80
        jmp ctlwid
ctl80x: rts

; ----- The assembler -----
; A line: “300:LDA #$41”, or a space and then “LDA #$41” to follow the last. The carry’s set if it isn’t right.
; It’s made into what LIST would print, with SAYOP for the number, at the start of the line itself; and then every
; opcode’s looked at for one that LIST would print like that.
aval    = a1l                   ;the number
atry    = a4l                   ;which opcode it’s on
aspare  = a4h                   ;one that’s right but for being a byte longer than it need be, if it isn’t 0
awant   = a3l                   ;how many bytes the number has
atmp    = a3h
        .org at_asmlin
asmlin: ldy #0
        lda in
        cmp #" "|$80
        beq asmln1
        jsr gethx
        cmp #":"|$80
        bne asmbad
        lda a2l
        sta pcl
        lda a2h
        sta pch
asmln1: ldx #0
        stx awant
asmln2: jsr upchar
        iny
        cmp #" "|$80
        beq asmln2
        cmp #$8D
        beq asmln6
        cpx #3                  ;(the name goes as it is)
        bcc asmln4
        cmp #"$"|$80
        beq asmln2
        sty atmp
        stx atry
        dey
        jsr gethx
        txa
        beq asmln3
        lda awant               ;(only one)
        bne asmbad
        dey
        lda a2l
        sta aval
        lda a2h
        sta aval+1
        tya                     ;more than two digits, and it’s two bytes
        sec
        sbc atmp                ;(one less than there are)
        ldx #1
        cmp #2
        bcc asmlna
        inx
asmlna: stx awant
        ldx atry
        lda #"$"|$80
        sta in,x
        inx
        lda #sayop
        bne asmln4
asmln3: ldx atry
        ldy atmp
        jsr upchr0
asmln4: sta in,x
        inx
        bne asmln2
asmbad: jsr bell
        sec
        rts
upchr0: dey
        jsr upchar
        iny
        rts
asmln6: lda #0
        sta in,x
        sta atry
        sta aspare
; Is it this one?
asmtry: lda atry
        jsr decode
        ldx name
        ldy #0
asmtr1: lda names,x
        cmp in,y
        bne asmno
        inx
        iny
        cpy #3
        bcc asmtr1
        lda format
        lsr a
        lsr a
        tax
asmtr2: lda texts,x
        beq asmtr4
        cmp #saybra
        beq asmbra
        cmp in,y
        bne asmno
        inx
        iny
        bne asmtr2
asmtr4: cmp in,y                ;(they both have to stop)
        bne asmno
        lda length
        cmp awant
        beq asmput
        bcc asmno
        lda atry
        sta aspare
asmno:  inc atry
        bne asmtry
        lda aspare
        beq asmbad
        sta atry
        lda #2
        sta length
; Yes: there it goes.
asmput: ldy #0
        lda atry
        sta (pcl),y
        ldx #0
asmpu1: cpy length
        beq asmpux
        lda aval,x
        iny
        sta (pcl),y
        inx
        bne asmpu1
asmpux: clc
        rts
; A branch: how far is it from the next instruction?
asmbra: lda #0
        cmp in+5
        bne asmbad
        lda pcl
        ldy pch
        clc
        adc #2
        bcc asmbr1
        iny
asmbr1: sta atmp
        sty awant
        lda aval
        sec
        sbc atmp
        sta aval
        tax
        lda aval+1
        sbc awant
        cpx #$80
        adc #0                  ;(nought if it’s that byte with its sign carried on)
        beq asmput
        jsr bell
        sec
        rts

; ----- Tape -----
; Each half of a wave’s 650 µs in the leader, 200 then 250 to say it’s over, and 250 for a 0 and 500 for a 1.
; Then the bytes, top bit first, and one that’s all of them EORed together with $FF.
level   = $2F                   ;what the tape was when it was last looked at
total   = $2E
bytes   = $2D
; How long half a wave is, in fives of cycles, less what’s done between one and the next.
        .org at_leader
leader: lda savea               ;A lots of 256, and the end of it
leadr1: sta bytes
        ldx #0
leadr2: ldy #128
        jsr turn
        dex
        bne leadr2
        dec bytes
        bne leadr2
        ldy #37
        jsr turn
        ldy #46
turn:   dey
        bne turn
        sta tapeout
        rts
; WRITE.
        .org at_tpsave
tpsave: lda #$40
        jsr leadr1
        lda #$FF
        sta total
        ldx #37
tpsav1: ldy #0
        lda (a1l),y
        pha
        eor total
        sta total
        pla
        jsr tpout
        jsr nxta1
        ldx #26                 ;(it’s taken a while to get here)
        bcc tpsav1
        lda total
        ldx #32
        jmp tpout
; Byte A: X is how long the first half of a nought is, this time.
tpout:  sta bytes
        lda #8
tpout1: pha
        txa
        asl bytes
        php
        bcc tpout2
        adc #49                 ;(and the carry)
tpout2: tay
        jsr turn
        ldy #45
        plp
        bcc tpout3
        ldy #95
tpout3: jsr turn
        ldx #38
        pla
        sec
        sbc #1
        bne tpout1
        rts
; READ: waits for a good long stretch of leader, then its end. The carry’s set if it’s come out wrong.
        .org at_tpload
tpload: ldx #0
tplod1: jsr howlong
        cpy #40
        bcc tpload              ;(that’s too short to be a leader)
        inx
        bne tplod1
tplod2: jsr howlong
        cpy #28
        bcs tplod2
        jsr howlong
        dex
        stx total               ;($FF)
tplod3: jsr tpbyte
        ldy #0
        sta (a1l),y
        eor total
        sta total
        jsr nxta1
        bcc tplod3
        jsr tpbyte
        eor total
        beq tplod4
        sec
        rts
tplod4: clc
        rts
        .org at_tpbyte
tpbyte: ldy #1                  ;(it comes out at the top after eight)
        sty bytes
tpbyt1: jsr tpbit
        rol bytes
        bcc tpbyt1
        lda bytes
        rts
; A whole wave: the carry’s its bit.
tpbit:  jsr howlong
        tya
        pha
        jsr howlong
        sty hexin
        pla
        clc
        adc hexin
        cmp #55
        rts
hexin   = $2C
; How long until the wave turns over: 13 cycles or so for each of Y.
        .org at_howlong
howlong: ldy #0
        bit level
        bmi howlg2
howlg1: iny
        beq howlg3
        bit tapein
        bpl howlg1
        bmi howlg3
howlg2: iny
        beq howlg3
        bit tapein
        bmi howlg2
howlg3: lda tapein
        sta level
        rts

        .include "opcodes.asm"
