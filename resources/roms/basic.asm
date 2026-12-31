; BASIC for MacApple2: floating point BASIC for the Apple II, that’s free to share.
;
; It’s Microsoft’s own BASIC for the 6502, version 1.1, from the source they published in 2025 under the MIT
; licence (https://github.com/microsoft/BASIC-M6502), with its APPLE switches set. For MacApple2 it was turned
; from MACRO-10 into this assembler’s language, and given all that Applesoft has beyond it: graphics, shapes,
; ONERR, windows, tracing, tapes of arrays and the rest. That’s new code, written from the published manuals.
; Comments in capitals are Microsoft’s.
;
; It hasn’t been compared with Apple’s ROM. Some of the hi-res part was written again after a first version came out
; too close to it. What’s meant to be the same is what programs were told about: the tokens, the numbers of
; the errors, page zero, and where to call for the well-known routines, as listed in John Crossley’s “Applesoft
; Internal Entry Points” (The Apple Orchard, 1980) and the books that followed it. Each of those has its .org.
;
; Copyright (c) Microsoft Corporation. MIT licence: see Licences/Microsoft BASIC.txt.
; Changes copyright (c) 2026 the MacApple2 authors, under the same licence.

numlev  = 23                    ;NUMBER OF STACK LEVELS RESERVED BY AN EXPLICIT CALL TO "GETSTK".
strsiz  = 3                     ;# OF LOCS PER STRING DESCRIPTOR.
numtmp  = 3                     ;NUMBER OF STRING TEMPORARIES.
addprc  = 1                     ;FOR ADDITIONAL PRECISION.
clmwid  = 16
stkend  = $1F8
buf     = $0200
buflen  = 240
bufofs  = buf
bufpag  = 2

; The Monitor’s page zero, and its routines.
wndlft  = $20
wndwdth = $21
wndtop  = $22
wndbtm  = $23
ch      = $24
cv      = $25
gbasl   = $26
h2      = $2C
v2      = $2D
color   = $30
invflg  = $32
prompt  = $33
a1l     = $3C
a2l     = $3E
amperv  = $03F5
softev  = $03F2
pwredup = $03F4
ourch   = $057B
kbd     = $C000
kbdstrb = $C010
rd80vid = $C01F
txtclr  = $C050
txtset  = $C051
mixclr  = $C052
mixset  = $C053
lowscr  = $C054
hiscr   = $C055
lores   = $C056
hires   = $C057
gr_plot = $F800
hline   = $F819
vline   = $F828
gbascalc = $F847
setcol  = $F864
scrn    = $F871
pread   = $FB1E
settxt  = $FB39
setgr   = $FB40
setifl  = $FE86
tabv    = $FB5B
vtab    = $FC22
cqinch  = $FD0C                 ;RDKEY
cqinln  = $FD6A                 ;GETLN
cout    = $FDED
inport  = $FE8B
outport = $FE95
write   = $FECD
readtp  = $FEFD
bell    = $FF3A
home    = $FC58

; Page zero, where Applesoft has it.
gowarm  = $00                   ;JMP READY, for “0G”
gostrout = $03                  ;JMP STROUT
usrpok  = $0A                   ;USR’s JMP
charac  = $0D                   ;A DELIMITING CHARACTER.
integr  = charac                ;A ONE-BYTE INTEGER FROM "QINT".
endchr  = $0E                   ;THE OTHER DELIMITING CHARACTER.
count   = $0F                   ;A GENERAL COUNTER.
dimflg  = $10                   ;whether DIM’s looking for a variable, or (bit 6) an array’s wanted
valtyp  = $11                   ;0=NUMERIC $FF=STRING.
intflg  = $12                   ;TELLS IF INTEGER.
dores   = $13                   ;WHETHER CAN OR CAN'T CRUNCH RES'D WORDS.
garbfl  = dores                 ;WHETHER TO DO GARBAGE COLLECTION.
subflg  = $14                   ;FLAG WHETHER SUB'D VARIABLE ALLOWED.
inpflg  = $15                   ;FLAGS WHETHER WE ARE DOING "INPUT" OR "READ".
tansgn  = $16                   ;USED IN DETERMINING SIGN OF TANGENT.
domask  = tansgn                ;MASK IN USE BY RELATION OPERATIONS.
shapel  = $1A                   ;where DRAW is in the shape
hcolor1 = $1C                   ;HCOLOR’s byte, as it’s wanted in this column
linnum  = $50                   ;LOCATION TO STORE LINE NUMBER
poker   = linnum                ;SET UP LOCATION USED BY POKE.
temppt  = $52                   ;POINTER AT FIRST FREE TEMP DESCRIPTOR.
lastpt  = $53                   ;POINTER TO LAST-USED STRING TEMPORARY.
tempst  = $55                   ;STORAGE FOR NUMTMP TEMP DESCRIPTORS.
index1  = $5E                   ;INDEXES.
index   = index1
index2  = $60
resho   = $62                   ;RESULT OF MULTIPLIER AND DIVIDER.
resmoh  = $63
resmo   = $64
reslo   = $65
addend  = resmo                 ;TEMPORARY USED BY "UMULT".
txttab  = $67                   ;POINTER TO BEGINNING OF TEXT.
vartab  = $69                   ;POINTER TO START OF SIMPLE VARIABLE SPACE.
arytab  = $6B                   ;POINTER TO BEGINNING OF ARRAY TABLE.
strend  = $6D                   ;END OF STORAGE IN USE.
fretop  = $6F                   ;TOP OF STRING FREE SPACE.
frespc  = $71                   ;POINTER TO NEW STRING.
memsiz  = $73                   ;HIGHEST LOCATION IN MEMORY. HIMEM:
curlin  = $75                   ;CURRENT LINE #. SET TO 0,255 FOR DIRECT STATEMENTS.
oldlin  = $77                   ;OLD LINE NUMBER
oldtxt  = $79                   ;OLD TEXT POINTER. POINTS AT STATEMENT TO BE EXEC'D NEXT.
datlin  = $7B                   ;DATA LINE # -- REMEMBER FOR ERRORS.
datptr  = $7D                   ;POINTER TO DATA.
inpptr  = $7F                   ;THIS REMEMBERS WHERE INPUT IS COMING FROM.
varnam  = $81                   ;VARIABLE'S NAME IS STORED HERE.
varpnt  = $83                   ;POINTER TO VARIABLE IN MEMORY.
fdecpt  = varpnt                ;POINTER INTO POWER OF TENS OF "FOUT".
forpnt  = $85                   ;A VARIABLE'S POINTER FOR "FOR" LOOPS AND "LET" STATEMENTS.
lstpnt  = forpnt                ;PNTR TO LIST STRING.
andmsk  = forpnt                ;THE MASK USED BY WAIT FOR ANDING.
eormsk  = forpnt+1              ;THE MASK FOR EORING IN WAIT.
opptr   = $87                   ;POINTER TO CURRENT OP'S ENTRY IN "OPTAB".
vartxt  = opptr                 ;POINTER INTO LIST OF VARIABLES.
opmask  = $89                   ;MASK CREATED BY CURRENT OPERATOR.
defpnt  = $8A                   ;POINTER USED IN FUNCTION DEFINITION.
grbpnt  = defpnt                ;ANOTHER USED IN GARBAGE COLLECTION.
tempf3  = defpnt                ;A THIRD FAC TEMPORARY (4 BYTES).
dscpnt  = $8C                   ;POINTER TO A STRING DESCRIPTOR.
four6   = $8F                   ;VARIABLE CONSTANT USED BY GARB COLLECT.
jmper   = $90
size    = jmper+1
oldov   = jmper+2               ;THE OLD OVERFLOW.
tempf1  = $93
highds  = $94                   ;DESINATION OF HIGHEST ELEMENT IN BLT.
hightr  = $96                   ;SOURCE OF HIGHEST ELEMENT TO MOVE.
tempf2  = $98
lowds   = $99                   ;LOCATION OF LAST BYTE TRANSFERRED INTO.
lowtr   = $9B                   ;LAST THING TO MOVE IN BLT.
arypnt  = highds                ;A POINTER USED IN ARRAY BUILDING.
grbtop  = lowtr                 ;A POINTER USED IN GARBAGE COLLECTION.
deccnt  = lowds                 ;NUMBER OF PLACES BEFORE DECIMAL POINT.
tenexp  = lowds+1               ;HAS A DPT BEEN INPUT?
dptflg  = lowtr                 ;BASE TEN EXPONENT.
expsgn  = lowtr+1               ;SIGN OF BASE TEN EXPONENT.
fac     = $9D                   ;THE FLOATING ACCUMULATOR
facexp  = fac
facho   = fac+1                 ;MOST SIGNIFICANT BYTE OF MANTISSA.
facmoh  = fac+2
facmo   = fac+3                 ;MIDDLE ORDER OF MANTISSA.
faclo   = fac+4                 ;LEAST SIG BYTE OF MANTISSA.
facsgn  = fac+5                 ;SIGN OF FAC (0 OR -1) WHEN UNPACKED.
sgnflg  = $A3                   ;SIGN OF FAC IS PRESERVED BERE BY "FIN".
degree  = sgnflg                ;A COUNT USED BY POLYNOMIALS.
dsctmp  = fac                   ;THIS IS WHERE TEMP DESCS ARE BUILT.
indice  = facmo                 ;INDICE IS SET UP HERE BY "QINT".
bits    = $A4                   ;SOMETHING FOR "SHIFTR" TO USE.
argexp  = $A5                   ;THE FLOATING ARGUMENT (UNPACKED)
argho   = $A6
argmoh  = $A7
argmo   = $A8
arglo   = $A9
argsgn  = $AA
arisgn  = $AB                   ;A SIGN REFLECTING THE RESULT.
facov   = $AC                   ;OVERFLOW BYTE OF THE FAC.
strng1  = arisgn                ;POINTER TO A STRING OR DESCRIPTOR.
fbufpt  = $AD                   ;POINTER INTO FBUFFR USED BY FOUT.
bufptr  = fbufpt                ;POINTER TO BUF USED BY "CRUNCH".
strng2  = fbufpt                ;POINTER TO STRING OR DESC.
polypt  = fbufpt                ;POINTER INTO POLYNOMIAL COEFFICIENTS.
curtol  = fbufpt                ;ABSOLUTE LINEAR INDEX IS FORMED HERE.
prgend  = $AF                   ;the end of the program
; "CHRGET" USING [TXTPTR] AS THE CURRENT TEXT PNTR FETCHES A NEW CHARACTER INTO ACCA AFTER INCREMENTING
; [TXTPTR] AND SETS CONDITION CODES ACCORDING TO WHAT'S IN ACCA.
;	NOT C=	NUMERIC	  ("0" THRU "9")
;	Z=	":" OR END-OF-LINE (A NULL)
; It’s in ROM at INITAT, and copied here to run.
chrget  = $B1
chrgot  = $B7
txtptr  = $B8
qnum    = $BE
rndx    = $C9
hx      = $D0                   ;three pairs of scratch, for lines and shapes
hdx     = $D0
hdy     = $D2
hquad   = $D3
hturn   = $D0                   ;(and a shape’s own use of the same)
hxor    = $D1
hang    = $D2
hside   = $D4
hmain   = $D5
hfracx  = $1E
hfracy  = $1F
hcount  = $1D
herr    = $D4
lock    = $D6                   ;bit 7: whatever’s typed, RUN
onerr   = $D8                   ;bit 7: ONERR’s been said
errtxt  = $DA                   ;(the line first, as programs PEEK at it)
errpos  = $DC
errnum  = $DE
errstk  = $DF
hgrx    = $E0
hgry    = $E2
hmask   = $30
hgrclr  = $E4
hbyte   = $E5
hgrpag  = $E6
hscale  = $E7
hshtab  = $E8
hcoll   = $EA
first   = $F0
speedz  = $F1
trcflg  = $F2
ormask  = $F3                   ;$40 for FLASH
onetxt  = $F4                   ;where ONERR’s GOTO is
onelin  = $F6
remstk  = $F8                   ;the stack as each statement starts
hrot    = $F9
lofbuf  = $FF                   ;THE LOW FAC BUFFER. COPYABLE.
fbuffr  = $0100                 ;BUFFER FOR "FOUT". ON PAGE 1 SO THAT STRING IS NOT COPIED.

; ----- Dispatch tables, reserved words, and error texts -----
        .org $D000
stmdsp: .word end-1, for-1, next-1, data-1, input-1, del-1, dim-1, read-1
        .word gr-1, text-1, prnum-1, innum-1, call-1, plot-1, hlin-1, vlin-1
        .word hgr2-1, hgr-1, hcolor-1, hplot-1, draw-1, xdraw-1, htab-1, home-1
        .word rot-1, scale-1, shload-1, trace-1, notrace-1, normvid-1, inverse-1, flash-1
        .word colour-1, pop-1, vtabs-1, himem-1, lomem-1, onerrs-1, resume-1, recall-1
        .word store-1, speed-1, let-1, goto-1, run-1, if-1, restor-1, amperv-1
        .word gosub-1, return-1, rem-1, stop-1, ongoto-1, fnwait-1, load-1, save-1
        .word def-1, poke-1, print-1, cont-1, list-1, clear-1, get-1, scrath-1
fundsp: .word sgn, int, abs, usrpok, fre, snerr, pdl, pos
        .word sqr, rnd, log, exp, cos, sin, tan, atn
        .word peek, len, str, val, asc, chr, left, right, mid
optab:  .byte 121
        .word faddt-1
        .byte 121
        .word fsubt-1
        .byte 123
        .word fmultt-1
        .byte 123
        .word fdivt-1
        .byte 125
        .word fpwrt-1
        .byte 80
        .word andop-1
        .byte 70
        .word orop-1
negtab: .byte 127
        .word negop-1
nottab: .byte 127
        .word notop-1
ptdorl: .byte 100               ;PRECEDENCE.
        .word dorel-1           ;OPERATOR ADDRESS.
;
; TOKENS FOR RESERVED WORDS ALWAYS HAVE THE MOST
; SIGNIFICANT BIT ON.
; THE LIST OF RESERVED WORDS:
;
reslst: .shift "END"
        .shift "FOR"
        .shift "NEXT"
        .shift "DATA"
        .shift "INPUT"
        .shift "DEL"
        .shift "DIM"
        .shift "READ"
        .shift "GR"
        .shift "TEXT"
        .shift "PR#"
        .shift "IN#"
        .shift "CALL"
        .shift "PLOT"
        .shift "HLIN"
        .shift "VLIN"
        .shift "HGR2"
        .shift "HGR"
        .shift "HCOLOR="
        .shift "HPLOT"
        .shift "DRAW"
        .shift "XDRAW"
        .shift "HTAB"
        .shift "HOME"
        .shift "ROT="
        .shift "SCALE="
        .shift "SHLOAD"
        .shift "TRACE"
        .shift "NOTRACE"
        .shift "NORMAL"
        .shift "INVERSE"
        .shift "FLASH"
        .shift "COLOR="
        .shift "POP"
        .shift "VTAB"
        .shift "HIMEM:"
        .shift "LOMEM:"
        .shift "ONERR"
        .shift "RESUME"
        .shift "RECALL"
        .shift "STORE"
        .shift "SPEED="
        .shift "LET"
        .shift "GOTO"
        .shift "RUN"
        .shift "IF"
        .shift "RESTORE"
        .shift "&"
        .shift "GOSUB"
        .shift "RETURN"
        .shift "REM"
        .shift "STOP"
        .shift "ON"
        .shift "WAIT"
        .shift "LOAD"
        .shift "SAVE"
        .shift "DEF"
        .shift "POKE"
        .shift "PRINT"
        .shift "CONT"
        .shift "LIST"
        .shift "CLEAR"
        .shift "GET"
        .shift "NEW"
        .shift "TAB("
        .shift "TO"
        .shift "FN"
        .shift "SPC("
        .shift "THEN"
        .shift "AT"
        .shift "NOT"
        .shift "STEP"
        .shift "+"
        .shift "-"
        .shift "*"
        .shift "/"
        .shift "^"
        .shift "AND"
        .shift "OR"
        .shift ">"
        .shift "="
        .shift "<"
        .shift "SGN"
        .shift "INT"
        .shift "ABS"
        .shift "USR"
        .shift "FRE"
        .shift "SCRN("
        .shift "PDL"
        .shift "POS"
        .shift "SQR"
        .shift "RND"
        .shift "LOG"
        .shift "EXP"
        .shift "COS"
        .shift "SIN"
        .shift "TAN"
        .shift "ATN"
        .shift "PEEK"
        .shift "LEN"
        .shift "STR$"
        .shift "VAL"
        .shift "ASC"
        .shift "CHR$"
        .shift "LEFT$"
        .shift "RIGHT$"
        .shift "MID$"
        .byte 0                 ;MARKS END OF RESERVED WORD LIST
; Their tokens, as every Applesoft program has them.
endtk   = $80
fortk   = $81
datatk  = $83
colortk = $A0
gototk  = $AB
gosutk  = $B0
remtk   = $B2
printk  = $BA
scratk  = $BF
tabtk   = $C0
totk    = $C1
fntk    = $C2
spctk   = $C3
thentk  = $C4
attk    = $C5
nottk   = $C6
steptk  = $C7
plustk  = $C8
minutk  = $C9
greatk  = $CF
equltk  = $D0
lesstk  = $D1
onefun  = $D2
scrntk  = $D7
lasnum  = $E7                   ;NUMBER OF LAST FUNCTION THAT TAKES ONE ARG
; The messages. How far along each is, is its number: what PEEK(222) gives.
errtab: .shift "NEXT WITHOUT FOR"
errnf   = 0
        .shift "SYNTAX"
errsn   = 16
        .shift "RETURN WITHOUT GOSUB"
errrg   = 22
        .shift "OUT OF DATA"
errod   = 42
        .shift "ILLEGAL QUANTITY"
errfc   = 53
        .shift "OVERFLOW"
errov   = 69
        .shift "OUT OF MEMORY"
errom   = 77
        .shift "UNDEF'D STATEMENT"
errus   = 90
        .shift "BAD SUBSCRIPT"
errbs   = 107
        .shift "REDIM'D ARRAY"
errdd   = 120
        .shift "DIVISION BY ZERO"
errdv0  = 133
        .shift "ILLEGAL DIRECT"
errid   = 149
        .shift "TYPE MISMATCH"
errtm   = 163
        .shift "STRING TOO LONG"
errls   = 176
        .shift "FORMULA TOO COMPLEX"
errst   = 191
        .shift "CAN'T CONTINUE"
errcn   = 210
        .shift "UNDEF'D FUNCTION"
erruf   = 224
errinp  = 254                   ;an INPUT that made no sense
errbrk  = 255                   ;Control-C
err:    .byte " ERROR",7,0
intxt:  .byte " IN ",0
brktxt: .byte 13,"BREAK",7,0
; ----- General storage management routines -----
;
; FIND A "FOR" ENTRY ON THE STACK VIA "VARPNT".
;
forsiz  = 2*addprc+16
fndfor: tsx                     ;LOAD XREG WITH STK PNTR.
        inx                     ;IGNORE ADR(NEWSTT) AND RTS ADDR.
        inx
        inx
        inx
ffloop: lda 257,x               ;GET STACK ENTRY.
        cmp #fortk              ;IS IT A "FOR" TOKEN?
        bne ffrts               ;NO, NO "FOR" LOOPS WITH THIS PNTR.
        lda forpnt+1            ;GET HIGH.
        bne cmpfor
        lda 258,x               ;PNTR IS ZERO, SO ASSUME THIS ONE.
        sta forpnt
        lda 259,x
        sta forpnt+1
cmpfor: cmp 259,x
        bne addfrs              ;NOT THIS ONE.
        lda forpnt              ;GET DOWN.
        cmp 258,x
        beq ffrts               ;WE GOT IT! WE GOT IT!
addfrs: txa
        clc                     ;ADD 16 TO X.
        adc #forsiz
        tax                     ;RESULT BACK INTO X.
        bne ffloop
ffrts:  rts                     ;RETURN TO CALLER.

;
; THIS IS THE BLOCK TRANSFER ROUTINE.
; IT MAKES SPACE BY SHOVING EVERYTHING FORWARD.
;
; ON ENTRY:
; [Y,A]=[HIGHDS]    (FOR REASON).
; [HIGHDS]= DESTINATION OF [HIGH ADDRESS].
; [LOWTR]= LOWEST ADDR TO BE TRANSFERRED.
; [HIGHTR]= HIGHEST ADDR TO BE TRANSFERRED.
;
; A CHECK IS MADE TO ASCERTAIN THAT A REASONABLE
; AMOUNT OF SPACE REMAINS BETWEEN THE BOTTOM
; OF THE STRINGS AND THE HIGHEST LOCATION TRANSFERRED INTO.
;
; ON EXIT:
; [LOWTR] ARE UNCHANGED.
; [HIGHTR]=[LOWTR]-200 OCTAL.
; [HIGHDS]=LOWEST ADDR TRANSFERRED INTO MINUS 200 OCTAL.
;
bltu:   jsr reason              ;ASCERTAIN THAT STRING SPACE WON'T
                                ;BE OVERRUN.
        sta strend
        sty strend+1
bltuc:  sec                     ;PREPARE TO SUBTRACT.
        lda hightr
        sbc lowtr               ;COMPUTE NUMBER OF THINGS TO MOVE.
        sta index               ;SAVE FOR LATER.
        tay
        lda hightr+1
        sbc lowtr+1
        tax                     ;PUT IT IN A COUNTER REGISTER.
        inx                     ;SO THAT COUNTER ALGORITHM WORKS.
        tya                     ;SEE IF LOW PART OF COUNT IS ZERO.
        beq decblt              ;YES, GO START MOVING BLOCKS.
        lda hightr              ;NO, MUST MODIFY BASE ADDR.
        sec
        sbc index               ;BORROW IS OFF SINCE [HIGHTR].GT.[LOWTR].
        sta hightr              ;SAVE MODIFIED BASE ADDR.
        bcs blt1                ;IF NO BORROW, GO SHOVE IT.
        dec hightr+1            ;BORROW IMPLIES SUB 1 FROM HIGH ORDER.
        sec
blt1:   lda highds              ;MOD BASE OF DEST ADDR.
        sbc index
        sta highds
        bcs moren1              ;NO BORROW.
        dec highds+1            ;DECREMENT HIGH ORDER BYTE.
        bcc moren1              ;ALWAYS SKIP.
bltlp:  lda (hightr),y          ;FETCH BYTE TO MOVE
        sta (highds),y          ;MOVE IT IN, MOVE IT OUT.
moren1: dey
        bne bltlp
        lda (hightr),y          ;MOVE LAST OF THE BLOCK.
        sta (highds),y
decblt: dec hightr+1
        dec highds+1            ;START ON NEW BLOCKS.
        dex
        bne moren1
        rts                     ;RETURN TO CALLER.

;
; THIS ROUTINE IS USED TO ASCERTAIN THAT A GIVEN
; NUMBER OF LOCS REMAIN AVAILABLE FOR THE STACK.
;    THE CALL IS:
;	LDAI	NUMBER OF 2-BYTE ENTRIES NEEDED.
;	JSR	GETSTK
;
; THIS ROUTINE MUST BE CALLED BY ANY ROUTINE WHICH PUTS
; AN ARBITRARY AMOUNT OF STUFF ON THE STACK,
; I.E., ANY RECURSIVE ROUTINE LIKE "FRMEVL".
; IT IS ALSO CALLED BY ROUTINES SUCH AS "GOSUB" AND "FOR"
; WHICH MAKE PERMANENT ENTRIES ON THE STACK.
;
; ROUTINES WHICH MERELY USE AND FREE UP THE GUARANTEED
; NUMLEV LOCATIONS NEED NOT CALL THIS.
;
;
; ON EXIT:
;    [A] AND [X] HAVE BEEN MODIFIED.
;
getstk: asl a                   ;MULT [A] BY 2. NB, CLEARS C BIT.
        adc #2*numlev+(3*addprc)+13 ;MAKE SURE 2*NUMLEV+13 LOCS
                                ;(13 BECAUSE OF FBUFFR)
        bcs omerr               ;WILL REMAIN IN STACK.
        sta index
        tsx                     ;GET STACKED.
        cpx index               ;COMPARE.
        bcc omerr               ;IF STACK.LE.INDEX1, OM.
        rts

;
; [Y,A] IS A CERTAIN ADDRESS. "REASON" MAKES SURE
; IT IS LESS THAN [FRETOP].
;
reason: cpy fretop+1
        bcc rearts
        bne trymor              ;GO GARB COLLECT.
        cmp fretop
        bcc rearts
trymor: pha
        ldx #8+addprc           ;IF TEMPF2 HAS ZERO IN BETWEEN.
        tya
reasav: pha
        lda highds-1,x          ;SAVE HIGHDS ON STACK.
        dex
        bpl reasav              ;PUT 8 OF THEM ON STK.
        jsr garba2              ;GO GARB COLLECT.
        ldx #256-8-addprc
reasto: pla
        sta highds+8+addprc,x   ;RESTORE AFTER GARB COLLECT.
        inx
        bmi reasto
        pla
        tay
        pla                     ;RESTORE A AND Y.
        cpy fretop+1            ;COMPARE HIGHS
        bcc rearts
        bne omerr               ;HIGHER IS BAD.
        cmp fretop              ;AND THE LOWS.
        bcs omerr
rearts: rts

; ----- Error handler, ready, terminal input, compactify, new, reinit -----
omerr:  ldx #errom
error:  bit onerr               ;ONERR GOTO’s been said: it’s the program’s to deal with
        bpl errcrd
        jmp handler
errcrd: jsr crdo                ;OUTPUT CRLF.
        jsr outqst              ;PRINT A QUESTION MARK
geterr: lda errtab,x
        pha
        jsr outdo               ;OUTPUT IT.
        inx
        pla                     ;LAST CHAR OF MESSAGE?
        bpl geterr              ;NO. GO GET NEXT AND OUTPUT IT.
        jsr stkini              ;RESET THE STACK AND FLAGS.
        lda #<err               ;GET PNTR TO " ERROR".
        ldy #>err
errfin: jsr strout              ;OUTPUT IT.
        ldy curlin+1
        iny                     ;WAS NUMBER 64000?
        beq ready               ;YES, DON'T TYPE LINE NUMBER.
        jsr inprt
        .org $D43C
ready:  jsr crdo
main:   ldx #255                ;SET DIRECT LINE NUMBER.
        stx curlin+1
        ldx #']'+$80
        jsr inlin2              ;GET A LINE FROM TERMINAL.
        stx txtptr
        sty txtptr+1
        lsr onerr               ;mistakes typed in here are ours to report
        jsr chrget
        tax                     ;SET ZERO FLAG BASED ON [A]
                                ;THIS DISTINGUISHES ":" AND 0
        beq main                ;IF BLANK LINE, GET ANOTHER.
        bcc main1               ;IS A LINE NUMBER. NOT DIRECT.
        jsr crunch              ;COMPACTIFY.
        jmp gone                ;EXECUTE IT.
main1:  jsr linget              ;READ LINE NUMBER INTO "LINNUM".
        jsr crunch
        sty count               ;RETAIN CHARACTER COUNT.
        jsr setvar              ;(the variables go, so LOMEM: does)
        jsr fndlin
        bcc nodel               ;NO MATCH, SO DON'T DELETE.
        jsr delline
nodel:  jsr runc                ;RESET ALL VARIABLE INFO SO GARBAGE
                                ;COLLECTION CAUSED BY REASON WILL WORK
        lda buf                 ;SEE IF ANYTHNG THERE
        beq fini
        clc
        lda vartab
        sta hightr              ;SETUP HIGHTR.
        adc count               ;ADD LENGTH OF LINE TO INSERT.
        sta highds              ;THIS GIVES DEST ADDR.
        ldy vartab+1
        sty hightr+1            ;SAME FOR HIGH ORDERS.
        bcc nodelc
        iny
nodelc: sty highds+1
        jsr bltu
        lda linnum              ;POSITION THE BINARY LINE NUMBER
        ldy linnum+1
        sta buf-2               ;IN FRONT OF BUF
        sty buf-1
        lda strend
        ldy strend+1
        sta vartab
        sty vartab+1
        ldy count
        dey
stolop: lda buf-4,y
        sta (lowtr),y
        dey
        bpl stolop
        bmi fini
        .org $D4F2
;(DOS comes here with a program it’s loaded)
fini:   jsr setend
        jsr runc                ;DO CLEAR & SET UP STACK.
        jsr lnkprg              ;FIX UP PROGRAM LINKS
        jmp main
lnkprg: lda txttab              ;SET [INDEX] TO [TXTTAB].
        ldy txttab+1
        sta index
        sty index+1
        clc
;
; CHEAD GOES THROUGH PROGRAM STORAGE AND FIXES
; UP ALL THE LINKS. THE END OF EACH LINE IS FOUND
; BY SEARCHING FOR THE ZERO AT THE END.
; THE DOUBLE ZERO LINK IS USED TO DETECT THE END OF THE PROGRAM.
;
chead:  ldy #1
        lda (index),y           ;ARRIVED AT DOUBLE ZEROES?
        beq lnkrts
        ldy #4
czloop: iny                     ;THERE IS AT LEAST ONE BYTE.
        lda (index),y
        bne czloop              ;NO, CONTINUE SEARCHING.
        iny                     ;GO ONE BEYOND.
        tya
        adc index
        tax
        ldy #0
        sta (index),y
        lda index+1
        adc #0
        iny
        sta (index),y
        stx index
        sta index+1
        bcc chead               ;ALWAYS BRANCHES.
lnkrts: rts
;
; A line, by the Monitor’s GETLN: into BUF, without its top bits, and with a zero after it.
;
        .org $D52C
inlin:  ldx #128                ;NO PROMPT CHARACTER
inlin2: stx prompt
        jsr cqinln              ;GET A LINE ONTO PAGE 2
        cpx #buflen-1
        bcc gdbufs              ;NOT TOO MANY CHARACTERS
        ldx #buflen-1
        .org $D539
gdbufs: lda #0                  ;PUT A ZERO AT THE END
        sta buf,x
        txa
        beq nochr
lopbht: lda buf-1,x
        and #127
        sta buf-1,x
        dex
        bne lopbht
nochr:  lda #0
        ldx #<(buf-1)           ;POINT AT THE BEGINNING
        ldy #>(buf-1)
        rts
        .org $D553
inchr:  jsr cqinch
        and #127
        rts
;
; ALL "RESERVED" WORDS ARE TRANSLATED INTO SINGLE
; BYTES WITH THE MSB ON. THIS SAVES SPACE AND TIME
; BY ALLOWING FOR TABLE DISPATCH DURING EXECUTION.
; THEREFORE ALL STATEMENTS APPEAR TOGETHER IN THE
; RESERVED WORD LIST IN THE SAME ORDER THEY
; APPEAR IN STMDSP.
;
; Spaces go, but for those in strings, DATA and REM, and words can have them inside. Small letters become
; capitals in the same places.
;
        .org $D559
crunch: bit lock                ;a program that’s not to be looked at: whatever’s typed, it runs
        bmi crunrn
        jmp crunc1
crunrn: pla
        pla
        jmp runit
        .org $D566
runit:  jsr runc                ;(where DOS comes to RUN one)
        jmp newstt
        .org at_crunc1
crunc1: ldx txtptr              ;SET SOURCE POINTER.
        ldy #4                  ;SET DESTINATION OFFSET.
        sty dores               ;ALLOW CRUNCHING.
kloop:  lda bufofs,x
        bit dores               ;(DATA: as it comes, but for quotes)
        bvc cmpspc
        cmp #34
        bne stuffh
strqot: sta endchr
        jmp strng
skipsp: inx
        bne kloop
cmpspc: jsr upper
        cmp #' '                ;IS IT A SPACE TO SAVE?
        beq skipsp              ;no: they go
        cmp #34                 ;QUOTE SIGN?
        beq strqot              ;YES, DO SPECIAL STRING HANDLING.
        cmp #'?'                ;A QMARK?
        bne kloop1
        lda #printk             ;YES, STUFF A "PRINT" TOKEN.
        bne stuffh              ;ALWAYS GO TO STUFFH.
kloop1: cmp #'0'                ;SKIP NUMERICS.
        bcc mustcr
        cmp #60                 ;":" AND ";" ARE ENTERED STRAIGHTAWAY.
        bcc stuffh
mustcr: sty bufptr              ;SAVE BUFFER POINTER.
        lda #<reslst            ;(the list’s longer than an index reaches)
        sta index
        lda #>reslst
        sta index+1
        ldy #0
        sty count               ;ALSO CLEAR COUNT.
        stx txtptr              ;SAVE TEXT POINTER FOR LATER USE.
        dex
respul: inx
rescon: jsr upper
        cmp #' '                ;(a space inside a word)
        beq respul
        sec                     ;PREPARE TO SUBSTARCT.
        sbc (index),y           ;CHARACTERS EQUAL?
        bne resend
        inc index
        bne respul
        inc index+1
        bne respul              ;YES, CONTINUE SEARCH.
resend: cmp #128                ;NO BUT MAYBE THE END IS HERE.
        bne nthis               ;NO, TRULY UNEQUAL.
        ora count
        cmp #attk               ;AT, but not in ATN, nor A TO
        bne getbpt
attest: inx
        jsr upper
        cmp #' '
        beq attest
        cmp #'N'
        beq nthis
        cmp #'O'
        beq nthis
        dex
        lda #attk
getbpt: ldy bufptr              ;GET BUFFER PNTR.
stuffh: inx
        iny
        sta buf-5,y
        lda buf-5,y
        beq crdone              ;NULL IMPLIES END OF LINE.
        sec                     ;PREPARE TO SUBSTARCT.
        sbc #':'                ;IS IT A ":"?
        beq colis               ;YES, ALLOW CRUNCHING AGAIN.
        cmp #datatk-':'         ;IS IT A DATATK?
        bne nodatt              ;NO, SEE IF IT IS REM TOKEN.
colis:  sta dores               ;SETUP FLAG.
nodatt: sec                     ;PREP TO SBCQ
        sbc #remtk-':'          ;REM ONLY STOPS ON NULL.
        beq nodat1
        jmp kloop               ;NO, CONTINUE CRUNCHING.
nodat1: sta endchr              ;REM STOPS ONLY ON NULL, NOT : OR ".
str1:   lda bufofs,x
        beq stuffh              ;YES, END OF LINE, SO DONE.
        cmp endchr              ;END OF GOBBLE?
        beq stuffh              ;YES, DONE WITH STRING.
strng:  iny                     ;INCREMENT BUFFER POINTER.
        sta buf-5,y
        inx
        bne str1                ;PROCESS NEXT CHARACTER.
nthis:  ldx txtptr              ;RESTORE TEXT POINTER.
        inc count               ;INCREMENT RES WORD COUNT.
nthis1: lda (index),y           ;GET RES CHARACTER.
        inc index
        bne nthis2
        inc index+1
nthis2: asl a                   ;END OF ENTRY?
        bcc nthis1
        lda (index),y           ;YES. IS IT THE END?
        bne rescon              ;NO, TRY THE NEXT WORD.
        jsr upper               ;YES, END OF TABLE. GET 1ST CHR.
        jmp getbpt              ;STORE IT AWAY.
crdone: sta buf-3,y             ;SO THAT IF THIS IS A DIR STATEMENT
                                ;ITS END WILL LOOK LIKE END OF PROGRAM.
        dec txtptr+1
        lda #<(buf-1)           ;MAKE TXTPTR POINT TO
        sta txtptr              ;CRUNCHED LINE.
listrt: rts                     ;RETURN TO CALLER.

;
; FNDLIN SEARCHES THE PROGRAM TEXT FOR THE LINE
; WHOSE NUMBER IS PASSED IN "LINNUM".
; THERE ARE TWO POSSIBLE RETURNS:
;
;	1) CARRY SET.
;	   LOWTR POINTS TO THE LINK FIELD IN THE LINE
;	   WHICH IS THE ONE SEARCHED FOR.
;
;	2) CARRY NOT SET.
;	   LINE NOT FOUND. [LOWTR] POINTS TO THE LINE IN THE
;	   PROGRAM GREATER THAN THE ONE SOUGHT AFTER.
;
        .org $D61A
fndlin: lda txttab              ;LOAD [X,A] WITH [TXTTAB]
        ldx txttab+1
fndlnc: ldy #1
        sta lowtr               ;STORE [X,A] INTO LOWTR
        stx lowtr+1
        lda (lowtr),y           ;SEE IF LINK IS 0
        beq flinrt
        iny
        iny
        lda linnum+1            ;COMP HIGH ORDERS OF LINE NUMBERS.
        cmp (lowtr),y
        bcc flnrts              ;NO SUCH LINE NUMBER.
        beq fndlo1
        dey
        bne affrts              ;ALWAYS BRANCH.
fndlo1: lda linnum
        dey
        cmp (lowtr),y           ;COMPARE LOW ORDERS.
        bcc flnrts              ;NO SUCH NUMBER.
        beq flnrts              ;GO TIT.
affrts: dey
        lda (lowtr),y           ;FETCH LINK.
        tax
        dey
        lda (lowtr),y
        bcs fndlnc              ;ALWAYS BRANCHES.
flinrt: clc                     ;C MAY BE HIGH.
flnrts: rts                     ;RETURN TO CALLER.
;
; THE "NEW" COMMAND CLEARS THE PROGRAM TEXT AS WELL
; AS VARIABLE SPACE.
;
        .org $D649
scrath: bne flnrts              ;MAKE SURE THERE IS A TERMINATOR.
scrtch: lda #0                  ;GET A CLEARER.
        sta lock
        tay                     ;SET UP INDEX.
        sta (txttab),y          ;CLEAR	FIRST LINK.
        iny
        sta (txttab),y
        lda txttab
        clc
        adc #2
        sta vartab              ;SETUP [VARTAB].
        lda txttab+1
        adc #0
        sta vartab+1
        jsr setend
        .org $D665
runc:   jsr stxtpt
        lda #0                  ;SET ZERO FLAG
;
; THIS CODE IS FOR THE CLEAR COMMAND.
;
;
; THIS CODE IS FOR THE CLEAR COMMAND.
;
clear:  bne stkrts              ;SYNTAX ERROR IF NO TERMINATOR.
;
; CLEAR INITIALIZES THE VARIABLE AND
; ARRAY SPACE BY RESETING ARYTAB (THE END OF SIMPLE VARIABLE SPACE)
; AND STREND (THE END OF ARRAY STORAGE). IT FALLS INTO "STKINI"
; WHICH RESETS THE STACK. 
;
clearc: lda memsiz              ;FREE UP STRING SPACE.
        ldy memsiz+1
        sta fretop
        sty fretop+1
                                ;CLOSE ALL OPEN FILES.
        lda vartab              ;LIBERATE THE
        ldy vartab+1
        sta arytab              ;VARIABLES AND
        sty arytab+1
        sta strend              ;ARRAYS.
        sty strend+1
fload:  jsr restor              ;RESTORE DATA.
;
; STKINI RESETS THE STACK POINTER ELIMINATING
; GOSUB AND FOR CONTEXT. STRING TEMPORARIES ARE FREED
; UP, SUBFLG IS RESET. CONTINUING IS PROHIBITED.
; AND A DUMMY ENTRY IS LEFT AT THE BOTTOM OF THE STACK SO "FNDFOR" WILL ALWAYS
; FIND A NON-"FOR" ENTRY AT THE BOTTOM OF THE STACK.
;
        .org $D683
stkini: ldx #tempst             ;INITIALIZE STRING TEMPORARIES.
        stx temppt
        pla                     ;SETUP RETURN ADDRESS.
        tay
        pla
        ldx #stkend-257
        txs
        pha
        tya
        pha
        lda #0
        sta oldtxt+1            ;DISALLOWING CONTINUING
        sta subflg              ;ALLOW SUBSCRIPTS.
stkrts: rts
        .org $D697
stxtpt: clc
        lda txttab
        adc #255
        sta txtptr
        lda txttab+1
        adc #255
        sta txtptr+1            ;SETUP TEXT POINTER.
        rts
; ----- The "list" command -----
        .org $D6A5
list:   bcc golst               ;IT IS A DIGIT.
        beq golst               ;IT IS A TERMINATOR.
        cmp #minutk             ;DASH PRECEDING?
        beq golst
        cmp #','
        bne stkrts              ;NO, SO SYNTAX ERROR.
golst:  jsr linget              ;GET LINE NUMBER INTO NUMLIN.
        jsr fndlin              ;FIND LINE .GE. [NUMLIN].
        jsr chrgot              ;GET LAST CHARACTER.
        beq lstend              ;IF END OF LINE, # IS THE END.
        cmp #minutk             ;DASH?
        beq gomore
        cmp #','
        bne stkrts              ;IF NOT, SYNTAX ERROR.
gomore: jsr chrget              ;GET NEXT CHAR.
        jsr linget              ;GET END #.
        bne stkrts              ;IF NOT TERMINATOR, ERROR.
lstend: pla
        pla                     ;GET RID OF "NEWSTT" RTS ADDR.
        lda linnum              ;SEE IF IT WAS EXISTENT.
        ora linnum+1
        bne list4               ;IT WAS TYPED.
        lda #255
        sta linnum
        sta linnum+1            ;MAKE IT HUGE.
list4:  ldy #1
        lda (lowtr),y           ;IS LINK ZERO?
        beq grody               ;YES, GO TO READY.
        jsr iscntc              ;LISTEN FOR CONT-C.
        jsr crdo                ;PRINT CRLF TO START WITH.
        iny
        lda (lowtr),y
        tax
        iny
        lda (lowtr),y           ;GET LINE NUMBER.
        cmp linnum+1            ;SEE IF BEYOND LAST.
        bne tstdun              ;GO DETERMINE RELATION.
        cpx linnum              ;WAS EQUAL SO TEST LOW ORDER.
        beq typlin              ;EQUAL, SO LIST IT.
tstdun: bcs grody               ;IF LINE IS GR THAN LAST, THEN DUNE.
typlin: sty lstpnt
        jsr linprt              ;PRINT AS INT WITHOUT LEADING SPACE.
        lda #' '                ;ALWAYS PRINT SPACE AFTER NUMBER.
prit4:  ldy lstpnt              ;GET POINTER TO LINE BACK.
        and #127
ploop:  jsr lstout              ;PRINT CHAR.
ploop1: iny
        beq grody               ;IF WE HAVE PRINTED 256 CHARACTERS
                                ;THE PROGRAM MUST BE MISFORMATED IN
                                ;MEMORY DUE TO A BAD LOAD OR BAD
                                ;HARDWARE. LET THE GUY RECOVER
        lda (lowtr),y           ;GET NEXT CHAR. IS IT ZERO?
        bne qplop               ;YES. END OF LINE.
        tay
        lda (lowtr),y
        tax
        iny
        lda (lowtr),y
        stx lowtr
        sta lowtr+1
        bne list4               ;BRANCH IF SOMETHING TO LIST.
grody:  jmp ready
                                ;IS IT A TOKEN?
qplop:  bpl ploop               ;NO, HEAD FOR PRINTER.
        sty lstpnt              ;SAVE POINTER TO LINE.
        jsr lsttok
        lda #' '
        bne prit4               ;(always)
        .org $D766
for:    lda #128                ;DON'T RECOGNIZE
        sta subflg              ;SUBSCRIPTED VARIABLES.
        jsr let                 ;READ THE VARIABLE AND ASSIGN IT
                                ;THE CORRECT INITIAL VALUE AND STORE
                                ;A POINTER TO THE VARIABLE IN VARPNT.
        jsr fndfor              ;PNTR IS IN VARPNT, AND FORPNT.
        bne notol               ;IF NO MATCH, DON'T ELIMINATE ANYTHING.
        txa                     ;MAKE IT ARITHMETICAL.
        adc #forsiz-3           ;ELIMINATE ALMOST ALL.
        tax                     ;NOTE C=1, THEN PLA, PLA.
        txs                     ;MANIFEST.
notol:  pla                     ;GET RID OF NEWSTT RETURN ADDRESS
        pla                     ;IN CASE THIS IS A TOTALLY NEW ENTRY.
        lda #8+addprc
        jsr getstk              ;MAKE SURE 16 BYTES ARE AVAILABLE.
        jsr datan               ;GET A COUNT IN [Y] OF THE NUMBER OF
                                ;CHACRACTERS LEFT IN THE "FOR" STATEMENT
                                ;[TXTPTR] IS UNAFFECTED.
        clc                     ;PREP TO ADD.
        tya                     ;SAVE IT FOR PUSHING.
        adc txtptr
        pha
        lda txtptr+1
        adc #0
        pha
        lda curlin+1            ;PUT LINE NUMBER ON STACK.
        pha
        lda curlin
        pha
        lda #totk               ;"TO" IS NECESSARY.
        jsr synchr
        jsr chknum              ;VALUE MUST BE A NUMBER.
        jsr frmnum              ;GET UPPER VALUE INTO FAC.
        lda facsgn              ;PACK FAC.
        ora #127
        and facho
        sta facho               ;SET PACKED SIGN BIT.
        lda #<ldfone
        ldy #>ldfone
        sta index1
        sty index1+1
        jmp forpsh              ;PUT FAC ONTO STACK, PACKED.
ldfone: lda #<fone              ;PUT 1.0 INTO FAC.
        ldy #>fone
        jsr movfm
        jsr chrgot
        cmp #steptk             ;A STEP IS GIVEN?
        bne oneon               ;NO. ASSUME 1.0.
        jsr chrget              ;YES. ADVANCE POINTER.
        jsr frmnum              ;READ THE STEP.
oneon:  jsr sign                ;GET SIGN IN ACCA.
        jsr pushf               ;PUSH FAC ONTO STACK (THRU A).
        lda forpnt+1            ;PUT PNTR TO VARIABLE ON STACK.
        pha
        lda forpnt
        pha
nxtcon: lda #fortk              ;PUT A FORTK ONTO STACK.
        pha
;	BNEA	NEWSTT		;SIMULATE BNE TO NEWSTT. JUST FALL IN.
; ----- New statement fetcher -----
;
; BACK HERE FOR NEW STATEMENT. CHARACTER POINTED TO BY TXTPTR
; IS ":" OR END-OF-LINE. THE ADDRESS OF THIS LOC IS LEFT
; ON THE STACK WHEN A STATEMENT IS EXECUTED SO THAT
; IT CAN MERELY DO A RTS WHEN IT IS DONE.
;
        .org $D7D2
newstt: tsx                     ;(where ONERR and RESUME take the stack back to)
        stx remstk
        jsr iscntc              ;LISTEN FOR CONTROL-C.
        lda txtptr              ;LOOK AT CURRENT CHARACTER.
        ldy txtptr+1
        ldx curlin+1            ;SEE IF IT WAS DIRECT
        inx
        beq dircon
        sta oldtxt              ;SAVE IN CASE OF RESTART BY INPUT.
        sty oldtxt+1
dircon: ldy #0
        lda (txtptr),y
        bne morsts              ;NOT NULL -- CHECK WHAT IT IS
        ldy #2                  ;LOOK AT LINK.
        lda (txtptr),y          ;IS LINK 0?
        clc                     ;CLEAR CARRY FOR ENDCON AND MATH THAT FOLLOWS
        beq gondon              ;YES - RAN OFF THE END.
        iny                     ;PUT LINE NUMBER IN CURLIN.
        lda (txtptr),y
        sta curlin
        iny
        lda (txtptr),y
        sta curlin+1
        tya
        adc txtptr
        sta txtptr
        bcc gone
        inc txtptr+1
        .org $D805
gone:   bit trcflg
        bpl gone1
        jsr trclin
gone1:  jsr chrget              ;GET THE STATEMENT TYPE.
        jsr gone3
        jmp newstt
gondon: jmp endcon
morsts: cmp #':'
        beq gone                ;IF A ":" CONTINUE STATEMENT
snerr1: jmp snerr               ;NEITHER 0 OR ":" SO SYNTAX ERROR
        .org $D828
gone3:  beq iscrts              ;IF TERMINATOR, TRY AGAIN.
                                ;NO NEED TO SET UP CARRY SINCE IT WILL
                                ;BE ON IF NON-NUMERIC AND NUMERICS
                                ;WILL CAUSE A SYNTAX ERROR LIKE THEY SHOULD
gone2:  sbc #endtk              ;" ON ... GOTO AND GOSUB" COME HERE.
        bcc glet
        cmp #scratk-endtk+1
        bcs snerr1              ;SOME RES'D WORD BUT NOT
                                ;A STATEMENT RES'D WORD.
        asl a                   ;MULTIPLY BY TWO.
        tay                     ;MAKE AN INDEX.
        lda stmdsp+1,y
        pha
        lda stmdsp,y
        pha                     ;PUT DISP ADDR ONTO STACK.
        jmp chrget
glet:   jmp let                 ;MUST BE A LET
; ----- Restore,stop,end,continue,clear -----
        .org $D849
restor: sec
        lda txttab
        sbc #1
        ldy txttab+1
        bcs resfin
        dey
resfin: sta datptr              ;READ FINISHES COME TO "RESFIN".
        sty datptr+1
iscrts: rts

                                ;WAS IT A CONTROL-C??
        .org $D858
iscntc: lda kbd                 ;CHECK THE CHARACTER
        cmp #$83
        beq isccap
        rts
isccap: jsr inchr
isbrk:  ldx #errbrk             ;(ONERR can have it)
        bit onerr
        bpl brk1
        jmp handler
brk1:   cmp #3
        .org $D86E
stop:   bcs stopc               ;MAKE [C] NONZERO AS A FLAG.
end:    clc
stopc:  bne contrt              ;RETURN IF NOT CONT-C OR
                                ;IF NO TERMINATOR FOR STOP OR END.
                                ;[C]=0 SO WILL NOT PRINT "BREAK".
        lda txtptr
        ldy txtptr+1
        ldx curlin+1
        inx
        beq diris
        sta oldtxt
        sty oldtxt+1
stpend: lda curlin
        ldy curlin+1
        sta oldlin
        sty oldlin+1
diris:  pla                     ;POP OFF NEWSTT ADDR.
        pla
endcon: lda #<brktxt
        ldy #>brktxt
        bcc gordy               ;CARRY CLEAR SO DON'T PRINT "BREAK".
        jmp errfin
gordy:  jmp ready               ;TYPE "READY".

cont:   bne contrt              ;MAKE SURE THERE IS A TERMINATOR.
        ldx #errcn              ;CONTINUE ERROR.
        ldy oldtxt+1            ;A STORED TXTPTR OF ZERO IS SETUP
                                ;BY STKINI AND INDICATES THERE IS
                                ;NOTHING TO CONTINUE.
        bne *+5                 ;"STOP", "END", TYPING CRLF TO
        jmp error
;"INPUT" AND  ^C SETUP OLDTXT.
        lda oldtxt
        sta txtptr
        sty txtptr+1
        lda oldlin
        ldy oldlin+1
        sta curlin
        sty curlin+1
contrt: rts                     ;RETURN TO CALLER.

; ----- Load and save subroutines -----

                                ;RELINK THE PROGRAM
        .org $D8B0
save:   sec                     ;CALCLUATE PROGRAM SIZE IN POKER
        lda prgend
        sbc txttab
        sta poker
        lda prgend+1
        sbc txttab+1
        sta poker+1
        jsr vartio
        jsr write               ;WRITE PROGRAM SIZE [POKER]
        jsr progio
        jmp write               ;WRITE PROGRAM.
        .org $D8C9
load:   jsr vartio
        jsr readtp              ;READ SIZE OF PROGRAM INTO POKER
        clc
        lda txttab              ;CALCULATE VARTAB FROM SIZE AND
        adc poker               ;TXTTAB
        sta vartab
        lda txttab+1
        adc poker+1
        sta vartab+1
        lda poker+2             ;(bit 7 of the third byte: whatever’s typed, it runs)
        sta lock
        jsr setend
        jsr progio
        jsr readtp              ;READ PROGRAM.
        jmp fini
vartio: ldx #poker
        stx a1l
        ldx #poker+2
        stx a2l
        ldx #0
        stx a1l+1
        stx a2l+1
        stx poker+2             ;(ours aren’t locked)
        rts
progio: lda prgend
        ldy prgend+1
        sta a2l
        sty a2l+1
        lda txttab
        ldy txttab+1
        sta a1l
        sty a1l+1
        rts
; ----- Run,goto,gosub,return -----
run:    bne runlin
        jmp runc                ;IF NO LINE # ARGUMENT.
runlin: jsr clearc              ;CLEAN UP -- RESET THE STACK.
        jmp runc2               ;MUST REPLACE RTS ADDR.
;
; A GOSUB ENTRY ON THE STACK HAS THE FOLLOWING FORMAT:
;
; LOW ADDRESS:
;	THE GOSUTK ONE BYTE
;	THE LINE NUMBER OF THE GOSUB STATEMENT TWO BYTES
;	A POINTER INTO THE TEXT OF THE GOSUB TWO BYTES
;
; HIGH ADDRESS.
;
; TOTAL FIVE BYTES.
;
;
; A GOSUB ENTRY ON THE STACK HAS THE FOLLOWING FORMAT:
;
; LOW ADDRESS:
;	THE GOSUTK ONE BYTE
;	THE LINE NUMBER OF THE GOSUB STATEMENT TWO BYTES
;	A POINTER INTO THE TEXT OF THE GOSUB TWO BYTES
;
; HIGH ADDRESS.
;
; TOTAL FIVE BYTES.
;
gosub:  lda #3
        jsr getstk              ;MAKE SURE THERE IS ROOM.
        lda txtptr+1            ;PUSH ON THE TEXT POINTER.
        pha
        lda txtptr
        pha
        lda curlin+1            ;PUSH ON THE CURRENT LINE NUMBER.
        pha
        lda curlin
        pha
        lda #gosutk
        pha                     ;PUSH ON A GOSUB TOKEN.
runc2:  jsr chrgot              ;GET CHARACTER AND SET CODES FOR LINGET.
        jsr goto                ;USE RTS SCHEME TO "NEWSTT".
        jmp newstt
        .org $D93E
goto:   jsr linget              ;PICK UP THE LINE NUMBER IN "LINNUM".
        jsr remn                ;SKIP TO END OF LINE.
        lda curlin+1
        cmp linnum+1
        bcs luk4it
        tya
        sec
        adc txtptr
        ldx txtptr+1
        bcc lukall
        inx
        bcs lukall              ;ALWAYS GOES.
luk4it: lda txttab
        ldx txttab+1
lukall: jsr fndlnc              ;[X,A] ARE ALL SET UP.
qfound: bcc userr               ;GOTO LINE IS NONEXISTANT.
        lda lowtr
        sbc #1
        sta txtptr
        lda lowtr+1
        sbc #0
        sta txtptr+1
gorts:  rts                     ;PROCESS THE STATEMENT.
;
; "RETURN" RESTORES THE LINE NUMBER AND TEXT PNTR FROM THE STACK
; AND ELIMINATES ALL THE "FOR" ENTRIES IN FRONT OF THE "GOSUB" ENTRY.
;
        .org $D96B
return: bne gorts               ;NO TERMINATOR=BLOW HIM UP.
        ldx #255                ;(POP comes in after this)
retu0:  stx charac
        lda #255
        sta forpnt+1            ;MAKE SURE THE VARIABLE'S PNTR
                                ;NEVER GETS MATCHED.
        jsr fndfor              ;GO PAST ALL THE "FOR" ENTRIES.
        txs
        cmp #gosutk             ;RETURN WITHOUT GOSUB?
        beq retu1
        ldx #errrg
        .byte $2C
userr:  ldx #errus              ;NO MATCH SO "US" ERROR.
        jmp error               ;YES.
snerr2: jmp snerr
retu1:  jmp popret
        .org $D995
data:   jsr datan               ;SKIP TO END OF STATEMENT,
                                ;SINCE WHEN "GOSUB" STUCK THE TEXT  PNTR
                                ;ONTO THE STACK, THE LINE NUMBER ARG
                                ;HADN'T BEEN READ YET.
addon:  tya
        clc
        adc txtptr
        sta txtptr
        bcc remrts
        inc txtptr+1
remrts: rts                     ;"NEWSTT" RTS ADDR IS STILL THERE.

datan:  ldx #':'                ;"DATA" TERMINATES ON ":" AND NULL.
        .byte $2C
remn:   ldx #0                  ;THE ONLY TERMINATOR IS NULL.
        stx charac              ;PRESERVE IT.
        ldy #0                  ;THIS MAKES CHARAC=0 AFTER SWAP.
        sty endchr
exchqt: lda endchr
        ldx charac
        sta charac
        stx endchr
remer:  lda (txtptr),y
        beq remrts              ;NULL ALWAYS TERMINATES.
        cmp endchr              ;IS IT THE OTHER TERMINATOR?
        beq remrts              ;YES, IT'S FINISHED.
        iny                     ;PROGRESS TO NEXT CHARACTER.
        cmp #34                 ;IS IT A QUOTE?
        bne remer               ;NO, JUST CONTINUE.
        beq exchqt              ;YES, TIME TO TRADE.
; ----- "if ... then" code -----
        .org $D9C9
if:     jsr frmevl              ;EVALUATE A FORMULA.
        jsr chrgot              ;GET CURRENT CHARACTER.
        cmp #gototk             ;IS TERMINATING CHARACTER A GOTOTK?
        beq okgoto              ;YES.
        lda #thentk             ;NO, IT MUST BE "THEN".
        jsr synchr
okgoto: lda facexp              ;0=FALSE. ALL OTHERS TRUE.
        bne docond              ;TRUE !
rem:    jsr remn                ;SKIP REST OF STATEMENT.
        beq addon               ;WILL ALWAYS BRANCH.
docond: jsr chrgot              ;TEST CURRENT CHARACTER.
        bcs doco                ;IF A NUMBER, GOTO IT.
        jmp goto
doco:   jmp gone3               ;INTERPRET NEW STATEMENT.
; ----- "on ... go to ..." code -----
        .org $D9EC
ongoto: jsr getbyt              ;GET VALUE IN FACLO.
        pha                     ;SAVE FOR LATER.
        cmp #gosutk             ;AN "ON ... GOSUB" PERHAPS?
        beq onglop              ;YES.
snerr3: cmp #gototk             ;MUST BE "GOTOTK".
        bne snerr2
onglop: dec faclo
        bne onglp1              ;SKIP ANOTHER LINE NUMBER.
        pla                     ;GET DISPATCH CHARACTER.
        jmp gone2
onglp1: jsr chrget              ;ADVANCE AND SET CODES.
        jsr linget
        cmp #44                 ;IS IT A COMMA?
        beq onglop
        pla                     ;REMOVE STACK ENTRY (TOKEN).
ongrts: rts                     ;EITHER END-OF-LINE OR SYNTAX ERROR.
; ----- Linget -- read a line number into linnum -----
;
; "LINGET" READS A LINE NUMBER FROM THE CURRENT TEXT POSITION.
;
; LINE NUMBERS RANGE FROM 0 TO 64000-1.
;
; THE ANSWER IS RETURNED IN "LINNUM".
; "TXTPTR" IS UPDATED TO POINT TO THE TERMINATING CHARCTER
; AND [A] = THE TERMINATING CHARACTER WITH CONDITION
; CODES SET UP TO REFLECT ITS VALUE.
;
        .org $DA0C
linget: ldx #0
        stx linnum              ;INITIALIZE LINE NUMBER TO ZERO.
        stx linnum+1
morlin: bcs ongrts              ;IT IS NOT A DIGIT.
        sbc #'0'-1              ;-1 SINCE C=0.
        sta charac              ;SAVE CHARACTER.
        lda linnum+1
        sta index
        cmp #25                 ;LINE NUMBER WILL BE .LT. 64000?
        bcs snerr3
        lda linnum
        asl a                   ;MULTIPLY BY 10.
        rol index
        asl a
        rol index
        adc linnum
        sta linnum
        lda index
        adc linnum+1
        sta linnum+1
        asl linnum
        rol linnum+1
        lda linnum
        adc charac              ;ADD IN DIGIT.
        sta linnum
        bcc nxtlgc
        inc linnum+1
nxtlgc: jsr chrget
        jmp morlin

; ----- "let" code -----
        .org $DA46
let:    jsr ptrget              ;GET PNTR TO VARIABLE INTO "VARPNT".
        sta forpnt              ;PRESERVE POINTER.
        sty forpnt+1
        lda #equltk             ;"=" IS NECESSARY.
        jsr synchr
        lda intflg              ;SAVE FOR LATER.
        pha
        lda valtyp              ;RETAIN THE VARIABLE'S VALUE TYPE.
        pha
        jsr frmevl              ;GET VALUE OF FORMULA INTO "FAC".
        pla
        rol a                   ;CARRY SET FOR STRING, OFF FOR
                                ;NUMERIC.
        jsr chkval              ;MAKE SURE "VALTYP" MATCHES CARRY.
                                ;AND SET ZERO FLAG FOR NUMERIC.
        bne copstr              ;IF NUMERIC, COPY IT.
copnum: pla                     ;GET NUMBER TYPE.
qintgr: bpl copflt              ;STORE A FLTING NUMBER.
        jsr round               ;ROUND INTEGER.
        jsr ayint               ;MAKE 2-BYTE NUMBER.
        ldy #0
        lda facmo               ;GET HIGH.
        sta (forpnt),y          ;STORE IT.
        iny
        lda faclo               ;GET LOW.
        sta (forpnt),y
        rts
copflt: jmp movvf               ;PUT NUMBER @FORPNT.

copstr: pla                     ;IF STRING, NO INTFLG.
inpcom:
getspt: ldy #2                  ;GET PNTR TO DESCRIPTOR.
        lda (facmo),y
        cmp fretop+1            ;SEE IF IT POINTS INTO STRING SPACE.
        bcc dntcpy              ;IF [FRETOP],GT.[2&3,FACMO], DON'T COPY.
        bne qvaria              ;IT IS LESS.
        dey
        lda (facmo),y
        cmp fretop              ;COMPARE LOW ORDERS.
        bcc dntcpy
qvaria: ldy faclo
        cpy vartab+1            ;IF [VARTAB].GT.[FACMO], DON'T COPY.
        bcc dntcpy
        bne copy                ;IT IS LESS.
        lda facmo
        cmp vartab              ;COMPARE LOW ORDERS.
        bcs copy
dntcpy: lda facmo
        ldy facmo+1
        jmp copyzc
copy:   ldy #0
        lda (facmo),y
        jsr strini              ;GET ROOM TO COPY STRING INTO.
        lda dscpnt              ;GET POINTER TO OLD DESCRIPTOR, SO
        ldy dscpnt+1
        sta strng1              ;MOVINS CAN FIND STRING.
        sty strng1+1
        jsr movins              ;COPY IT.
        lda #<dsctmp            ;GET POINTER TO OLD DESCRIPTOR.
        ldy #>dsctmp
copyzc: sta dscpnt              ;REMEMBER POINTER TO DESCRIPTOR.
        sty dscpnt+1
        jsr fretms              ;FREE UP THE TEMPORARY WITHOUT
                                ;FREEING UP ANY STRING SPACE.
        ldy #0
        lda (dscpnt),y
        sta (forpnt),y
        iny                     ;POINT TO STRING PNTR.
        lda (dscpnt),y
        sta (forpnt),y
        iny
        lda (dscpnt),y
        sta (forpnt),y
        rts
; ----- Print code -----

strdon: jsr strprt
newchr: jsr chrgot              ;REGET LAST CHARACTER.
        .org $DAD5
print:  beq crdo                ;TERMINATOR SO TYPE CRLF.
printc: beq prtrts              ;HERE AFTER SEEING TAB(X) OR , OR ;
                                ;IN WHICH CASE A TERMINATOR DOES NOT
                                ;MEAN TYPE A CRLF BUT JUST RTS.
        cmp #tabtk              ;TAB FUNCTION?
        beq taber               ;YES.
        cmp #spctk              ;SPACE FUNCTION?
        clc
        beq taber
        cmp #44                 ;A COMMA?
        clc
        beq comprt              ;YES.
        cmp #59                 ;A SEMICOLON?
        beq notabr              ;YES.
        jsr frmevl              ;EVALUATE THE FORMULA.
        bit valtyp              ;A STRING?
        bmi strdon              ;YES.
        jsr fout
        jsr strlit              ;BUILD DESCRIPTOR.
        jmp strdon
        .org $DAFB
crdo:   lda #13                 ;X AND Y MUST BE PRESERVED.
        jmp outdo
comprt: jmp comma
prtrts: rts

taber:  php                     ;REMEMBER IF SPC OR TAB FUNCTION.
        jsr gtbytc              ;GET VALUE INTO ACCX.
        cmp #41
        bne snerr4
        plp
        bcc xspac               ;PRINT [X] SPACES.
        dex
        txa
        sbc ch
        bcc notabr              ;NEGATIVE, DON'T PRINT ANY.
        tax
xspac:  inx
xspac2: dex                     ;DECREMENT THE COUNT.
        bne xspac1
notabr: jsr chrget              ;REGET LAST CHARACTER.
        jmp printc              ;DON'T CALL CRDO.
xspac1: jsr outspc
        bne xspac2
;
; PRINT THE STRING POINTED TO BY [Y,A] WHICH ENDS WITH A ZERO.
; IF THE STRING IS BELOW DSCTMP IT WILL BE COPIED INTO STRING SPACE.
;
        .org $DB3A
strout: jsr strlit              ;GET A STRING LITERAL.
;
; PRINT THE STRING WHOSE DESCRIPTOR IS POINTED TO BY FACMO.
;
strprt: jsr frefac              ;RETURN TEMP POINTER.
        tax                     ;PUT COUNT INTO COUNTER.
        ldy #0
        inx                     ;MOVE ONE AHEAD.
strpr2: dex
        beq prtrts              ;ALL DONE.
        lda (index),y           ;PNTR TO ACT STRNG SET BY FREFAC.
        jsr outdo
        iny
        bne strpr2              ;(always: 255 at most)
;
; OUTDO outputs the character in A, with FLASH and SPEED= seen to. NO REGISTERS ARE CHANGED.
;
        .org $DB57
outspc: lda #' '
        .byte $2C
outqst: lda #'?'
        .org $DB5C
outdo:  ora #$80
        cmp #$A0                ;(control characters don’t flash)
        bcc outch
        ora ormask
outch:  jsr cout
        and #$7F
        pha
        lda speedz
        jsr $FCA8               ;WAIT
        pla
        rts
;
; HERE WHEN THE DATA THAT WAS TYPED IN OR IN "DATA" STATEMENTS
; IS IMPROPERLY FORMATTED. FOR "INPUT" WE START AGAIN.
; FOR "READ" WE GIVE A SYNTAX ERROR AT THE DATA LINE.
;
; ----- Input and read code -----
;
; HERE WHEN THE DATA THAT WAS TYPED IN OR IN "DATA" STATEMENTS
; IS IMPROPERLY FORMATTED. FOR "INPUT" WE START AGAIN.
; FOR "READ" WE GIVE A SYNTAX ERROR AT THE DATA LINE.
;
trmnok: lda inpflg
        beq doagin              ;IF INPUT TRY AGAIN.
        bmi getdtl
        ldy #255                ;MAKE IT LOOK DIRECT.
        bne stcurl              ;ALWAYS GOES.
getdtl: lda datlin              ;GET DATA LINE NUMBER.
        ldy datlin+1
stcurl: sta curlin              ;MAKE IT CURRENT LINE.
        sty curlin+1
snerr4: jmp snerr
doagin: bit onerr
        bpl doagi1
        ldx #errinp
        jmp handler
doagi1: lda #<tryagn
        ldy #>tryagn
        jsr strout              ;PRINT "?REENTER".
        lda oldtxt              ;POINT AT START
        ldy oldtxt+1
        sta txtptr              ;OF THIS CURRENT LINE.
        sty txtptr+1
        rts                     ;GO TO "NEWSTT".
        .org $DBA0
get:    jsr errdir              ;DIRECT IS NOT OK.
        ldx #<(buf+1)           ;POINT TO 0.
        ldy #>(buf+1)
        lda #0                  ;TO STUFF AND TO POINT.
        sta buf+1
        lda #64                 ;TURN ON V-BIT.
        bne inpco1              ;DO THE GET.
        .org $DBB2
input:  cmp #34                 ;A QUOTE?
        bne notqti              ;NO MESSAGE.
        jsr strtxt              ;LITERALIZE THE STRING IN TEXT
        lda #59                 ;MUST END WITH SEMICOLON.
        jsr synchr
        jsr strprt              ;PRINT IT OUT.
        jmp getagn
notqti: jsr outqst
getagn: jsr errdir              ;USE COMMON ROUTINE SINCE DEF DIRECT
        lda #44                 ;GET COMMA.
        sta buf-1
        jsr inlin
        lda buf
        cmp #3                  ;Control-C, on its own
        bne inpcon
        jmp isbrk
        .org $DBE2
read:   ldx datptr              ;GET LAST DATA LOCATION.
        ldy datptr+1
        .byte $A9               ;LDAI TYA TO MAKE IT NONZERO.
        tya
        .byte $2C
inpcon: lda #0                  ;SET FLAG THAT THIS IS INPUT
inpco1: sta inpflg              ;STORE THE FLAG.
;
; IN THE PROCESSING OF DATA AND READ STATEMENTS:
; ONE POINTER POINTS TO THE DATA (IE, THE NUMBERS BEING FETCHED)
; AND ANOTHER POINTS TO THE LIST OF VARIABLES.
;
; THE POINTER INTO THE DATA ALWAYS STARTS POINTING TO A
; TERMINATOR -- A , : OR END-OF-LINE.
;
; AT THIS POINT TXTPTR POINTS TO LIST OF VARIABLES AND
; [Y,X] POINTS TO DATA OR INPUT LINE.
;
        stx inpptr
        sty inpptr+1
inloop: jsr ptrget              ;READ VARIABLE LIST.
        sta forpnt              ;SAVE POINTER FOR "LET" STRING STUFFING.
        sty forpnt+1
                                ;RETURNS PNTR TOP VAR IN VARPNT.
        lda txtptr              ;SAVE TEXT PNTR.
        ldy txtptr+1
        sta vartxt
        sty vartxt+1
        ldx inpptr
        ldy inpptr+1
        stx txtptr
        sty txtptr+1
        jsr chrgot              ;GET IT AND SET Z IF TERM.
        bne datbk1
        bit inpflg
        bvc qdata
        jsr inchr
        sta buf                 ;MAKE IT FIRST CHARACTER.
        ldx #<buf-1             ;POINT JUST BEFORE IT.
        ldy #>buf-1
        bne datbk               ;GO PROCESS.
qdata:  bmi datlop              ;SEARCH FOR ANOTHER DATA STATEMENT.
        jsr outqst
        jsr outqst
getnth: jsr inlin               ;GET ANOTHER LINE.
datbk:  stx txtptr              ;SET FOR "CHRGET".
        sty txtptr+1
datbk1: jsr chrget
        bit valtyp              ;GET VALUE TYPE.
        bpl numins              ;INPUT A NUMBER IF NUMERIC.
        bit inpflg              ;GET?
        bvc setqut              ;NO, GO SET QUOTE.
        inx
        stx txtptr
        lda #0                  ;ZERO TERMINATORS.
        sta charac
        beq resetc
setqut: sta charac              ;ASSUME QUOTED STRING.
        cmp #34                 ;TERMINATORS OK?
        beq nowget              ;YES.
        lda #':'                ;SET TERMINATORS TO ":" AND
        sta charac
        lda #44                 ;COMMA.
resetc: clc
nowget: sta endchr
        lda txtptr
        ldy txtptr+1
        adc #0                  ;C IS SET PROPERLY ABOVE.
        bcc nowge1
        iny
nowge1: jsr strlt2              ;MAKE A STRING DESCRIPTOR FOR THE VALUE
                                ;AND COPY IF NECESSARY.
        jsr st2txt              ;SET TEXT POINTER.
        jsr inpcom              ;DO ASSIGNMENT.
        jmp strdn2
numins: tax                     ;(just RETURN, for a number, won’t do)
        bne numin1
        ldx inpflg
        bne numin1
        jmp trmnok
numin1: jsr fin
        lda intflg              ;SET CODES ON FLAG.
        jsr qintgr              ;GO DECIDE ON FLOAT.
strdn2: jsr chrgot              ;READ LAST CHARACTER.
        beq trmok               ;":" OR EOL IS OK.
        cmp #44                 ;A COMMA?
        beq *+5
        jmp trmnok
trmok:  lda txtptr
        ldy txtptr+1
        sta inpptr              ;SAVE FOR MORE READS.
        sty inpptr+1
        lda vartxt
        ldy vartxt+1
        sta txtptr              ;POINT TO VARIABLE LIST.
        sty txtptr+1
        jsr chrgot              ;LOOK AT LAST VARIABLE LIST CHARACTER.
        beq varend              ;THAT'S THE END OF THE LIST.
        jsr chkcom              ;NOT END. CHECK FOR COMMA.
        jmp inloop
;
; SUBROUTINE TO FIND DATA
; THE SEARCH IS MADE BY USING THE EXECUTION CODE FOR DATA TO
; SKIP OVER STATEMENTS. THE START WORD OF EACH STATEMENT
; IS COMPARED WITH "DATATK". EACH NEW LINE NUMBER
; IS STORED IN "DATLIN" SO THAT IF AN ERROR OCCURS
; WHILE READING DATA THE ERROR MESSAGE CAN GIVE THE LINE
; NUMBER OF THE ILL-FORMATTED DATA.
;
datlop: jsr datan               ;SKIP SOME TEXT.
        iny
        tax                     ;END OF LINE?
        bne nowlin              ;SHO AIN'T.
        ldx #errod              ;YES = "NO DATA" ERROR.
        iny
        lda (txtptr),y
        beq errgo5
        iny
        lda (txtptr),y          ;GET HIGH BYTE OF LINE NUMBER.
        sta datlin
        iny
        lda (txtptr),y          ;GET LOW BYTE.
        iny
        sta datlin+1
nowlin: lda (txtptr),y          ;HOW IS IT?
        tax
        jsr addon               ;ADD [Y] TO [TXTPTR].
        cpx #datatk             ;IS IT A "DATA" STATEMENT.
        bne datlop              ;NOT QUITE RIGHT. KEEP LOOKING.
        jmp datbk1              ;THIS IS THE ONE !
varend: lda inpptr              ;PUT AWAY A NEW DATA PNTR MAYBE.
        ldy inpptr+1
        ldx inpflg
        bpl vary0
        jmp resfin
vary0:  ldy #0
        lda (inpptr),y          ;LAST DATA CHR COULD HAVE BEEN
                                ;COMMA OR COLON BUT SHOULD BE NULL.
        beq inprts              ;IT IS NULL.
        lda #<exignt
        ldy #>exignt
        jmp strout              ;TYPE "?EXTRA IGNORED"
inprts: rts                     ;DO NEXT STATEMENT.
exignt: .byte "?EXTRA IGNORED",13,0
tryagn: .byte "?REENTER",13,0
; ----- The next code is the "next code" -----
;
; A "FOR" ENTRY ON THE STACK HAS THE FOLLOWING FORMAT:
;
; LOW ADDRESS
;	TOKEN (FORTK) 1 BYTE
;	A POINTER TO THE LOOP VARIABLE 2 BYTES
;	THE STEP 4+ADDPRC BYTES
;	A BYTE REFLECTING THE SIGN OF THE INCREMENT 1 BYTE
;	THE UPPER VALUE (PACKED) 4+ADDPRC BYTES
;	THE LINE NUMBER OF THE "FOR" STATEMENT 2 BYTES
;	A TEXT POINTER INTO THE "FOR" STATEMENT 2 BYTES
; HIGH ADDRESS
;
; TOTAL 16+2*ADDPRC BYTES.
;
        .org $DCF9
next:   bne getfor
        ldy #0                  ;WITHOUT ARG CALL "FNDFOR" WITH
        beq stxfor              ;[FORPNT]=0.
getfor: jsr ptrget              ;GET A POINTER TO LOOP VARIABLE
stxfor: sta forpnt              ;INTO "FORPNT".
        sty forpnt+1
        jsr fndfor              ;FIND THE MATCHING ENTRY IF ANY.
        beq havfor
        ldx #errnf              ;"NEXT WITHOUT FOR".
errgo5: beq errgo4
havfor: txs                     ;SETUP STACK. CHOP FIRST.
        txa
        clc
        adc #4                  ;POINT TO INCREMENT
        pha                     ;SAVE THIS POINTER TO RESTORE TO [A]
        adc #5+addprc           ;POINT TO UPPER LIMIT
        sta index2              ;SAVE AS INDEX
        pla                     ;RESTORE POINTER TO INCREMENT
        ldy #1                  ;SET HI ADDR OF THING TO MOVE.
        jsr movfm               ;GET QUANTITY INTO THE FAC.
        tsx
        lda 257+7+addprc,x      ;SET SIGN CORRECTLY.
        sta facsgn
        lda forpnt
        ldy forpnt+1
        jsr fadd                ;ADD INC TO LOOP VARIABLE.
        jsr movvf               ;PACK THE FAC INTO MEMORY.
        ldy #1
        jsr fcompn              ;COMPARE FAC WITH UPPER VALUE.
        tsx
        sec
        sbc 257+7+addprc,x      ;SUBTRACT SIGN OF INC FROM SIGN OF
                                ;OF (CURRENT VALUE-FINAL VALUE).
        beq loopdn              ;IF SIGN (FINAL-CURRENT)-SIGN STEP=0
                                ;THEN LOOP IS DONE.
        lda 2*addprc+12+257,x
        sta curlin              ;STORE LINE NUMBER OF "FOR" STATEMENT.
        lda 257+13+(2*addprc),x
        sta curlin+1
        lda 2*addprc+15+257,x
        sta txtptr              ;STORE TEXT PNTR INTO "FOR" STATEMENT.
        lda 2*addprc+14+257,x
        sta txtptr+1
newsgo: jmp newstt              ;PROCESS NEXT STATEMENT.
loopdn: txa
        adc #2*addprc+15        ;ADDS 16 WITH CARRY.
        tax
        txs                     ;NEW STACK PNTR.
        jsr chrgot
        cmp #44                 ;COMMA AT END?
        bne newsgo
        jsr chrget
        jsr getfor              ;DO NEXT BUT DON'T ALLOW BLANK VARIABLE
                                ;PNTR. [VARPNT] IS THE STK PNTR WHICH
                                ;NEVER MATCHES ANY POINTER.
                                ;JSR TO PUT ON DUMMY NEWSTT ADDR.
        jmp frmnum
; ----- Formula evaluation code -----
;
; THESE ROUTINES CHECK FOR CERTAIN "VALTYP".
; [C] IS NOT PRESERVED.
;
        .org $DD67
frmnum: jsr frmevl
chknum: clc
        .byte $24
chkstr: sec                     ;SET CARRY.
chkval: bit valtyp              ;WILL NOT F UP "VALTYP".
        bmi docstr
        bcs chkerr
chkok:  rts
docstr: bcs chkok
chkerr: ldx #errtm
errgo4: jmp error
;
; THE FORMULA EVALUATOR STARTS WITH
; [TXTPTR] POINTING TO THE FIRST CHARACTER OF THE FORMULA.
; AT THE END [TXTPTR] POINTS TO THE TERMINATOR.
; THE RESULT IS LEFT IN THE FAC.
; ON RETURN [A] DOES NOT REFLECT THE TERMINATOR.
;
; THE FORMULA EVALUATOR USES THE OPERATOR LIST (OPTAB)
; TO DETERMINE PRECEDENCE AND DISPATCH ADDRESSES FOR 
; EACH OPERATOR.
; A TEMPORARY RESULT ON THE STACK HAS THE FOLLOWING FORMAT.
;	THE ADDRESS OF THE OPERATOR ROUTINE.
;	THE FLOATING POINT TEMPORARY RESULT.
;	THE PRECEDENCE OF THE OPERATOR.
;
        .org $DD7B
frmevl: ldx txtptr
        bne frmev1
        dec txtptr+1
frmev1: dec txtptr
        ldx #0                  ;INITIAL DUMMY PRECEDENCE IS 0.
        .byte $24
lpoper: pha                     ;SAVE LOW PRECEDENCE. (MASK.)
        txa
        pha                     ;SAVE HIGH PRECEDENCE.
        lda #1
        jsr getstk              ;MAKE SURE THERE IS ROOM FOR
                                ;RECURSIVE CALLS.
        jsr eval                ;EVALUATE SOMETHING.
        lda #0                  ;PREPARE TO BUILD MASK MAYBE.
        sta opmask
tstop:  jsr chrgot              ;REGET LAST CHARACTER.
loprel: sec                     ;PREP TO SUBTRACT.
        sbc #greatk             ;IS CURRENT CHARACTER A RELATION?
        bcc endrel              ;NO. RELATIONS ALL THROUGH.
        cmp #lesstk-greatk+1    ;REALLY RELATIONAL?
        bcs endrel              ;NO -- JUST BIG.
        cmp #1                  ;RESET CARRY FOR ZERO ONLY.
        rol a                   ;0 TO 1, 1 TO 2, 2 TO 4.
        eor #1
        eor opmask              ;BRING IN THE OLD BITS.
        cmp opmask              ;MAKE SURE THE NEW MASK IS BIGGER.
        bcc snerr5              ;SYNTAX ERROR. BECAUSE TWO OF THE SAME.
        sta opmask              ;SAVE MASK.
        jsr chrget
        jmp loprel              ;GET THE NEXT CANDIDATE.
endrel: ldx opmask              ;WERE THERE ANY?
        bne finrel              ;YES, HANDLE AS SPECIAL OP.
        bcs qop                 ;NOT AN OPERATOR.
        adc #greatk-plustk
        bcc qop                 ;NOT AN OPERATOR.
        adc valtyp              ;[C]=1.
        bne *+5                 ;ONLY IF [A]=0 AND [VALTYP]=-1 (A STR).
        jmp cat
        adc #$FF                ;GET BACK ORIGINAL [A].
        sta index1
        asl a                   ;MULTIPLY BY 2.
        adc index1              ;BY THREE.
        tay                     ;SET UP FOR LATER.
qprec:  pla                     ;GET PREVIOUS PRECEDENCE.
        cmp optab,y             ;IS OLD PRECEDENCE GREATER OR EQUAL?
        bcs qchnum              ;YES, GO OPERATE.
        jsr chknum              ;CAN'T BE STRING HERE.
doprec: pha                     ;SAVE OLD PRECEDENCE.
negprc: jsr dopre1              ;SET A RETURN ADDRESS FOR OP.
        pla                     ;PULL OFF PREVIOUS PRECEDENCE.
        ldy opptr               ;GET POINTER TO OP.
        bpl qprec1              ;THAT'S A REAL OPERATOR.
        tax                     ;DONE ?
        beq qopgo               ;DONE !
        bne pulstk
finrel: lsr valtyp              ;GET VALUE TYPE INTO "C".
        txa
        rol a                   ;PUT VALTYP INTO LOW ORDER BIT OF MASK.
        ldx txtptr              ;DECREMENT TEXT POINTER.
        bne finre2
        dec txtptr+1
finre2: dec txtptr
        ldy #ptdorl-optab       ;MAKE [YREG] POINT AT OPERATOR ENTRY.
        sta opmask              ;SAVE THE OPERATION MASK.
        bne qprec               ;SAVE IT ALL. BR ALWAYS.
                                ;NOTE B7(VALTYP)=0 SO CHKNUM CALL IS OK.
qprec1: cmp optab,y             ;LAST PRECEDENCE IS GREATER?
        bcs pulstk              ;YES, GO OPERATE.
        bcc doprec              ;NO SAVE ARGUMENT AND GET OTHER OPERAND.
dopre1: lda optab+2,y
        pha                     ;DISP ADDR GOES ONTO STACK.
        lda optab+1,y
        pha
        jsr pushf1              ;SAVE FAC ON STACK UNPACKED.
        lda opmask              ;[ACCA] MAY BE MASK FOR REL.
        jmp lpoper
snerr5: jmp snerr               ;GO TO AN ERROR.
pushf1: lda facsgn
        ldx optab,y             ;GET HIGH PRECEDENCE.
pushf:  tay                     ;GET POINTER INTO STACK.
        pla
        sta index1
        inc index1
        pla
        sta index1+1
        tya
                                ;STORE FAC ON STACK UNPACKED.
        pha                     ;START WITH SIGN SET UP.
forpsh: jsr round               ;PUT ROUNDED FAC ON STACK.
        lda faclo               ;ENTRY POINT TO SKIP STORING SIGN.
        pha
        lda facmo
        pha
        lda facmoh
        pha
        lda facho
        pha
        lda facexp
        pha
        jmp (index1)            ;RETURN.
qop:    ldy #255
        pla                     ;GET HIGH PRECEDENCE OF LAST OP.
qopgo:  beq qoprts              ;DONE !
qchnum: cmp #100                ;RELATIONAL OPERATOR?
        beq unpstk              ;YES, DON'T CHECK OPERAND.
        jsr chknum              ;MUST BE NUMBER.
unpstk: sty opptr               ;SAVE OPERATOR'S POINTER FOR NEXT TIME.
pulstk: pla                     ;GET MASK FOR REL OP IF IT IS ONE.
        lsr a                   ;SETUP [C] FOR DOREL'S "CHKVAL".
        sta domask              ;SAVE FOR "DOCMP".
        pla                     ;UNPACK STACK INTO ARG.
        sta argexp
        pla
        sta argho
        pla
        sta argmoh
        pla
        sta argmo
        pla
        sta arglo
        pla
        sta argsgn
        eor facsgn              ;GET PROBABLE RESULT SIGN.
        sta arisgn              ;ARITHMETIC SIGN. USED BY
                                ;ADD, SUB, MULT, DIV.
qoprts: lda facexp              ;GET IT AND SET CODES.
unprts: rts                     ;RETURN.

eval:   lda #0                  ;ASSUME VALUE WILL BE NUMERIC.
        sta valtyp
eval0:  jsr chrget              ;GET A CHARACTER.
        bcs eval2
eval1:  jmp fin                 ;IT IS A NUMBER.
eval2:  jsr isletc              ;VARIABLE NAME?
        bcs isvar               ;YES.

qdot:   cmp #'.'                ;LEADING CHARACTER OF CONSTANT?
        beq eval1
        cmp #minutk             ;NEGATION?
        beq domin               ;SHO IS.
        cmp #plustk
        beq eval0
        cmp #34                 ;A QUOTE? A STRING?
        bne eval3
strtxt: lda txtptr
        ldy txtptr+1
        adc #0                  ;TO INC, ADD C=1.
        bcc strtx2
        iny
strtx2: jsr strlit              ;YES. GO PROCESS IT.
        jmp st2txt
eval3:  cmp #nottk              ;CHECK FOR "NOT" OPERATOR.
        bne eval4
        ldy #nottab-optab       ;"NOT" HAS PRECEDENCE 90.
        bne gonprc              ;GO DO ITS EVALUATION.

eval4:  cmp #fntk               ;USER-DEFINED FUNCTION?
        bne *+5
        jmp fndoer
        cmp #scrntk
        bne eval5
        jmp scrnf
eval5:  cmp #onefun             ;A FUNCTION NAME?
        bcc parchk              ;FUNCTIONS ARE THE HIGHEST NUMBERED
        jmp isfun               ;CHARACTERS SO NO NEED TO CHECK
                                ;AN UPPER-BOUND.
        .org $DEB2
parchk: jsr chkopn              ;ONLY POSSIBILITY LEFT IS
        jsr frmevl              ;A FORMULA IN PARENTHESIS.
                                ;RECURSIVELY EVALUATE THE FORMULA.
chkcls: lda #41                 ;CHECK FOR A RIGHT PARENTHESE
        .byte $2C
chkopn: lda #40
        .byte $2C
chkcom: lda #44
;
; "SYNCHK" LOOKS AT THE CURRENT CHARACTER TO MAKE SURE IT
; IS THE SPECIFIC THING LOADED INTO ACCA JUST BEFORE THE CALL TO
; "SYNCHK". IF NOT, IT CALLS THE "SYNTAX ERROR" ROUTINE.
; OTHERWISE IT GOBBLES THE NEXT CHAR AND RETURNS,
;
; [A]=NEW CHAR AND TXTPTR IS ADVANCED BY "CHRGET".
;
synchr: ldy #0
        cmp (txtptr),y          ;CHARACTERS EQUAL?
        bne snerr
chrgo5: jmp chrget
snerr:  ldx #errsn              ;"SYNTAX ERROR"
        jmp error
domin:  ldy #negtab-optab       ;A PRECEDENCE BELOW "^".
gonprc: pla                     ;GET RID OF RTS ADDR.
        pla
        jmp negprc              ;EVALUTE FOR NEGATION.

isvar:  jsr ptrget              ;GET A PNTR TO VARIABLE.
isvret: sta facmo
        sty facmo+1
                                ;CHECK TIME,TIME$,STATUS.
        ldx valtyp
        beq gooo                ;THE STRING IS SET UP.
        ldx #0
        stx facov

strrts: rts
gooo:
        ldx intflg
        bpl gooooo
        ldy #0
        lda (facmo),y           ;FETCH HIGH.
        tax
        iny
        lda (facmo),y
        tay                     ;PUT LOW IN Y.
        txa                     ;GET HIGH IN A.
        jmp givayf              ;FLOAT AND RETURN.
gooooo:

qstatv:
        jmp movfm               ;MOVE ACTUAL VALUE IN.
                                ;AND RETURN.

isfun:  asl a                   ;MULTIPLY BY TWO.
        pha
        tax
        jsr chrget              ;SET UP FOR SYNCHK.
        cpx #2*lasnum-256+1     ;IS IT PAST "LASNUM"?
        bcc oknorm              ;NO, MUST BE NORMAL FUNCTION.
;
; MOST FUNCTIONS TAKE A SINGLE ARGUMENT.
; THE RETURN ADDRESS OF THESE FUNCTIONS IS "CHKNUM"
; WHICH ASCERTAINS THAT [VALTYP]=0  (NUMERIC).
; NORMAL FUNCTIONS THAT RETURN STRING RESULTS
; (E.G., CHR$) MUST POP OFF THAT RETURN ADDR AND
; RETURN DIRECTLY TO "FRMEVL".
;
; THE SO-CALLED "FUNNY" FUNCTIONS CAN TAKE MORE THAN ONE ARGUMENT,
; THE FIRST OF WHICH MUST BE STRING AND THE SECOND OF WHICH
; MUST BE A NUMBER BETWEEN 0 AND 255.
; THE CLOSED PARENTHESIS MUST BE CHECKED AND RETURN IS DIRECTLY
; TO "FRMEVL" WITH THE TEXT PNTR POINTING BEYOND THE ")".
; THE POINTER TO THE DESCRIPTOR OF THE STRING ARGUMENT
; IS STORED ON THE STACK UNDERNEATH THE VALUE OF THE
; INTEGER ARGUMENT.
;
        jsr chkopn              ;CHECK FOR AN OPEN PARENTHESE
        jsr frmevl              ;EAT OPEN PAREN AND FIRST ARG.
        jsr chkcom              ;TWO ARGS SO COMMA MUST DELIMIT.
        jsr chkstr              ;MAKE SURE FIRST WAS STRING.
        pla                     ;GET FUNCTION NUMBER.
        tax
        lda facmo+1             ;SAVE POINTER AT STRING DESCRIPTOR
        pha
        lda facmo
        pha
        txa
        pha                     ;RESAVE FUNCTION NUMBER.
                                ;THIS MUST BE ON STACK SINCE RECURSIVE.
        jsr getbyt              ;[X]=VALUE OF FORMULA.
        pla                     ;GET FUNCTION NUMBER.
        tay
        txa
        pha
        jmp fingo               ;DISPATCH TO FUNCTION.
oknorm: jsr parchk              ;READ A FORMULA SURROUNDED BY PARENS.
        pla                     ;GET DISPATCH FUNCTION.
        tay
fingo:  lda fundsp-2*onefun+256,y ;MODIFY DISPATCH ADDRESS.
        sta jmper+1
        lda fundsp-2*onefun+257,y
        sta jmper+2
        jsr jmper               ;DISPATCH!
                                ;STRING FUNCTIONS REMOVE THIS RET ADDR.
        jmp chknum              ;CHECK IT FOR NUMERICNESS AND RETURN.

notop:  lda facexp              ;(NOT 0’s 1, and NOT anything else is 0)
        beq gotone
gotzer: lda #0
        .byte $2C
gotone: lda #1
        jmp float
orop:   lda argexp
        ora facexp
        bne gotone
        beq gotzer
andop:  lda argexp
        beq gotzer
        lda facexp
        bne gotone
        beq gotzer
;
; TIME TO PERFORM A RELATIONAL OPERATOR.
; [DOMASK] CONTAINS THE BITS AS TO WHICH RELATIONAL
; OPERATOR IT WAS. CARRY BIT ON=STRING COMPARE.
;
dorel:  jsr chkval              ;CHECK FOR MATCH.
        bcs strcmp              ;IT IS A STRING.
        lda argsgn              ;PACK ARG FOR FCOMP.
        ora #127
        and argho
        sta argho
        lda #<argexp
        ldy #>argexp
        jsr fcomp
        tax
        jmp qcomp
strcmp: lda #0                  ;RESULT WILL BE NUMERIC.
        sta valtyp
        dec opmask              ;TURN OFF VALTYP WHICH WAS STRING.
        jsr frefac              ;FREE THE FACLO STRING.
        sta dsctmp              ;SAVE FOR LATER.
        stx dsctmp+1
        sty dsctmp+1+1
        lda argmo               ;GET POINTER TO OTHER STRING.
        ldy argmo+1
        jsr fretmp              ;FREES FIRST DESC POINTER.
        stx argmo
        sty argmo+1
        tax                     ;COPY COUNT INTO X.
        sec
        sbc dsctmp              ;WHICH IS GREATER. IF 0, ALL SET UP.
        beq stasgn              ;JUST PUT SIGN OF DIFFERENCE AWAY.
        lda #1
        bcc stasgn              ;SIGN IS POSITIVE.
        ldx dsctmp              ;LENGTH OF FAC IS SHORTER.
        lda #$FF                ;GET A MINUS 1 FOR NEGATIVES.
stasgn: sta facsgn              ;KEEP FOR LATER.
        ldy #255                ;SET POINTER TO FIRST STRING. (ARG.)
        inx                     ;TO LOOP PROPERLY.
nxtcmp: iny
        dex                     ;ANY CHARACTERS LEFT TO COMPARE?
        bne getcmp              ;NOT DONE YET.
        ldx facsgn              ;USE SIGN OF LENGTH DIFFERENCE
                                ;SINCE ALL CHARACTERS ARE THE SAME.
qcomp:  bmi docmp               ;C IS ALWAYS SET THEN.
        clc
        bcc docmp               ;ALWAYS BRANCH.
getcmp: lda (argmo),y           ;GET NEXT CHAR TO COMPARE.
        cmp (dsctmp+1),y        ;SAME?
        beq nxtcmp              ;YEP. TRY FURTHER.
        ldx #$FF                ;SET A POSITIVE DIFFERENCE.
        bcs docmp               ;PUT STACK BACK TOGETHER.
        ldx #1                  ;SET A NEGATIVE DIFFERENCE.
docmp:  inx                     ;-1 TO 1, 0 TO 2, 1 TO 4.
        txa
        rol a
        and domask
        beq goflot
        lda #1                  ;MAP 0 TO 0. ALL OTHERS TO 1.
goflot: jmp float               ;FLOAT THE ONE-BYTE RESULT INTO FAC.
        .org $DFCD
pdl:    jsr conint
        jsr pread
        jmp sngflt

; ----- Dimension and variable searching -----
;
; THE "DIM" CODE SETS [DIMFLG] AND THEN FALLS INTO THE VARIABLE SEARCH
; ROUTINE, WHICH LOOKS AT DIMFLG AT THREE DIFFERENT POINTS.
;	1) IF AN ENTRY IS FOUND, "DIMFLG" BEING ON INDICATES
;		A "DOUBLY" DIMENSIONED VARIABLE.
;	2) WHEN A NEW ENTRY IS BEING BUILT "DIMFLG" BEING ON
;		INDICTAES THE INDICES SHOULD BE USED FOR THE
;		SIZE OF EACH INDEX. OTHERWISE THE DEFAULT OF TEN
;		IS USED.
;	3) WHEN THE BUILD ENTRY CODE FINISHES, ONLY IF "DIMFLG" IS OFF
;		WILL INDEXING BE DONE.
;
        .org $DFD6
dim3:   jsr chkcom              ;MUST BE A COMMA
dim:    tax                     ;SET [ACCX] NONZERO.
                                ;[ACCA] MUST BE NONZERO TO WORK RIGHT.
dim1:   jsr ptrgt1
dimcon: jsr chrgot              ;GET LAST CHARACTER.
        bne dim3
        rts
;
; ROUTINE TO READ THE VARIABLE NAME AT THE CURRENT TEXT POSITION
; AND  PUT A POINTER TO ITS VALUE IN VARPNT. [TXTPTR]
; POINTS TO THE TERMINATING CHARCTER.. NOT THAT EVALUATING SUBSCRIPTS
; IN A VARIABLE NAME CAN CAUSE RECURSIVE CALLS TO "PTRGET" SO AT
; THAT POINT ALL VALUES MUST BE STORED ON THE STACK.
;
        .org $DFE3
ptrget: ldx #0                  ;MAKE [ACCX]=0.
        jsr chrgot              ;RETRIEVE LAST CHARACTER.
ptrgt1: stx dimflg              ;STORE FLAG AWAY.
ptrgt2: sta varnam
        jsr chrgot              ;GET CURRENT CHARACTER
                                ;MAYBE WITH FUNCTION BIT OFF.
        ldx #0                  ;ASSUME NO SECOND CHARACTER.
        stx valtyp              ;DEFAULT IS NUMERIC.
        stx intflg              ;ASSUME FLOATING.
        jsr isletc              ;CHECK FOR LETTER.
        bcs ptrgt3              ;MUST HAVE A LETTER.
interr: jmp snerr
        .org $E000
        jmp cold                ;Control-B’s way in, and DOS’s
        jmp ready               ;Control-C’s
namrts: rts
ptrgt3:
        jsr chrget              ;GET FOLLOWING CHARACTER.
        bcc issec               ;CARRY RESET BY CHRGET IF NUMERIC.
        jsr isletc              ;SET CARRY IF NOT ALPHABETIC.
        bcc nosec               ;ALLOW ALPHABETICS.
issec:  tax                     ;IT IS A NUMBER -- SAVE IN ACCX.
eatem:  jsr chrget              ;LOOK AT NEXT CHARACTER.
        bcc eatem               ;SKIP NUMERICS.
        jsr isletc
        bcs eatem               ;SKIP ALPHABETICS.
nosec:  cmp #'$'                ;IS IT A STRING?
        bne notstr              ;IF NOT, [VALTYP]=0.
        lda #$FF                ;SET [VALTYP]=255 (STRING !).
        sta valtyp
        bne turnon              ;ALWAYS GOES.
notstr: cmp #'%'                ;INTEGER VARIABLE?
        bne strnam              ;NO.
        lda subflg
        bmi interr
        lda #128
        sta intflg              ;SET FLAG.
        ora varnam              ;TURN ON BOTH HIGH BITS.
        sta varnam
turnon: txa
        ora #128                ;TURN ON MSB OF SECOND CHARACTER.
        tax
        jsr chrget              ;GET CHARACTER AFTER $.

strnam: stx varnam+1            ;STORE AWAY SECOND CHARACTER.
        ldx subflg              ;(only the name’s wanted, by STORE and RECALL)
        cpx #$40
        beq namrts
        sec
        ora subflg              ;ADD FLAG WHETHER TO ALLOW ARRAYS.
        sbc #40                 ;(CHECK FOR "(") WON'T MATCH IF SUBFLG SET.
        bne *+5
        jmp isary               ;IT IS!
        lda #0                  ;ALLOW SUBSCRIPTS AGAIN.
        sta subflg
        lda vartab              ;PLACE TO START SEARCH.
        ldx vartab+1
        ldy #0
stxfnd: stx lowtr+1
lopfnd: sta lowtr
        cpx arytab+1            ;AT END OF TABLE YET?
        bne lopfn
        cmp arytab
        beq notfns              ;YES. WE COULDN'T FIND IT.
lopfn:  lda varnam
        cmp (lowtr),y           ;COMPARE HIGH ORDERS.
        bne notit               ;NO COMPARISON.
        lda varnam+1
        iny
        cmp (lowtr),y           ;AND THE LOW PART?
        beq finptr              ;THAT'S IT ! THAT'S IT !
        dey
notit:  clc
        lda lowtr
        adc #6+addprc           ;MAKES NO DIF AMONG TYPES.
        bcc lopfnd
        inx
        bne stxfnd              ;ALWAYS BRANCHES.

;
; TEST FOR A LETTER.	/ CARRY OFF= NOT A LETTER.
;			  CARRY ON= A LETTER.
;
        .org $E07D
isletc: cmp #'A'
        bcc islrts              ;IF LESS THAN "A", RET.
        sbc #'Z'+1
        sec
        sbc #256-'Z'-1          ;RESET CARRY IF [A] .GT. "Z".
islrts: rts                     ;RETURN TO CALLER.

notfns: pla                     ;CHECK WHO'S CALLING.
        pha                     ;RESTORE IT.
        cmp #isvret-1-(isvret-1)/256*256 ;IS EVAL CALLING?
        bne notevl              ;NO, CARRY ON.
        tsx
        lda 258,x
        cmp #((isvret-1)/256)
        bne notevl
ldzr:   lda #<zero              ;SET UP PNTR TO SIMULATED ZERO.
        ldy #>zero
        rts                     ;FOR STRINGS OR NUMERIC.
                                ;AND FOR INTEGERS TOO.
notevl:

qstavr:

varok:  lda arytab
        ldy arytab+1
        sta lowtr               ;LOWEST THING TO MOVE.
        sty lowtr+1
        lda strend              ;GET HIGHEST ADDR TO MOVE.
        ldy strend+1
        sta hightr
        sty hightr+1
        clc
        adc #6+addprc
        bcc noteve
        iny
noteve: sta highds              ;PLACE TO STUFF IT.
        sty highds+1
        jsr bltu                ;MOVE IT ALL.
                                ;NOTE [Y,A] HAS [HIGHDS] FOR REASON.
        lda highds              ;AND SET UP
        ldy highds+1
        iny
        sta arytab              ;NEW START OF ARRAY TABLE.
        sty arytab+1
        ldy #0                  ;GET ADDR OF VARIABLE ENTRY.
        lda varnam
        sta (lowtr),y
        iny
        lda varnam+1
        sta (lowtr),y           ;STORE NAME OF VARIABLE.
        lda #0
        iny
        sta (lowtr),y
        iny
        sta (lowtr),y
        iny
        sta (lowtr),y
        iny
        sta (lowtr),y           ;FOURTH ZERO FOR DEF FUNC.
        iny
        sta (lowtr),y
finptr: lda lowtr
        clc
        adc #2
        ldy lowtr+1
        bcc finnow
        iny
finnow: sta varpnt              ;THIS IS IT.
        sty varpnt+1
        rts
; ----- Multiple dimension code -----
fmaptr: lda count
        asl a
        adc #5                  ;POINT TO ENTRIES. C CLR'D BY ASL.
        adc lowtr
        ldy lowtr+1
        bcc jsrgm
        iny
jsrgm:  sta arypnt
        sty arypnt+1
        rts

;
; INTIDX READS A FORMULA FROM THE CURRENT POSITION AND
; TURNS IT INTO A POSITIVE INTEGER
; LEAVING THE RESULT IN FACMO&LO. NEGATIVE ARGUMENTS
; ARE NOT ALLOWED.
;
intidx: jsr chrget
        jsr frmevl              ;GET A NUMBER
posint: jsr chknum
        lda facsgn
        bmi nonono              ;IF NEGATIVE, BLOW HIM OUT.
        jmp ayint
        .org $E10C
ayint:  lda facexp
        cmp #144                ;FAC .GT. 32767?
        bcc qintgo
        lda #<n32768            ;GET ADDR OF -32768.
        ldy #>n32768
        jsr fcomp               ;SEE IF FAC=[[Y,A]].
nonono: bne fcerr               ;NO, FAC IS TOO BIG.
qintgo: jmp qint                ;GO TO QINT AND SHOVE IT.
;
; FORMAT OF ARRAYS IN CORE.
;
; DESCRIPTOR:
;	LOWBYTE = FIRST CHARACTER.
;	HIGHBYTE = SECOND CHARACTER (200 BIT IS STRING FLAG).
; LENGTH OF ARRAY IN CORE IN BYTES (INCLUDES EVERYTHING).
; NUMBER OF DIMENSIONS.
; FOR EACH DIMENSION STARTING WITH THE FIRST A LIST
; (2 BYTES EACH) OF THE MAX INDICE+1
; THE VALUES
;
isary:  lda dimflg
        ora intflg
        pha                     ;SAVE [DIMFLG] FOR RECURSION.
        lda valtyp
        pha                     ;SAVE [VALTYP] FOR RECURSION.
        ldy #0                  ;SET NUMBER OF DIMENSIONS TO ZERO.
indlop: tya                     ;SAVE NUMBER OF DIMS.
        pha
        lda varnam+1            ;SAVE LOOKS.
        pha
        lda varnam
        pha
        jsr intidx              ;EVALUATE INDICE INTO FACMO&LO.
        pla                     ;GET BACK ALL... WE'RE HOME.
        sta varnam
        pla
        sta varnam+1
        pla                     ;(# OF DIMS).
        tay
        tsx
        lda 258,x
        pha                     ;PUSH DIMFLG AND VALTYP FURTHER.
        lda 257,x
        pha
        lda indice              ;PUT INDICE ONTO STACK.
        sta 258,x               ;UNDER DIMFLG AND VALTYP.
        lda indice+1
        sta 257,x
        iny                     ;INCREMENT # OF DIMS.
        jsr chrgot              ;GET TERMINATING CHARACTER.
        cmp #44                 ;A COMMA?
        beq indlop              ;YES.
        sty count               ;SAVE COUNT OF DIMS.
        jsr chkcls              ;MUST BE CLOSED PAREN.
        pla
        sta valtyp              ;GET VALTYP AND
        pla
        sta intflg
        and #127
        sta dimflg              ;DIMFLG OFF STACK.
        ldx arytab              ;PLACE TO START SEARCH.
        lda arytab+1
lopfda: stx lowtr
        sta lowtr+1
        cmp strend+1            ;END OF ARRAYS?
        bne lopfdv
        cpx strend
        beq notfdd              ;A FINE THING! NO ARRAY!.
lopfdv: ldy #0
        lda (lowtr),y
        iny
        cmp varnam              ;COMPARE HIGH ORDERS.
        bne nmary1              ;NO WAY IS IT THIS. GET OUT OF HERE.
        lda varnam+1
        cmp (lowtr),y           ;LOW ORDERS?
        beq gotary              ;WELL, HERE IT IS !!
nmary1: iny
        lda (lowtr),y           ;GET LENGTH.
        clc
        adc lowtr
        tax
        iny
        lda (lowtr),y
        adc lowtr+1
        bcc lopfda              ;ALWAYS BRANCHES.
        .org $E196
bserr:  ldx #errbs              ;GET BAD SUB ERROR NUMBER.
        .byte $2C
fcerr:  ldx #errfc              ;TOO BIG. "FUNCTION CALL" ERROR.
errgo3: jmp error
gotary: ldx #errdd              ;PERHAPS A "RE-DIMENSION" ERROR
        lda dimflg              ;TEST THE DIMFLG
        bne errgo3
        jsr fmaptr
        lda count               ;GET NUMBER OF DIMS INPUT.
        ldy #4
        cmp (lowtr),y           ;# OF DIMS THE SAME?
        bne bserr               ;SAME SO GO GET DEFINITION.
        jmp getdef

;
; HERE WHEN VARIABLE IS NOT FOUND IN THE ARRAY TABLE.
;
; BUILDING AN ENTRY.
;
;	PUT DOWN THE DESCRIPTOR.
;	SETUP NUMBER OF DIMENSIONS.
;	MAKE SURE THERE IS ROOM FOR THE NEW ENTRY.
;	REMEMBER "VARPNT".
;	TALLY=4.
;	SKIP 2 LOCS FOR LATER FILL IN OF SIZE.
; LOOP: GET AN INDICE
;	PUT DOWN NUMBER+1 AND INCREMENT VARPTR.
;	TALLY=TALLY*NUMBER+1.
;	DECREMENT NUMBER-DIMS.
;	BNE LOOP
;	CALL "REASON" WITH [Y,A] REFLECTING LAST LOC OF VARIABLE.
;	UPDATE STREND.
;	ZERO ALL.
;	MAKE TALLY INCLUDE MAXDIMS AND DESCRIPTOR.
;	PUT DOWN TALLY.
;	IF CALLED BY DIMENSION, RETURN.
;	OTHERWISE INDEX INTO THE VARIABLE AS IF IT
;	 WERE FOUND ON THE INITIAL SEARCH.
;
notfdd: jsr fmaptr              ;FORM ARYPNT.
        jsr reason
        lda #0
        tay
        sta curtol+1
        ldx #5
        lda varnam              ;THIS CODE ONLY WORKS FOR INTPRC=1
        sta (lowtr),y           ;IF ADDPRC=1.
        bpl notflt
        dex
notflt: iny
        lda varnam+1
        sta (lowtr),y
        bpl stomlt
        dex
        dex
stomlt: stx curtol
        lda count
        iny
        iny
        iny
        sta (lowtr),y           ;SAVE NUMBER OF DIMENSIONS.
loppta: ldx #11                 ;DEFAULT SIZE.
        lda #0
        bit dimflg
        bvc notdim              ;NOT IN A DIM STATEMENT.
        pla                     ;GET LOW ORDER OF INDICE.
        clc
        adc #1
        tax
        pla                     ;GET HIGH PART OF INDICE.
        adc #0
notdim: iny
        sta (lowtr),y           ;STORE HIGH PART OF INDICE.
        iny
        txa
        sta (lowtr),y           ;STORE LOW ORDER OF INDICE.
        jsr umult               ;[X,A]=[CURTOL]*[LOWTR,Y]
        stx curtol              ;SAVE NEW TALLY.
        sta curtol+1
        ldy index
        dec count               ;ANY MORE INDICES LEFT?
        bne loppta              ;YES.
        adc arypnt+1
        bcs omerr1              ;OVERFLOW.
        sta arypnt+1            ;COMPUTE WHERE TO ZERO.
        tay
        txa
        adc arypnt
        bcc grease
        iny
        beq omerr1
grease: jsr reason              ;GET ROOM.
        sta strend              ;NEW END OF STORAGE.
        sty strend+1
        lda #0                  ;STORING [ACCA] IS FASTER THAN CLEAR.
        inc curtol+1
        ldy curtol
        beq deccur
zerita: dey
        sta (arypnt),y
        bne zerita              ;NO. CONTINUE.
deccur: dec arypnt+1
        dec curtol+1
        bne zerita              ;DO ANOTHER BLOCK.
        inc arypnt+1            ;BUMP BACK UP. WILL USE LATER.
        sec
        lda strend              ;RESTORE [ACCA].
        sbc lowtr               ;DETERMINE LENGTH.
        ldy #2
        sta (lowtr),y           ;LOW.
        lda strend+1
        iny
        sbc lowtr+1
        sta (lowtr),y           ;HIGH.
        lda dimflg
        bne dimrts              ;BYE.
        iny
;
; AT THIS POINT [LOWTR,Y] POINTS BEYOND THE SIZE TO THE NUMBER OF
; DIMENSIONS. STRATEGY:
;	NUMDIM=NUMBER OF DIMENSIONS.
;	CURTOL=0.
; INLPNM:GET A NEW INDICE.
;	MAKE SURE INDICE IS NOT TOO BIG.
;	MULTIPLY CURTOL BY CURMAX.
;	ADD INDICE TO CURTOL.
;	NUMDIM=NUMDIM-1.
;	BNE	INLPNM.
;	USE [CURTOL]*4 AS OFFSET.
;
getdef: lda (lowtr),y
        sta count               ;SAVE A COUNTER.
        lda #0                  ;ZERO [CURTOL].
        sta curtol
inlpnm: sta curtol+1
        iny
        pla                     ;GET LOW INDICE.
        tax
        sta indice
        pla                     ;AND THE HIGH PART
        sta indice+1
        cmp (lowtr),y           ;COMPARE WITH MAX INDICE.
        bcc inlpn2
        bne bserr7              ;IF GREATER, "BAD SUBSCRIPT" ERROR.
        iny
        txa
        cmp (lowtr),y
        bcc inlpn1
bserr7: jmp bserr
omerr1: jmp omerr
inlpn2: iny
inlpn1: lda curtol+1            ;DON'T MULTIPLY IF CURTOL=0.
        ora curtol
        clc                     ;PREPARE TO GET INDICE BACK.
        beq addind              ;GET HIGH PART OF INDICE BACK.
        jsr umult               ;MULTIPLY [CURTOL] BY [LOWTR,Y,Y+1].
        txa
        adc indice              ;ADD IN [INDICE].
        tax
        tya
        ldy index1
addind: adc indice+1
        stx curtol
        dec count               ;ANY MORE?
        bne inlpnm              ;YES.
        sta curtol+1            ;FIX ARRAY BUG ****
        ldx #5                  ;THIS CODE ONLY WORKS FOR INTPRC=1
        lda varnam              ;IF ADDPRC=1.
        bpl notfl1
        dex
notfl1: lda varnam+1
        bpl stoml1
        dex
        dex
stoml1: stx addend
        lda #0
        jsr umultd              ;ON RTS, A&Y=HI . X=LO.
        txa
        adc arypnt
        sta varpnt
        tya
        adc arypnt+1
        sta varpnt+1
        tay
        lda varpnt
dimrts: rts                     ;RETURN TO CALLER.
; ----- Integer arithmetic routines -----
;TWO BYTE UNSIGNED INTEGER MULTIPLY.
;THIS IS FOR MULTIPLY DIMENSIONED ARRAYS.
; [X,Y]=[X,A]=[CURTOL]*[LOWTR,Y,Y+1].
umult:  sty index
        lda (lowtr),y
        sta addend              ;LOW, THEN HIGH.
        dey
        lda (lowtr),y           ;PUT [LOWTR,Y,Y+1] IN FASTER MEMORY.
umultd: sta addend+1
        lda #16
        sta deccnt
        ldx #0                  ;CLR THE ACCS.
        ldy #0                  ;RESULT INITIALLY ZERO.
umultc: txa
        asl a                   ;MULTIPLY BY TWO.
        tax
        tya
        rol a
        tay
        bcs omerr1              ;TWO MUCH !
        asl curtol
        rol curtol+1
        bcc umlcnt              ;NOTHING IN THIS POSITION TO MULTIPLY.
        clc
        txa
        adc addend
        tax
        tya
        adc addend+1
        tay
        bcs omerr1              ;MAN, JUST TOO MUCH !
umlcnt: dec deccnt              ;DONE?
        bne umultc              ;KEEP IT UP.
umlrts: rts                     ;YES, ALL DONE.
; ----- Fre function and integer to floating routines -----
        .org $E2DE
fre:    lda valtyp
        beq nofref
        jsr frefac
nofref: jsr garba2
        sec
        lda fretop              ;WE WANT
        sbc strend              ;[FRETOP]-[STREND].
        tay
        lda fretop+1
        sbc strend+1

givayf: ldx #0
        stx valtyp
        sta facho
        sty facho+1
        ldx #144                ;SET EXPONENT TO 2^16.
        jmp floats              ;TURN IT TO A FLOATING PNT #.
        .org $E2FF
pos:    ldy ch                  ;GET POSITION.
sngflt: lda #0
        beq givayf              ;FLOAT IT.
; ----- Simple-user-defined-function code -----
;
; NOTE ONLY SINGLE ARGUMENTS ARE ALLOWED TO FUNCTIONS
; AND FUNCTIONS MUST BE OF THE SINGLE LINE FORM:
;	DEF FNA(X)=X^2+X-2
; NO STRINGS CAN BE INVOLVED WITH THESE FUNCTIONS.
;
; IDEA: CREATE A SIMPLE VARIABLE ENTRY
; WHOSE FIRST CHARACTER HAS THE 200 BIT SET.
; THE VALUE WILL BE:
;
;	A TEXT PNTR TO THE FORMULA.
;	A PNTR TO THE ARGUMENT VARIABLE.
;
; FUNCTION NAMES CAN BE LIKE "FNA4".
;
;
; SUBROUTINE TO SEE IF WE ARE IN DIRECT MODE.
; AND COMPLAIN IF SO.
;
        .org $E306
errdir: ldx curlin+1            ;DIR MODE HAS [CURLIN]=0,255
        inx                     ;SO NOW, IS RESULT ZERO?
        bne dimrts              ;YES.
        ldx #errid              ;INPUT DIRECT ERROR CODE.
        .byte $2C
errguf: ldx #erruf              ;USER DEFINED FUNCTION NEVER DEFINED
errgo1: jmp error

def:    jsr getfnm              ;GET A PNTR TO THE FUNCTION.
        jsr errdir
        jsr chkopn              ;MUST HAVE "(".
        lda #128
        sta subflg              ;PROHIBIT SUBSCRIPTED VARIABLES.
        jsr ptrget              ;GET PNTR TO ARGUMENT.
        jsr chknum              ;IS IT A NUMBER?
        jsr chkcls              ;MUST HAVE ")"
        lda #equltk             ;MUST HAVE "=".
        jsr synchr
        pha                     ;PUT CRAZY BYTE ON.
        lda varpnt+1
        pha
        lda varpnt
        pha
        lda txtptr+1
        pha
        lda txtptr
        pha
        jsr data
        jmp deffin
;
; SUBROUTINE TO GET A PNTR TO A FUNCTION NAME.
;
getfnm: lda #fntk               ;MUST START WITH FN.
        jsr synchr
        ora #128                ;PUT FUNCTION BIT ON.
        sta subflg
        jsr ptrgt2              ;GET POINTER TO FUNCTION OR CREATE ANEW.
        sta defpnt
        sty defpnt+1
        jmp chknum              ;MAKE SURE IT'S NOT A STRING AND RETURN.

fndoer: jsr getfnm              ;GET THE FUNCTION'S NAME.
        lda defpnt+1
        pha
        lda defpnt
        pha
        jsr parchk              ;EVALUATE PARAMETER.
        jsr chknum
        pla
        sta defpnt
        pla
        sta defpnt+1
        ldy #2
        lda (defpnt),y          ;GET POINTER TO VARIABLE.
        sta varpnt              ;SAVE VARIABLE POINTER.
        tax
        iny
        lda (defpnt),y
        beq errguf
        sta varpnt+1
        iny                     ;SINCE DEF USES ONLY 4.
defstf: lda (varpnt),y
        pha                     ;PUSH IT ALL ON STACK.
        dey                     ;SINCE WE ARE RECURSING MAYBE.
        bpl defstf
        ldy varpnt+1
        jsr movmf               ;PUT CURRENT FAC INTO OUR ARG VARIABLE.
        lda txtptr+1            ;SAVE TEXT POINTER.
        pha
        lda txtptr
        pha
        lda (defpnt),y          ;PNTR TO FUNCTION.
        sta txtptr
        iny
        lda (defpnt),y
        sta txtptr+1
        lda varpnt+1            ;SAVE VARIABLE POINTER.
        pha
        lda varpnt
        pha
        jsr frmnum              ;EVALUATE FORMULA AND CHECK NUMERIC.
        pla
        sta defpnt
        pla
        sta defpnt+1
        jsr chrgot
        beq *+5                 ;IT DIDN'T TERMINATE. HUH?
        jmp snerr
        pla                     ;RESTORE TEXT PNTR.
        sta txtptr
        pla
        sta txtptr+1
deffin: ldy #0
        pla                     ;GET OLD ARG VALUE OFF STACK
        sta (defpnt),y          ;AND PUT IT BACK IN VARIABLE.
        pla
        iny
        sta (defpnt),y
        pla
        iny
        sta (defpnt),y
        pla
        iny
        sta (defpnt),y
        pla
        iny
        sta (defpnt),y
defrts: rts
; ----- String functions -----
;
; THE STR$ FUNCTION TAKES A NUMBER AND GIVES A STRING
; WITH THE CHARACTERS THE OUTPUT OF THE NUMBER
; WOULD HAVE GIVEN.
;
str:    jsr chknum              ;ARG HAS TO BE NUMERIC.
        ldy #0
        jsr foutc               ;DO ITS OUTPUT.
        pla
        pla
timstr: lda #<lofbuf
        ldy #>lofbuf
        beq strlit              ;SCAN IT AND TURN IT INTO A STRING.
;
; "STRINI" GET STRING SPACE FOR THE CREATION OF A STRING AND
; CREATES A DESCRIPTOR FOR IT IN "DSCTMP".
;
strini: ldx facmo               ;GET FACMO TO STORE IN DSCPNT.
        ldy facmo+1
        stx dscpnt              ;RETAIN THE DESCRIPTOR POINTER.
        sty dscpnt+1
strspa: jsr getspa              ;GET STRING SPACE.
        stx dsctmp+1            ;SAVE LOCATION.
        sty dsctmp+1+1
        sta dsctmp              ;SAVE LENGTH.
        rts                     ;ALL DONE.
;
; "STRLT2" TAKES THE STRING LITERAL WHOSE FIRST CHARACTER
; IS POINTED TO BY [Y,A] AND BUILDS A DESCRIPTOR FOR IT.
; THE DESCRIPTOR IS INITIALLY BUILT IN "DSCTMP", BUT "PUTNEW"
; TRANSFERS IT INTO A TEMPORARY AND LEAVES A POINTER
; AT THE TEMPORARY IN FACMO&LO. THE CHARACTERS OTHER THAN
; ZERO THAT TERMINATE THE STRING SHOULD BE SET UP IN "CHARAC"
; AND "ENDCHR". IF THE TERMINATOR IS A QUOTE, THE QUOTE IS SKIPPED
; OVER. LEADING QUOTES SHOULD BE SKIPPED BEFORE JSR. ON RETURN
; THE CHARACTER AFTER THE STRING LITERAL IS POINTED TO
; BY [STRNG2].
;
strlit: ldx #34                 ;ASSUME STRING ENDS ON QUOTE.
        stx charac
        stx endchr
strlt2: sta strng1              ;SAVE POINTER TO STRING.
        sty strng1+1
        sta dsctmp+1            ;IN CASE NO STRCPY.
        sty dsctmp+1+1
        ldy #255                ;INITIALIZE CHARACTER COUNT.
strget: iny
        lda (strng1),y          ;GET CHARACTER.
        beq strfi1              ;IF ZERO.
        cmp charac              ;THIS TERMINATOR?
        beq strfin              ;YES.
        cmp endchr
        bne strget              ;LOOK FURTHER.
strfin: cmp #34                 ;QUOTE?
        beq strfi2
strfi1: clc                     ;NO, BACK UP.
strfi2: sty dsctmp              ;RETAIN COUNT.
        tya
        adc strng1              ;WISHING TO SET [TXTPTR].
        sta strng2
        ldx strng1+1
        bcc strst2
        inx
strst2: stx strng2+1
        lda strng1+1            ;IF PAGE 0, COPY SINCE IT IS EITHER
                                ;A STRING CONSTANT IN BUF OR A STR$
                                ;RESULT IN LOFBUF
        beq strcp
        cmp #bufpag
        bne putnew
strcp:  tya
        jsr strini
        ldx strng1
        ldy strng1+1
        jsr movstr              ;MOVE STRING.
;
; SOME STRING FUNCTION IS RETURNING A RESULT IN DSCTMP.
; SETUP A TEMP DESCRIPTOR WITH DSCTMP IN IT.
; PUT A POINTER TO THE DESCRIPTOR IN FACMO&LO AND FLAG THE
; RESULT AS TYPE STRING.
;
putnew: ldx temppt              ;POINTER TO FIRST FREE TEMP.
        cpx #tempst+strsiz*numtmp
        bne putnw1
        ldx #errst              ;STRING TEMPORARY ERROR.
errgo2: jmp error               ;GO TELL HIM.
putnw1: lda dsctmp
        sta 0,x
        lda dsctmp+1
        sta 1,x
        lda dsctmp+2
        sta 2,x
        ldy #0
        stx facmo
        sty facmo+1
        dey
        sty valtyp              ;TYPE IS "STRING".
        stx lastpt              ;SET POINTER TO LAST-USED TEMP.
        inx
        inx
        inx                     ;POINT FURTHER.
        stx temppt              ;SAVE POINTER TO NEXT TEMP IF ANY.
        rts                     ;ALL DONE.

;
; GETSPA - GET SPACE FOR CHARACTER STRING.
; MAY FORCE GARBAGE COLLECTION.
;
; # OF CHARACTERS (BYTES) IN ACCA.
; RETURNS WITH POINTER IN [Y,X]. OTHERWISE (IF CAN'T GET
; SPACE) BLOWS OFF TO "OUT OF STRING SPACE" TYPE ERROR.
; ALSO PRESERVES [ACCA] AND SETS [FRESPC]=[Y,X]=PNTR AT SPACE.
;
getspa: lsr garbfl              ;SIGNAL NO GARBAGE COLLECTION YET.
tryag2: pha                     ;SAVE FOR LATER.
        eor #255
        sec                     ;ADD ONE TO COMPLETE NEGATION.
        adc fretop
        ldy fretop+1
        bcs tryag3
        dey
tryag3: cpy strend+1            ;COMPARE HIGH ORDERS.
        bcc garbag              ;MAKE ROOM FOR MORE.
        bne strfre              ;SAVE NEW FRETOP.
        cmp strend              ;COMPARE LOW ORDERS.
        bcc garbag              ;CLEAN UP.
strfre: sta fretop              ;SAVE NEW [FRETOP].
        sty fretop+1
        sta frespc              ;PUT IT THERE OLD MAN.
        sty frespc+1
        tax                     ;PRESERVE A IN X.
        pla                     ;GET COUNT BACK IN ACCA.
        rts                     ;ALL DONE.
garbag: ldx #errom              ;"OUT OF STRING SPACE"
        lda garbfl
        bmi errgo2
        jsr garba2
        lda #128
        sta garbfl
        pla                     ;GET BACK STRING LENGTH.
        bne tryag2              ;ALWAYS BRANCHES.
garba2:                         ;START FROM TOP DOWN.
        ldx memsiz
        lda memsiz+1
fndvar: stx fretop              ;LIKE SO.
        sta fretop+1
        ldy #0
        sty size                ;(nothing found yet)
        lda strend
        ldx strend+1
        sta grbtop
        stx grbtop+1
        lda #<tempst
        sta index1
        sty index1+1
tvar:   cmp temppt              ;DONE WITH TEMPS?
        beq svars               ;YEP.
        jsr dvar
        beq tvar                ;LOOP.
svars:  lda #6+addprc
        sta four6
        lda vartab              ;GET START OF SIMPLE VARIABLES.
        ldx vartab+1
        sta index1
        stx index1+1
svar:   cpx arytab+1            ;DONE WITH SIMPLE VARIABLES?
        bne svargo              ;NO.
        cmp arytab
        beq aryvar              ;YEP.
svargo: jsr dvars               ;DO IT , AGAIN.
        beq svar                ;LOOP.
aryvar: sta arypnt              ;SAVE FOR ADDITION.
        stx arypnt+1
        lda #strsiz
        sta four6
aryva2: lda arypnt              ;GET THE POINTER TO VARIABLE.
        ldx arypnt+1
aryva3: cpx strend+1            ;DONE WITH ARRAYS?
        bne aryvgo              ;NO.
        cmp strend
        bne *+5                 ;YES, GO FINISH UP.
        jmp grbpas
aryvgo: sta index1
        stx index1+1
        ldy #1-addprc
        lda (index1),y
        tax
        iny
        lda (index1),y
        php
        iny
        lda (index1),y
        adc arypnt
        sta arypnt              ;FORM POINTER TO NEXT ARRAY VAR.
        iny
        lda (index1),y
        adc arypnt+1
        sta arypnt+1
        plp
        bpl aryva2
        txa
        bmi aryva2
        iny
        lda (index1),y
        ldy #0                  ;RESET INDEX Y.
        asl a
        adc #5                  ;CARRY IS OFF AND OFF AFTER ADD.
        adc index1
        sta index1
        bcc aryget
        inc index1+1
aryget: ldx index1+1
arystr: cpx arypnt+1            ;END OF THE ARRAY?
        bne gogo
        cmp arypnt
        beq aryva3              ;YES.
gogo:   jsr dvar
        beq arystr              ;CYCLE.
dvars:
        lda (index1),y
        bmi dvarts
        iny
        lda (index1),y
        bpl dvarts
        iny
dvar:   lda (index1),y          ;IS LENGTH=0?
        beq dvarts              ;YES, RETURN.
        iny
        lda (index1),y          ;GET LOW(ADR).
        tax
        iny
        lda (index1),y
        cmp fretop+1            ;COMPARE HIGHS.
        bcc dvar2               ;IF THIS STRING'S PNTR .GE. [FRETOP]
        bne dvarts              ;NO NEED TO MESS WITH IT FURTHER.
        cpx fretop              ;COMPARE LOWS.
        bcs dvarts
dvar2:  cmp grbtop+1
        bcc dvarts              ;IF THIS STRING IS BELOW PREVIOUS,
                                ;FORGET IT.
        bne dvar3
        cpx grbtop              ;COMPARE LOW ORDERS.
        bcc dvarts              ;[X,A] .LE. [GRBTOP].
dvar3:  stx grbtop
        sta grbtop+1
        lda index1
        ldx index1+1
        sta grbpnt
        stx grbpnt+1
        lda four6
        sta size
dvarts: lda four6
        clc
        adc index1
        sta index1
        bcc grbrts
        inc index1+1
grbrts: ldx index1+1
        ldy #0
        rts                     ;DONE.
;
; HERE WHEN MADE ONE COMPLETE PASS THROUGH STRING VARIABLES.
;
grbpas: lda size
        beq grbrts              ;ALL DONE.
        and #4                  ;LEAVES C OFF.
        lsr a
        tay
        sta size
        lda (grbpnt),y
                                ;NOTE: GRBTOP=LOWTR SO NO NEED TO SET LOWTR.
        adc lowtr
        sta hightr
        lda lowtr+1
        adc #0
        sta hightr+1
        lda fretop
        ldx fretop+1
        sta highds              ;WHERE IT ALL GOES.
        stx highds+1
        jsr bltuc
        ldy size
        iny
        lda highds              ;GET POSITION OF START OF RESULT.
        sta (grbpnt),y
        tax
        inc highds+1
        lda highds+1
        iny
        sta (grbpnt),y          ;CHANGE ADDR OF STRING IN VAR.
        jmp fndvar              ;GO TO FNDVAR WITH SOMETHING FOR
                                ;[FRETOP].
;
; THE FOLLOWING ROUTINE CONCATENATES TWO STRINGS.
; THE FAC CONTAINS THE FIRST ONE AT THIS POINT.
; [TXTPTR] POINTS TO THE + SIGN.
;
        .org $E597
cat:    lda faclo               ;PSH HIGH ORDER ONTO STACK.
        pha
        lda facmo               ;AND THE LOW.
        pha
        jsr eval                ;CAN COME BACK HERE SINCE
                                ;OPERATOR IS KNOWN.
        jsr chkstr              ;RESULT MUST BE STRING.
        pla
        sta strng1              ;GET HIGH ORDER OF OLD DESC.
        pla
        sta strng1+1
        ldy #0
        lda (strng1),y          ;GET LENGTH OF OLD STRING.
        clc
        adc (facmo),y
        bcc sizeok              ;RESULT IS LESS THAN 256.
        ldx #errls              ;ERROR "LONG STRING".
        jmp error
sizeok: jsr strini              ;INITIALIZE STRING.
        jsr movins              ;MOVE IT.
        lda dscpnt              ;GET POINTER TO SECOND.
        ldy dscpnt+1
        jsr fretmp              ;FREE IT.
        jsr movdo
        lda strng1
        ldy strng1+1
        jsr fretmp
        jsr putnew
        jmp tstop               ;"CAT" REENTERS FORM EVAL AT TSTOP.

movins: ldy #0                  ;GET ADDR OF STRING.
        lda (strng1),y
        pha
        iny
        lda (strng1),y
        tax
        iny
        lda (strng1),y
        tay
        pla
movstr: stx index
        sty index+1
movdo:  tay
        beq mvdone
        pha
movlp:  dey
        lda (index),y
        sta (frespc),y
qmove:  tya
        bne movlp
        pla
mvdone: clc
        adc frespc
        sta frespc
        bcc mvstrt
        inc frespc+1
mvstrt: rts
;
; "FRETMP" IS PASSED A STRING DESCRIPTOR PNTR IN [Y,A].
; A CHECK IS MADE TO SEE IF THE STRING DESCRIPTOR POINTS TO THE LAST
; TEMPORARY DESCRIPTOR ALLOCATED BY PUTNEW.
; IF SO, THE TEMPORARY IS FREED UP BY THE UPDATING OF [TEMPPT].
; IF A TEMP IS FREED UP, A FURTHER CHECK SEES IF THE STRING DATA THAT
; THAT STRING TEMP PNT'D TO IS THE LOWEST PART OF STRING SPACE IN USE.
; IF SO, [FRETOP] IS UPDATED TO REFLECT THE FACT THE FACT THAT THE SPACE
; IS NO LONGER IN USE.
; THE ADDR OF THE ACTUAL STRING IS RETURNED IN [Y,X] AND
; ITS LENGTH IN ACCA.
;
frestr: jsr chkstr              ;MAKE SURE ITS A STRING.
frefac: lda facmo               ;FREE UP STR PNT'D TO BY FAC.
        ldy facmo+1
fretmp: sta index               ;GET LENGTH FOR LATER.
        sty index+1
        jsr fretms              ;FREE UP THE TEMPORARY DESC.
        php                     ;SAVE CODES.
        ldy #0                  ;PREP TO GET STUFF.
        lda (index),y           ;GET COUNT AND
        pha                     ;SAVE IT.
        iny
        lda (index),y
        tax                     ;SAVE LOW ORDER.
        iny
        lda (index),y
        tay                     ;SAVE HIGH ORDER.
        pla
        plp                     ;RETURN STATUS.
        bne fretrt
        cpy fretop+1            ;STRING IS LAST ONE IN?
        bne fretrt
        cpx fretop
        bne fretrt
        pha
        clc
        adc fretop
        sta fretop
        bcc frepla
        inc fretop+1
frepla: pla                     ;GET COUNT BACK.
fretrt: stx index               ;SAVE FOR LATER USE.
        sty index+1
        rts
fretms: cpy lastpt+1            ;LAST ENTRY TO TEMP?
        bne frerts
        cmp lastpt
        bne frerts
        sta temppt
        sbc #strsiz             ;POINT TO LAST ONE.
        sta lastpt              ;UPDATE TEMP PNTR.
        ldy #0                  ;ALSO CLEARS ZFLG SO WE DO REST OF FRETMP.
frerts: rts                     ;ALL DONE.
;
; CHR$(#) CREATES A STRING WHICH CONTAINS AS ITS ONLY
; CHARACTER THE ASCII EQUIVALENT OF THE INTEGER ARGUMENT (#)
; WHICH MUST BE .LT. 255.
;
chr:    jsr conint              ;GET INTEGER IN RANGE.
        txa
        pha
        lda #1                  ;ONE-CHARACTER STRING.
        jsr strspa              ;GET SPACE FOR STRING.
        pla
        ldy #0
        sta (dsctmp+1),y
        pla                     ;GET RID OF "CHKNUM" RETURN ADDR.
        pla
rlzret: jmp putnew              ;SETUP FAC TO POINT TO DESC.
;
; THE FOLLOWING IS THE LEFT$($,#) FUNCTION.
; IT TAKES THE LEFTMOST # CHARACTERS OF THE STRING.
; IF # .GT. THE LEN OF THE STRING, IT RETURNS THE WHOLE STRING.
;
left:   jsr pream               ;TEST PARAMETERS.
        cmp (dscpnt),y
        tya
rleft:  bcc rleft1
        lda (dscpnt),y
        tax                     ;PUT LENGTH INTO X.
        tya                     ;ZERO A, THE OFFSET.
rleft1: pha                     ;SAVE OFFSET.
rleft2: txa
rleft3: pha                     ;SAVE LENGTH.
        jsr strspa              ;GET SPACE.
        lda dscpnt
        ldy dscpnt+1
        jsr fretmp
        pla
        tay
        pla
        clc
        adc index               ;COMPUTE WHERE TO COPY.
        sta index
        bcc pulmor
        inc index+1
pulmor: tya
        jsr movdo               ;GO MOVE IT.
        jmp putnew
right:  jsr pream
        clc                     ;[LENGTH DES'D]-[LENGTH]-1.
        sbc (dscpnt),y
        eor #255                ;NEGATE.
        jmp rleft
;
; MID ($,#) RETURNS STRING WITH CHARS FROM # POSITION
; ONWARD. IF # .GT. LEN ($) THEN RETURN NULL STRING.
; MID ($,#,#) RETURNS STRING WITH CHARACTERS FROM
; # POSITION FOR #2 CHARACTERS. IF #2 GOES PAST END OF STRING
; RETURN AS MUCH AS POSSIBLE.
;
mid:    lda #255                ;DEFAULT.
        sta faclo               ;SAVE FOR LATER COMPARE.
        jsr chrgot              ;GET CURRENT CHARACTER.
        cmp #41                 ;IS IT A RIGHT PAREN )?
        beq mid2                ;NO THIRD PARAM.
        jsr chkcom              ;MUST HAVE COMMA.
        jsr getbyt              ;GET THE LENGTH INTO "FACLO".
mid2:   jsr pream               ;CHECK IT OUT.
        dex                     ;COMPUTE OFFSET.
        txa
        pha                     ;PRSERVE AWHILE.
        clc
        ldx #0
        sbc (dscpnt),y          ;GET LENGTH OF WHAT'S LEFT.
        bcs rleft2              ;GIVE NULL STRING.
        eor #255                ;IN SUB C WAS 0 SO JUST COMPLEMENT.
        cmp faclo               ;GREATER THAN WHAT'S DESIRED?
        bcc rleft3              ;NO, COPY THAT MUCH.
        lda faclo               ;GET LENGTH OF WHAT'S DESIRED.
        bcs rleft3              ;COPY IT.

;
; USED BY RIGHT$, LEFT$, MID$ FOR PARAMETER CHECKING AND SETUP.
;
pream:  jsr chkcls              ;PARAM LIST SHOULD END.
        pla                     ;GET THE RETURN ADDRESS INTO
        tay                     ;[JMPER+1,Y]
        pla
        sta jmper+1
        pla                     ;GET RID OF FINGO'S JSR RET ADDR.
        pla
        pla                     ;GET LENGTH.
        tax
        pla
        sta dscpnt
        pla
        sta dscpnt+1
        lda jmper+1             ;PUT RETURN ADDRESS BACK ON
        pha
        tya
        pha
        ldy #0
        txa
        beq gofuc               ;(LEFT$ and RIGHT$ don’t have a 0 either)
        rts
;
; THE FUNCTION LEN($) RETURNS THE LENGTH OF THE STRING
; PASSED AS AN ARGUMENT.
;
len:    jsr len1
        jmp sngflt
len1:   jsr frestr              ;FREE UP STRING.
        ldx #0
        stx valtyp              ;FORCE NUMERIC.
        tay                     ;SET CODES ON LENGTH.
        rts                     ;DONE.
;
; THE FOLLOWING IS THE ASC($) FUNCTION. IT RETURNS
; AN INTEGER WHICH IS THE DECIMAL ASCII EQUIVALENT.
;
asc:    jsr len1
        beq gofuc               ;NULL STRING, BAD ARG.
        ldy #0
        lda (index1),y          ;GET CHARACTER.
        tay
        jmp sngflt
gofuc:  jmp fcerr               ;YES.

gtbytc: jsr chrget
getbyt: jsr frmnum              ;READ FORMULA INTO FAC.
conint: jsr posint              ;CONVERT THE FAC TO A SINGLE BYTE INT.
        ldx facmo
        bne gofuc               ;RESULT MUST BE .LE. 255.
        ldx faclo
chrgo2: jmp chrgot              ;SET CONDITION CODES ON TERMINATOR.
;
; THE "VAL" FUNCTION TAKES A STRING AND TURNS IT INTO
; A NUMBER BY INTERPRETING THE ASCII DIGITS ETCQ
; EXCEPT FOR THE PROBLEM THAT A TERMINATOR MUST BE SUPPLIED
; BY REPLACING THE CHARACTER BEYOND THE STRING, VAL IS MERELY
; A CALL TO FLOATING POINT INPUT ("FIN").
;
val:    jsr len1                ;DO SETUP. SET RESULT=NUMERIC.
        bne *+5                 ;ZERO THE FAC ON A NULL STRING
        jmp zerofc
        ldx txtptr
        ldy txtptr+1
        stx strng2              ;SAVE FOR LATER.
        sty strng2+1
        ldx index1
        stx txtptr
        clc
        adc index1
        sta index2
        ldx index1+1
        stx txtptr+1
        bcc val2                ;NO CARRY, NO INC.
        inx
val2:   stx index2+1
        ldy #0
        lda (index2),y          ;PRESERVE CHARACTER.
        pha
        lda #0                  ;SET A TERMINATOR.
        sta (index2),y
        jsr chrgot              ;GET CHARACTER PNT'D TO AND SET FLAGS.
        jsr fin
        pla                     ;GET PRES'D CHARACTER.
        ldy #0
        sta (index2),y          ;STUFF IT BACK.
st2txt: ldx strng2
        ldy strng2+1
        stx txtptr
        sty txtptr+1
valrts: rts                     ;ALL DONE WITH STRINGS.
; ----- Peek, poke, and fnwait -----

getnum: jsr frmnum              ;GET ADDRESS.
        jsr getadr              ;GET THAT LOCATION.
combyt: jsr chkcom              ;CHECK FOR A COMMA.
        jmp getbyt              ;GET SOMETHING TO STORE AND RETURN.
getadr: lda facexp              ;EXAMINE EXPONENT.
        cmp #145                ;(-65535 to 65535: -1’s 65535)
        bcs gofuc               ;FUNCTION CALL ERROR.
        jsr qint                ;INTEGERIZE IT.
        lda facmo
        ldy facmo+1
        sty poker
        sta poker+1
        rts                     ;IT'S DONE !.
peek:   lda poker+1
        pha
        lda poker
        pha
        jsr getadr
        ldy #0
                                ;GIVE HIM ZERO FOR AN ANSWER.
getcon: lda (poker),y           ;GET THAT BYTE.
        tay
dosgfl: pla
        sta poker
        pla
        sta poker+1
        jmp sngflt              ;FLOAT IT.

poke:   jsr getnum
        txa
        ldy #0
        sta (poker),y           ;STORE VALUE AWAY.
        rts                     ;SCANNED  EVERYTHING.

; THE WAIT LOCATION,MASK1,MASK2 STATEMENT WAITS UNTIL THE CONTENTS
; OF LOCATION IS NONZERO WHEN XORED WITH MASK2
; AND THEN ANDED WITH MASK1. IF MASK2 IS NOT PRESENT, IT
; IS ASSUMED TO BE ZERO.

fnwait: jsr getnum
        stx andmsk
        ldx #0
        jsr chrgot
        beq zstordo
        jsr combyt              ;GET MASK2.
stordo: stx eormsk
        ldy #0
waiter: lda (poker),y
        eor eormsk
        and andmsk
        beq waiter
zerrts: rts                     ;GOT A NONZERO.
; ----- Floating point math package configuration -----

                                ;THROUGHOUT THE MATH PACKAGE.
                                ;THE FLOATING POINT FORMAT IS AS FOLLOWS:
;
;THE SIGN IS THE FIRST BIT OF THE MANTISSA.
;THE MANTISSA IS 24 BITS LONG.
;THE BINARY POINT IS TO THE LEFT OF THE MSB.
;NUMBER = MANTISSA * 2 ^ EXPONENT.
;THE MANTISSA IS POSITIVE WITH A ONE ASSUMED TO BE WHERE THE SIGN BIT IS.
;THE SIGN OF THE EXPONENT IS THE FIRST BIT OF THE EXPONENT.
;THE EXPONENT IS STORED IN EXCESS 200, I.E. WITH A BIAS OF +200.
;SO, THE EXPONENT IS A SIGNED 8-BIT NUMBER WITH 200 ADDED TO IT.
;AN EXPONENT OF ZERO MEANS THE NUMBER IS ZERO.
;THE OTHER BYTES MAY NOT BE ASSUMED TO BE ZERO.
;TO KEEP THE SAME NUMBER IN THE FAC WHILE SHIFTING,
;	TO SHIFT RIGHT, EXP:=EXP+1
;	TO SHIFT LEFT,	EXP:=EXP-1
;
;IN MEMORY THE NUMBER LOOKS LIKE THIS:
;	[THE EXPONENT AS A SIGNED NUMBER +200]
;	[THE SIGN BIT IN 7, BITS 2-8 OF MANTISSA ARE IN BITS 6-0].
;		(REMEMBER BIT 1 OF MANTISSA IS ALWAYS A ONE.)
;	[BITS 9-16 OF THE MANTISSA]
;	[BITS 17-24] OF THE MANTISSA]
;
;ARITHMETIC ROUTINE CALLING CONVENTIONS:
;
;FOR ONE ARGUMENT FUNCTIONS:
;	THE ARGUMENT IS IN THE FAC.
;	THE RESULT IS LEFT IN THE FAC.
;FOR TWO ARGUMENT OPERATIONS:
;	THE FIRST ARGUMENT IS IN ARG (ARGEXP,HO,MO,LO AND ARGSGN).
;	THE SECOND ARGUMENT IS IN THE FAC.
;	THE RESULT IS LEFT IN THE FAC.
;
;THE "T" ENTRY POINTS TO THE TWO-ARGUMENT OPERATIONS HAVE BOTH ARGUMENTS
;SETUP IN THE RESPECTIVE REGISTERS. BEFORE CALLING ARG MAY HAVE BEEN
;POPPED OFF THE STACK AND INTO ARG, FOR EXAMPLE.
;THE OTHER ENTRY POINT ASSUMES [Y,A] POINTS TO THE ARGUMENT
;SOMEWHERE IN MEMORY. IT IS UNPACKED INTO ARG BY "CONUPK".
;
;ON THE STACK, THE SGN IS PUSHED ON FIRST, THE LO,MO,HO AND FINALLY EXP.
;NOTE ALL THINGS ARE KEPT UNPACKED IN ARG, FAC AND ON THE STACK.
;
;IT IS ONLY WHEN SOMETHING IS STORED AWAY THAT IT IS PACKED TO FOUR
;BYTES. THE UNPACKED FORMAT HAS A SGN BYTE REFLECTING THE SIGN OF THE
;NUMBER (POSITIVE=0, NEGATIVE=-1) A HO,MO AND LO WITH THE HIGH BIT
;OF THE HO TURNED ON. THE EXP IS THE SAME AS STORED FORMAT.
;THIS IS DONE FOR SPEED OF OPERATION.
; ----- Floating point addition and subtraction -----
faddh:  lda #<fhalf             ;ENTRY TO ADD 1/2.
        ldy #>fhalf
        jmp fadd                ;UNPACK AND GO ADD IT.
fsub:   jsr conupk              ;UNPACK ARGUMENT INTO ARG.
fsubt:  lda facsgn
        eor #$FF                ;COMPLEMENT IT.
        sta facsgn
        eor argsgn              ;COMPLEMENT ARISGN.
        sta arisgn
        lda facexp              ;SET CODES ON FACEXP.
        jmp faddt               ;[Y]=ARGEXP..
zstordo = stordo

fadd5:  jsr shiftr              ;DO A LONG SHIFT.
        bcc fadd4               ;CONTINUE WITH ADDITION.
fadd:   jsr conupk
faddt:  bne *+5                 ;IF FAC=0, RESULT IS IN ARG.
        jmp movfa
        ldx facov
        stx oldov
        ldx #argexp             ;DEFAULT IS SHIFT ARGUMENT.
        lda argexp              ;IF ARG=0, FAC IS RESULT.
faddc:  tay                     ;ALSO COPY ACCA INTO ACCY.
        beq zerrts              ;RETURN.
        sec
        sbc facexp
        beq fadd4               ;NO SHIFTING.
        bcc fadda               ;BR IF ARGEXP.LT.FACEXP.
        sty facexp              ;RESULTING EXPONENT.
        ldy argsgn              ;SINCE ARG IS BIGGER, IT'S
        sty facsgn              ;SIGN IS SIGN OF RESULT.
        eor #$FF                ;SHIFT A NEGATIVE NUMBER OF PLACES.
        adc #0                  ;COMPLETE NEGATION. W/ C=1.
        ldy #0                  ;ZERO OLDOV.
        sty oldov
        ldx #fac                ;SHIFT THE FAC INSTEAD.
        bne fadd1
fadda:  ldy #0
        sty facov
fadd1:  cmp #256-7              ;FOR SPEED AND NECESSITY.  GETS
                                ;MOST LIKELY CASE TO SHIFTR FASTEST
                                ;AND ALLOWS SHIFTING OF NEG NUMS
                                ;BY "QINT".
        bmi fadd5               ;SHIFT BIG.
        tay
        lda facov               ;SET FACOV.
        lsr 1,x                 ;GETS 0 IN MOST SIG BIT.
        jsr rolshf              ;DO THE ROLLING.
fadd4:  bit arisgn              ;GET RESULTING SIGN.
        bpl fadd2               ;IF POSITIVE, ADD.
                                ;CARRY IS CLEAR.
fadd3:  ldy #facexp
        cpx #argexp             ;FAC IS BIGGER.
        beq subit
        ldy #argexp             ;ARG IS BIGGER.
subit:  sec
        eor #$FF
        adc oldov
        sta facov
        lda 3+addprc,y
        sbc 3+addprc,x
        sta faclo
        lda 2+addprc,y
        sbc 2+addprc,x
        sta facmo
        lda 2,y
        sbc 2,x
        sta facmoh
        lda 1,y
        sbc 1,x
        sta facho
fadflt: bcs normal              ;HERE IF SIGNS DIFFER. IF CARRY,
                                ;FAC IS SET OK.
        jsr negfac              ;NEGATE [FAC].
normal: ldy #0
        tya
        clc
norm3:  ldx facho
        bne norm1
        ldx facho+1             ;SHIFT 8 BITS AT A TIME FOR SPEED.
        stx facho
        ldx facmoh+1
        stx facmoh
        ldx facmo+1
        stx facmo
        ldx facov
        stx faclo
        sty facov
        adc #8
        cmp #8*addprc+$18
        bne norm3
zerofc: lda #0                  ;NOT NEED BY NORMAL BUT BY OTHERS.
zerof1: sta facexp              ;NUMBER MUST BE ZERO.
zeroml: sta facsgn              ;MAKE SIGN POSITIVE.
        rts                     ;ALL DONE.
fadd2:  adc oldov
        sta facov
        lda faclo
        adc arglo
        sta faclo
        lda facmo
        adc argmo
        sta facmo
        lda facmoh
        adc argmoh
        sta facmoh
        lda facho
        adc argho
        sta facho
        jmp squeez              ;GO ROUND IF SIGNS SAME.

norm2:  adc #1                  ;DECREMENT SHIFT COUNT.
        asl facov               ;SHIFT ALL LEFT ONE BIT.
        rol faclo
        rol facmo
        rol facmoh
        rol facho
norm1:  bpl norm2               ;IF MSB=0 SHIFT AGAIN.
        sec
        sbc facexp
        bcs zerofc
        eor #$FF
        adc #1                  ;COMPLEMENT.
        sta facexp
squeez: bcc rndrts              ;BITS TO SHIFT?
rndshf: inc facexp
        beq overr
        ror facho
        ror facmoh
        ror facmo
        ror faclo
        ror facov
rndrts: rts                     ;ALL DONE ADDING.

negfac: lda facsgn              ;COMPLEMENT FAC	 ENTIRELY.
        eor #$FF
        sta facsgn
negfch: lda facho               ;COMPLEMENT JUST THE NUMBER.
        eor #$FF
        sta facho
        lda facmoh
        eor #$FF
        sta facmoh
        lda facmo
        eor #$FF
        sta facmo
        lda faclo
        eor #$FF
        sta faclo
        lda facov
        eor #$FF
        sta facov
        inc facov
        bne incfrt
incfac: inc faclo
        bne incfrt
        inc facmo
        bne incfrt              ;IF NO CARRY, RETURN.
        inc facmoh
        bne incfrt
        inc facho               ;CARRY INCREMENT.
incfrt: rts

overr:  ldx #errov
        jmp error               ;TELL USER.
;
; "SHIFTR" SHIFTS [X+1:X+3] [-ACCA]  BITS RIGHT.
; SHIFTS BYTES TO START WITH IF POSSIBLE.
;
mulshf: ldx #resho-1            ;ENTRY POINT FOR MULTIPLIER.
shftr2: ldy 3+addprc,x          ;SHIFT BYTES FIRST.
        sty facov
        ldy 3,x
        sty 4,x
        ldy 2,x                 ;GET MO.
        sty 3,x                 ;STORE LO.
        ldy 1,x                 ;GET HO.
        sty 2,x                 ;STORE MO.
        ldy bits
        sty 1,x                 ;STORE HO.
shiftr: adc #8
        bmi shftr2
        beq shftr2
        sbc #8                  ;C CAN BE EITHER 1,0 AND IT WORKS.
        tay
        lda facov
        bcs shftrt              ;EQUIV TO BEQ HERE.

shftr3: asl 1,x
        bcc shftr4
        inc 1,x
shftr4: ror 1,x
        ror 1,x                 ;YES, TWO OF THEM.

rolshf:
        ror 2,x
        ror 3,x
        ror 4,x                 ;ONE MO TIME.
        ror a                   ;ROTATE ARGUMENT 1 BIT RIGHT.

shftr7: iny
        bne shftr3              ;$$$ ( MOST EXPENSIVE ! )
shftrt: clc                     ;CLEAR OUTPUT OF FACOV.
        rts
; ----- Natural log function -----
;
; CALCULATION IS BY:
; LN(F*2^N)=(N+LOG2(F))*LN(2)
; AN APPROXIMATION POLYNOMIAL IS USED TO CALCULATE LOG2(F).
;  CONSTANTS USED BY LOG:
fone:   .byte $81,0,0,0,0               ; 1.0

logcn2: .byte 3                ;DEGREE-1
        .byte $7F,$5E,$56,$CB,$79       ;.43425594188
        .byte $80,$13,$9B,$0B,$64       ; .57658454134
        .byte $80,$76,$38,$93,$16       ; .96180075921
        .byte $82,$38,$AA,$3B,$20       ; 2.8853900728
sqrhlf: .byte $80,$35,4,$F3,$34         ; SQR(0.5)
sqrtwo: .byte $81,$35,4,$F3,$34         ; SQR(2.0)
neghlf: .byte $80,$80,0,0,0             ; -1/2
log2:   .byte $80               ; LN(2)
        .byte $31
        .byte $72
        .byte $17
        .byte $F8

log:    jsr sign                ;IS IT POSITIVE?
        beq logerr
        bpl log1
logerr: jmp fcerr               ;CAN'T TOLERATE NEG OR ZERO.
log1:   lda facexp              ;GET EXPONENT INTO ACCA.
        sbc #$7F                ;REMOVE BIAS. (CARRY IS OFF)
        pha                     ;SAVE AWHILE.
        lda #$80
        sta facexp              ;RESULT IS FAC IN RANGE [0.5,1].
        lda #<sqrhlf            ;GET POINTER TO SQR(0.5).
        ldy #>sqrhlf

; CALCULATE (F-SQR(.5))/(F+SQR(.5))
        jsr fadd                ;ADD TO FAC.
        lda #<sqrtwo            ;GET SQR(2.).
        ldy #>sqrtwo
        jsr fdiv
        lda #<fone
        ldy #>fone
        jsr fsub
        lda #<logcn2
        ldy #>logcn2
        jsr polyx               ;EVALUATE APPROXIMATION POLYNOMIAL.
        lda #<neghlf            ;ADD IN LAST CONSTANT.
        ldy #>neghlf
        jsr fadd
        pla                     ;GET EXPONENT BACK.
        jsr finlog              ;ADD IT IN.
mulln2: lda #<log2              ;MULTIPLY RESULT BY LOG(2.0).
        ldy #>log2
;	JMP	FMULT		;MULTIPLY TOGETHER.
; ----- Floating multiplication and division -----
;MULTIPLICATION		FAC:=ARG*FAC.
fmult:  jsr conupk              ;UNPACK THE CONSTANT INTO ARG FOR USE.
fmultt: bne *+5                 ;IF FAC=0, RETURN. FAC IS SET.
        jmp multrt
        jsr muldiv              ;FIX UP THE EXPONENTS.
        lda #0                  ;TO CLEAR RESULT.
        sta resho
        sta resmoh
        sta resmo
        sta reslo
        lda facov
        jsr mltply
        lda faclo               ;MLTPLY ARG BY FACLO.
        jsr mltply
        lda facmo               ;MLTPLY ARG BY FACMO.
        jsr mltply
        lda facmoh
        jsr mltply
        lda facho               ;MLTPLY ARG BY FACHO.
        jsr mltpl1
        jmp movfr               ;MOVE RESULT INTO FAC,
                                ;NORMALIZE RESULT, AND RETURN.
mltply: bne *+5                 ;SHIFT RESULT RIGHT 1 BYTE.
        jmp mulshf
mltpl1: lsr a
        ora #$80
mltpl2: tay
        bcc mltpl3              ;IT MULT BIT=0, JUST SHIFT.
        clc
        lda reslo
        adc arglo
        sta reslo
        lda resmo
        adc argmo
        sta resmo
        lda resmoh
        adc argmoh
        sta resmoh
        lda resho
        adc argho
        sta resho
mltpl3: ror resho
        ror resmoh
        ror resmo
        ror reslo
        ror facov               ;SAVE FOR ROUNDING.
        tya
        lsr a                   ;CLEAR MSB SO WE GET A CLOSER TO 0.
        bne mltpl2              ;SLOW AS A TURTLE !
multrt: rts

                                ;ROUTINE TO UNPACK MEMORY INTO ARG.
conupk: sta index1
        sty index1+1
        ldy #3+addprc
        lda (index1),y
        sta arglo
        dey
        lda (index1),y
        sta argmo
        dey
        lda (index1),y
        sta argmoh
        dey
        lda (index1),y
        sta argsgn
        eor facsgn
        sta arisgn
        lda argsgn
        ora #$80
        sta argho
        dey
        lda (index1),y
        sta argexp
        lda facexp              ;SET CODES OF FACEXP.
        rts

                                ;CHECK SPECIAL CASES AND ADD EXPONENTS FOR FMULT, FDIV.
muldiv: lda argexp              ;EXP OF ARG=0?
mldexp: beq zeremv              ;SO WE GET ZERO EXPONENT.
        clc
        adc facexp              ;RESULT IS IN ACCA.
        bcc tryoff              ;FIND [C] XOR [N].
        bmi goover              ;OVERFLOW IF BITS MATCH.
        clc
        .byte $2C
tryoff: bpl zeremv              ;UNDERFLOW.
        adc #$80                ;ADD BIAS.
        sta facexp
        bne *+5                 ;ZERO THE REST OF IT.
        jmp zeroml
        lda arisgn
        sta facsgn              ;ARISGN IS RESULT'S SIGN.
        rts                     ;DONE.
mldvex: lda facsgn              ;GET SIGN.
        eor #$FF                ;COMPLEMENT IT.
        bmi goover
zeremv: pla                     ;GET ADDR OFF STACK.
        pla
        jmp zerofc              ;UNDERFLOW.
goover: jmp overr               ;OVERFLOW.

                                ;MULTIPLY FAC BY 10.
mul10:  jsr movaf               ;COPY FAC INTO ARG.
        tax
        beq mul10r              ;IF [FAC]=0, GOT ANSWER.
        clc
        adc #2                  ;AUGMENT EXP BY 2.
        bcs goover              ;OVERFLOW.
finml6: ldx #0
        stx arisgn              ;SIGNS ARE SAME.
        jsr faddc               ;ADD TOGETHER.
        inc facexp              ;MULTIPLY BY TWO.
        beq goover              ;OVERFLOW.
mul10r: rts

; DIVIDE FAC BY 10.
tenzc:  .byte $84,$20,0,0,0
div10:  jsr movaf               ;MOVE FAC TO ARG.
        lda #<tenzc             ;POINT TO CONSTANT OF 10.0
        ldy #>tenzc
        ldx #0                  ;SIGNS ARE BOTH POSITIVE.
fdivf:  stx arisgn
        jsr movfm               ;PUT IT INTO FAC.
        jmp fdivt               ;SKIP OVER NEXT TWO BYTES.
fdiv:   jsr conupk              ;UNPACK CONSTANT.
fdivt:  beq dv0err              ;CAN'T DIVIDE BY ZERO !
                                ;(NOT ENOUGH ROOM TO STORE RESULT.)
        jsr round               ;TAKE FACOV INTO ACCT IN FAC.
        lda #0                  ;NEGATE FACEXP.
        sec
        sbc facexp
        sta facexp
        jsr muldiv              ;FIX UP EXPONENTS.
        inc facexp              ;SCALE IT RIGHT.
        beq goover              ;OVERFLOW.
        ldx #256-3-addprc       ;SETUP PROCEDURE.
        lda #1
divide:                         ;THIS IS THE BEST CODE IN THE WHOLE PILE.
        ldy argho               ;SEE WHAT RELATION HOLDS.
        cpy facho
        bne savquo              ;[C]=0,1. N(C=0)=0.
        ldy argmoh
        cpy facmoh
        bne savquo
        ldy argmo
        cpy facmo
        bne savquo
        ldy arglo
        cpy faclo
savquo: php
        rol a                   ;SAVE RESULT.
        bcc qshft               ;IF NOT DONE, CONTINUE.
        inx
        sta reslo,x
        beq ld100
        bpl divnrm              ;NOTE THIS REQ 1 MO RAM THEN NECESS.
        lda #1
qshft:  plp                     ;RETURN CONDITION CODES.
        bcs divsub              ;FAC .LE. ARG.
shfarg: asl arglo               ;SHIFT ARG ONE PLACE LEFT.
        rol argmo
        rol argmoh
        rol argho
        bcs savquo              ;SAVE A RESULT OF ONE FOR THIS POSITION
                                ;AND DIVIDE.
        bmi divide              ;IF MSB ON, GO DECIDE WHETHER TO SUB.
        bpl savquo
divsub: tay                     ;NOTICE C MUST BE ON HERE.
        lda arglo
        sbc faclo
        sta arglo
        lda argmo
        sbc facmo
        sta argmo
        lda argmoh
        sbc facmoh
        sta argmoh
        lda argho
        sbc facho
        sta argho
        tya
        jmp shfarg
ld100:  lda #$40                ;ONLY WANT TWO MORE BITS.
        bne qshft               ;ALWAYS BRANCHES.
divnrm: asl a                   ;GET LAST TWO BITS INTO MSB AND B6.
        asl a
        asl a
        asl a
        asl a
        asl a
        sta facov
        plp                     ;TO GET GARBAGE OFF STACK.
        jmp movfr               ;MOVE RESULT INTO FAC, THEN
                                ;NORMALIZE RESULT AND RETURN.
dv0err: ldx #errdv0
        jmp error
; ----- Floating point movement routines -----
;MOVE RESULT TO FAC.
movfr:  lda resho
        sta facho
        lda resmoh
        sta facmoh
        lda resmo
        sta facmo
        lda reslo               ;MOVE LO AND SGN.
        sta faclo
        jmp normal              ;ALL DONE.

                                ;MOVE MEMORY INTO FAC (UNPACKED).
movfm:  sta index1
        sty index1+1
        ldy #3+addprc
        lda (index1),y
        sta faclo
        dey
        lda (index1),y
        sta facmo
        dey
        lda (index1),y
        sta facmoh
        dey
        lda (index1),y
        sta facsgn
        ora #$80
        sta facho
        dey
        lda (index1),y
        sta facexp              ;LEAVE SWITCHES SET ON EXP.
        sty facov
        rts

                                ;MOVE NUMBER FROM FAC TO MEMORY.
mov2f:  ldx #tempf2
        .byte $2C
mov1f:  ldx #tempf1
movml:  ldy #0
        beq movmf               ;ALWAYS BRANCHES.
movvf:  ldx forpnt
        ldy forpnt+1
movmf:  jsr round
        stx index1
        sty index1+1
        ldy #3+addprc
        lda faclo
        sta (index),y
        dey
        lda facmo
        sta (index),y
        dey
        lda facmoh
        sta (index),y
        dey
        lda facsgn              ;INCLUDE SIGN IN HO.
        ora #$7F
        and facho
        sta (index),y
        dey
        lda facexp
        sta (index),y
        sty facov               ;ZERO IT SINCE ROUNDED.
        rts                     ;[Y]=0.

                                ;MOVE ARG INTO FAC.
movfa:  lda argsgn
movfa1: sta facsgn
        ldx #4+addprc
movfal: lda argexp-1,x
        sta facexp-1,x
        dex
        bne movfal
        stx facov
        rts

                                ;MOVE FAC INTO ARG.
movaf:  jsr round
movef:  ldx #5+addprc
movafl: lda facexp-1,x
        sta argexp-1,x
        dex
        bne movafl
        stx facov               ;ZERO IT SINCE ROUNDED.
movrts: rts

round:  lda facexp              ;ZERO?
        beq movrts              ;YES. DONE ROUNDING.
        asl facov               ;ROUND?
        bcc movrts              ;NO. MSB OFF.
incrnd: jsr incfac              ;YES, ADD ONE TO LSB(FAC).
        bne movrts              ;NO CARRY MEANS DONE.
        jmp rndshf              ;SQUEEZ MSB IN AND RTS.
                                ;NOTE [C]=1 SINCE INCFAC DOESNT TOUCH C.
; ----- Sign, sgn, float, neg, abs -----

                                ;PUT SIGN OF FAC IN ACCA.
sign:   lda facexp
        beq signrt              ;IF NUMBER IS ZERO, SO IS RESULT.
fcsign: lda facsgn
fcomps: rol a
        lda #$FF                ;ASSUME NEGATIVE.
        bcs signrt
        lda #1                  ;GET +1.
signrt: rts

                                ;SGN FUNCTION.
sgn:    jsr sign

                                ;FLOAT THE SIGNED INTEGER IN ACCA.
float:  sta facho               ;PUT [ACCA] IN HIGH ORDER.
        lda #0
        sta facho+1
        ldx #$88                ;GET THE EXPONENT.

                                ;FLOAT THE SIGNED NUMBER IN FAC.
floats: lda facho
        eor #$FF
        rol a                   ;GET COMP OF SIGN IN CARRY.
floatc: lda #0                  ;ZERO [ACCA] BUT NOT CARRY.
        sta faclo
        sta facmo
floatb: stx facexp
        sta facov
        sta facsgn
        jmp fadflt

                                ;ABSOLUTE VALUE OF FAC.
abs:    lsr facsgn
        rts

; ----- Compare two numbers -----
;A=1 IF ARG .LT. FAC.
;A=0 IF ARG=FAC.
;A=-1 IF ARG .GT. FAC.
fcomp:  sta index2
fcompn: sty index2+1
        ldy #0
        lda (index2),y          ;HAS ARGEXP.
        iny                     ;BUMP PNTR UP.
        tax                     ;SAVE A IN X AND RESET CODES.
        beq sign
        lda (index2),y
        eor facsgn              ;SIGNS THE SAME.
        bmi fcsign              ;SIGNS DIFFER SO RESULT IS
                                ;SIGN OF FAC AGAIN.
foutcp: cpx facexp
        bne fcompc
        lda (index2),y
        ora #$80
        cmp facho
        bne fcompc
        iny
        lda (index2),y
        cmp facmoh
        bne fcompc
        iny
        lda (index2),y
        cmp facmo
        bne fcompc
        iny
        lda #$7F
        cmp facov
        lda (index2),y
        sbc faclo               ;GET ZERO IF EQUAL.
        beq qintrt
fcompc: lda facsgn
        bcc fcompd
        eor #$FF
fcompd: jmp fcomps              ;A PART OF SIGN SETS ACCA UP.

; ----- Greatest integer function -----
;QUICK GREATEST INTEGER FUNCTION.
;LEAVES INT(FAC) IN FACHO&MO&LO SIGNED.
;ASSUMES FAC .LT. 2^23 = 8388608
qint:   lda facexp
        beq clrfac              ;IF ZERO, GOT IT.
        sec
        sbc #8*addprc+$98       ;GET NUMBER OF PLACES TO SHIFT.
        bit facsgn
        bpl qishft
        tax
        lda #$FF
        sta bits                ;PUT 377 IN WHEN SHFTR SHIFTS BYTES.
        jsr negfch              ;TRULY NEGATE QUANTITY IN FAC.
        txa
qishft: ldx #fac
        cmp #256-7
        bpl qint1               ;IF NUMBER OF PLACES .GE. 7
                                ;SHIFT 1 PLACE AT A TIME.
        jsr shiftr              ;START SHIFTING BYTES, THEN BITS.
        sty bits                ;ZERO BITS SINCE ADDER WANTS ZERO.
qintrt: rts
qint1:  tay                     ;PUT COUNT IN COUNTER.
        lda facsgn
        and #$80                ;GET SIGN BIT.
        lsr facho               ;SAVE FIRST SHIFTED BYTE.
        ora facho
        sta facho
        jsr rolshf              ;SHIFT THE REST.
        sty bits                ;ZERO [BITS].
        rts

                                ;GREATEST INTEGER FUNCTION.
int:    lda facexp
        cmp #8*addprc+$98
        bcs intrts              ;FORGET IT.
        jsr qint
        sty facov               ;CLR OVERFLOW BYTE.
        lda facsgn
        sty facsgn              ;MAKE FAC LOOK POSITIVE.
        eor #$80                ;GET COMPLEMENT OF SIGN IN CARRY.
        rol a
        lda #8*addprc+$98
        sta facexp
        lda faclo
        sta integr
        jmp fadflt
clrfac: sta facho               ;MAKE IT REALLY ZERO.
        sta facmoh
        sta facmo
        sta faclo
        tay
intrts: rts
; ----- Floating point input routine -----
;NUMBER INPUT IS LEFT IN FAC.
;AT ENTRY [TXTPTR] POINTS TO THE FIRST CHARACTER IN A TEXT BUFFER.
;THE FIRST CHARACTER IS ALSO IN ACCA. FIN PACKS THE DIGITS
;INTO THE FAC AS AN INTEGER AND KEEPS TRACK OF WHERE THE
;DECIMAL POINT IS. [DPTFLG] TELL WHETHER A DP HAS BEEN
;SEEN. [DECCNT] IS THE NUMBER OF DIGITS AFTER THE DP.
;AT THE END [DECCNT] AND THE EXPONENT ARE USED TO
;DETERMINE HOW MANY TIMES TO MULTIPLY OR DIVIDE BY TEN
;TO GET THE CORRECT NUMBER.
fin:    ldy #0                  ;ZERO FACSGN&SGNFLG.
        ldx #9+addprc           ;ZERO EXP AND HO (AND MOH).
finzlp: sty deccnt,x            ;ZERO MO AND LO.
        dex                     ;ZERO TENEXP AND EXPSGN
        bpl finzlp              ;ZERO DECCNT, DPTFLG.
        bcc findgq              ;FLAGS STILL SET FROM CHRGET.
        cmp #'-'                ;A NEGATIVE SIGN?
        bne qplus               ;NO, TRY PLUS SIGN.
        stx sgnflg              ;IT'S NEGATIVE. (X=377).
        beq finc                ;ALWAYS BRANCHES.
qplus:  cmp #'+'                ;PLUS SIGN?
        bne fin1                ;YES, SKIP IT.
finc:   jsr chrget
findgq: bcc findig
fin1:   cmp #'.'                ;THE DP?
        beq findp               ;NO KIDDING.
        cmp #'E'                ;EXPONENT FOLLOWS.
        bne fine                ;NO.
                                ;HERE TO CHECK FOR SIGN OF EXP.
        jsr chrget              ;YES. GET ANOTHER.
        bcc fnedg1              ;IT IS A DIGIT. (EASIER THAN
                                ;BACKING UP POINTER.)
        cmp #minutk             ;MINUS?
        beq finec1              ;NEGATE.
        cmp #'-'                ;MINUS SIGN?
        beq finec1
        cmp #plustk             ;PLUS?
        beq finec
        cmp #'+'                ;PLUS SIGN?
        beq finec
        bne finec2
finec1: ror expsgn              ;TURN IT ON.
finec:  jsr chrget              ;GET ANOTHER.
fnedg1: bcc finedg              ;IT IS A DIGIT.
finec2: bit expsgn
        bpl fine
        lda #0
        sec
        sbc tenexp
        jmp fine1
findp:  ror dptflg
        bit dptflg
        bvc finc
fine:   lda tenexp
fine1:  sec
        sbc deccnt              ;GET NUMBER OF PLACES TO SHIFT.
        sta tenexp
        beq finqng              ;NEGATE?
        bpl finmul              ;POSITIVE SO MULTIPLY.
findiv: jsr div10
        inc tenexp              ;DONE?
        bne findiv              ;NO.
        beq finqng              ;YES.
finmul: jsr mul10
        dec tenexp              ;DONE?
        bne finmul              ;NO
finqng: lda sgnflg
        bmi negxqs              ;IF POSITIVE, RETURN.
        rts
negxqs: jmp negop               ;OTHERWISE, NEGATE AND RETURN.

findig: pha
        bit dptflg
        bpl findg1
        inc deccnt
findg1: jsr mul10
        pla                     ;GET IT BACK.
        sec
        sbc #'0'
        jsr finlog              ;ADD IT IN.
        jmp finc

finlog: pha
        jsr movaf               ;SAVE FAC FOR LATER.
        pla
        jsr float               ;FLOAT THE VALUE IN ACCA.
        lda argsgn
        eor facsgn
        sta arisgn              ;RESULTANT SIGN.
        ldx facexp              ;SET SIGNS ON THING TO ADD.
        jmp faddt               ;ADD TOGETHER AND RETURN.

                                ;HERE PACK IN THE NEXT DIGIT OF THE EXPONENT.
                                ;MULTIPLY THE OLD EXP BY 10 AND ADD IN THE NEXT
                                ;DIGIT. NOTE: EXP OVERFLOW IS NOT CHECKED FOR.
finedg: lda tenexp              ;GET EXP SO FAR.
        cmp #$0A                ;WILL RESULT BE .GE. 100?
        bcc mlex10
        lda #$64                ;GET 100.
        bit expsgn
        bmi mlexmi              ;IF NEG EXP, NO CHK FOR OVERR.
        jmp overr
mlex10: asl a                   ;MULT BY 2 TWICE
        asl a
        clc                     ;POSSIBLE SHIFT OUT OF HIGH.
        adc tenexp              ;LIKE MULTIPLYING BY FIVE.
        asl a                   ;AND NOW BY TEN.
        clc
        ldy #0
        adc (txtptr),y
        sec
        sbc #'0'
mlexmi: sta tenexp              ;SAVE RESULT.
        jmp finec
; ----- Floating point output routine -----

nz0999: .byte $9B,$3E,$BC,$1F,$FD       ; 99999999.9499
nz9999: .byte $9E,$6E,$6B,$27,$FD       ; 999999999.499
nzmil:  .byte $9E,$6E,$6B,$28,0         ; 10^9
                                ;ENTRY TO LINPRT.
inprt:  lda #<intxt
        ldy #>intxt
        jsr strou2
        lda curlin+1
        ldx curlin
linprt: sta facho
        stx facho+1
        ldx #$90                ;EXPONENT OF 16.
        sec                     ;NUMBER IS POSITIVE.
        jsr floatc
        jsr fout
strou2: jmp strout              ;PRINT AND RETURN.

fout:   ldy #1
foutc:  lda #'-'
        dey
        bit facsgn
        bpl foutps              ;(nothing in front of a positive one)
        iny
        sta fbuffr-1,y
foutps:
        sta facsgn              ;MAKE FAC POS FOR QINT.
        sty fbufpt              ;SAVE FOR LATER.
        iny
        lda #'0'                ;GET ZERO TO TYPE IF FAC=0.
        ldx facexp
        bne *+5
        jmp fout19
        lda #0
        cpx #$80                ;IS NUMBER .LT. 1.0 ?
        beq fout37              ;NO.
        bcs fout7
fout37: lda #<nzmil             ;MULTIPLY BY 10^6.
        ldy #>nzmil
        jsr fmult
        lda #256-3*addprc-6
fout7:  sta deccnt              ;SAVE COUNT OR ZERO IT.
fout4:  lda #<nz9999
        ldy #>nz9999
        jsr fcomp               ;IS NUMBER .GT. 999999.499 ?
                                ;OR 999999999.499?
        beq bigges
        bpl fout9               ;YES. MAKE IT SMALLER.
fout3:  lda #<nz0999
        ldy #>nz0999
        jsr fcomp               ;IS NUMBER .GT. 99999.9499 ?
; OR 99999999.9499?
        beq fout38
        bpl fout5               ;YES. DONE MULTIPLYING.
fout38: jsr mul10               ;MAKE IT BIGGER.
        dec deccnt
        bne fout3               ;SEE IF THAT DOES IT.
                                ;THIS ALWAYS GOES.
fout9:  jsr div10               ;MAKE IT SMALLER.
        inc deccnt
        bne fout4               ;SEE IF THAT DOES IT.
                                ;THIS ALWAYS GOES.

fout5:  jsr faddh               ;ADD A HALF TO ROUND UP.
bigges: jsr qint
        ldx #1                  ;DECIMAL POINT COUNT.
        lda deccnt
        clc
        adc #3*addprc+7         ;SHOULD NUMBER BE PRINTED IN E NOTATION?
                                ;IE, IS NUMBER .LT. .01 ?
        bmi foutpi              ;YES.
        cmp #3*addprc+8         ;IS IT .GT. 999999 (999999999)?
        bcs fout6               ;YES. USE E NOTATION.
        adc #$FF                ;NUMBER OF PLACES BEFORE DECIMAL POINT.
        tax                     ;PUT INTO ACCX.
        lda #2                  ;NO E NOTATION.
foutpi: sec
fout6:  sbc #2                  ;EFFECTIVELY ADD 5 TO ORIG EXP.
        sta tenexp              ;THAT IS THE EXPONENT TO PRINT.
        stx deccnt              ;NUMBER OF DECIMAL PLACES.
        txa
        beq fout39
        bpl fout8               ;SOME PLACES BEFORE DEC PNT.
fout39: ldy fbufpt              ;GET POINTER TO OUTPUT.
        lda #'.'                ;PUT IN "."
        iny
        sta fbuffr-1,y
        txa
        beq fout16
        lda #'0'                ;GET THE ENSUING ZERO.
        iny
        sta fbuffr-1,y
fout16: sty fbufpt              ;SAVE FOR LATER.
fout8:  ldy #0
foutim: ldx #$80                ;FIRST PASS THRU, ACCX HAS MSB SET.
fout2:  lda faclo
        clc
        adc foutbl+2+addprc,y
        sta faclo
        lda facmo
        adc foutbl+1+addprc,y
        sta facmo
        lda facmoh
        adc foutbl+1,y
        sta facmoh
        lda facho
        adc foutbl,y
        sta facho
        inx                     ;IT WAS DONE YET ANOTHER TIME.
        bcs fout41
        bpl fout2
        bmi fout40
fout41: bmi fout2
fout40: txa
        bcc foutyp              ;CAN USE ACCA AS IS.
        eor #$FF                ;FIND 11.-[A].
        adc #$0A                ;C IS STILL ON TO COMPLETE NEGATION.
                                ;AND WILL ALWAYS BE ON AFTER.
foutyp: adc #'0'-1              ;GET A CHARACTER TO PRINT.
        iny                     ;BUMP POINTER UP.
        iny
        iny
        iny
        sty fdecpt
        ldy fbufpt
        iny                     ;POINT TO PLACE TO STORE OUTPUT.
        tax
        and #$7F                ;GET RID OF MSB.
        sta fbuffr-1,y
        dec deccnt
        bne stxbuf              ;NOT TIME FOR DP YET.
        lda #'.'
        iny
        sta fbuffr-1,y          ;STORE DP.
stxbuf: sty fbufpt              ;STORE PNTR FOR LATER.
        ldy fdecpt
foutcm: txa                     ;COMPLEMENT ACCX
        eor #$FF                ;COMPLEMENT ACCA.
        and #$80                ;SAVE ONLY MSB.
        tax
        cpy #fdcend-foutbl
        bne fout2               ;CONTINUE WITH OUTPUT.
fouldy: ldy fbufpt              ;GET BACK OUTPUT PNTR.
fout11: lda fbuffr-1,y          ;REMOVE TRAILING ZEROES.
        dey
        cmp #'0'
        beq fout11
        cmp #'.'
        beq fout12              ;RUN INTO DP. STOP.
        iny                     ;SOMETHING ELSE. SAVE IT.
fout12: lda #'+'
        ldx tenexp
        beq fout17              ;NO EXPONENT TO OUTPUT.
        bpl fout14
        lda #0
        sec
        sbc tenexp
        tax
        lda #'-'                ;EXPONENT IS NEGATIVE.
fout14: sta fbuffr-1+2,y        ;STORE SIGN OF EXP
        lda #'E'
        sta fbuffr-1+1,y        ;STORE THE "E" CHARACTER.
        txa
        ldx #'0'-1
        sec
fout15: inx                     ;MOVE CLOSER TO OUTPUT VALUE.
        sbc #$0A                ;SUBTRACT 10.
        bcs fout15              ;NOT NEGATIVE YET.
        adc #'0'+$0A            ;GET SECOND OUTPUT CHARACTER.
        sta fbuffr-1+4,y        ;STORE HIGH DIGIT.
        txa
        sta fbuffr-1+3,y        ;STORE	LOW DIGIT.
        lda #0                  ;PUT IN TERMINATOR.
        sta fbuffr-1+5,y
        beq fout20              ;RETURN. (ALWAYS BRANCHES).
fout19: sta fbuffr-1,y          ;STORE THE CHARACTER.
fout17: lda #0                  ;A TERMINATOR.
        sta fbuffr-1+1,y
fout20: lda #<fbuffr
        ldy #>fbuffr
fpwrrt: rts                     ;ALL DONE.
fhalf:  .byte $80               ;1/2
        .byte 0
zero:   .byte 0
        .byte 0
        .byte 0

                                ;POWER OF TEN TABLE

foutbl: .byte $FA,$0A,$1F,0,0           ;-100,000,000 ;10,000,000
        .byte $98,$96,$80,$FF,$F0       ;-1,000,000
        .byte $BD,$C0,0,1,$86           ;100,000
        .byte $A0,$FF,$FF,$D8,$F0       ;-10,000
        .byte 0,0,3,$E8,$FF             ;1000 ;-100
        .byte $FF,$FF,$9C,0,0           ;10
        .byte 0,$0A,$FF,$FF,$FF         ;-1
        .byte $FF
fdcend:

; ----- Exponentiation and square root function -----
;SQUARE ROOT FUNCTION --- SQR(A)
;USE SQR(X)=X^.5
sqr:    jsr movaf               ;MOVE FAC INTO ARG.
        lda #<fhalf
        ldy #>fhalf
        jsr movfm               ;PUT MEMORY INTO FAC.
                                ;LAST THING FETCHED IS FACEXP. INTO ACCX.
;	JMP	FPWRT		;FALL INTO FPWRT.

                                ;EXPONENTIATION ---  X^Y.
                                ;N.B.  0^0=1
                                ;FIRST CHECK IF Y=0. IF SO, THE RESULT IS 1.
                                ;NEXT CHECK IF X=0. IF SO THE RESULT IS 0.
                                ;THEN CHECK IF X.GT.0. IF NOT CHECK THAT Y IS AN INTEGER.
                                ;IF SO, NEGATE X, SO THAT LOG DOESN'T GIVE FCERR.
                                ;IF X IS NEGATIVE AND Y IS ODD, NEGATE THE RESULT
                                ;RETURNED BY EXP.
                                ;TO COMPUTE THE RESULT USE X^Y=EXP((Y*LOG(X)).
fpwrt:  beq exp                 ;IF FAC=0, JUST EXPONENTIATE THAT.
        lda argexp              ;IS X=0?
        bne fpwrt1
        jmp zerof1              ;ZERO FAC.
fpwrt1: ldx #<tempf3            ;SAVE FOR LATER IN A TEMP.
        ldy #>tempf3
        jsr movmf
                                ;Y=0 ALREADY. GOOD IN CASE NO ONE CALLS INT.
        lda argsgn
        bpl fpwr1               ;NO PROBLEMS IF X.GT.0.
        jsr int                 ;INTEGERIZE THE FAC.
        lda #<tempf3            ;GET ADDR OF COMPERAND.
        ldy #>tempf3
        jsr fcomp               ;EQUAL?
        bne fpwr1               ;LEAVE X NEG. LOG WILL BLOW HIM OUT.
                                ;A=-1 AND Y IS IRRELEVANT.
        tya                     ;NEGATE X. MAKE POSITIVE.
        ldy integr              ;GET EVENNESS.
fpwr1:  jsr movfa1              ;ALTERNATE ENTRY POINT.
        tya
        pha                     ;SAVE EVENNESS FOR LATER.
        jsr log                 ;FIND LOG.
        lda #<tempf3            ;MULTIPLY FAC TIMES LOG(X).
        ldy #>tempf3
        jsr fmult
        jsr exp                 ;EXPONENTIATE THE FAC.
        pla
        lsr a                   ;IS IT EVEN?
        bcc negrts              ;YES. OR X.GT.0.
                                ;NEGATE THE NUMBER IN FAC.
negop:  lda facexp
        beq negrts
        lda facsgn
        eor #$FF
        sta facsgn
negrts: rts

; ----- Exponentiation function -----
;FIRST SAVE THE ORIGINAL ARGUMENT AND MULTIPLY THE FAC BY
;LOG2(E). THE RESULT IS USED TO DETERMINE IF OVERFLOW
;WILL OCCUR SINCE EXP(X)=2^(X*LOG2(E)) WHERE
;LOG2(E)=LOG(E) BASE 2. THEN SAVE THE INTEGER PART OF
;THIS TO SCALE THE ANSWER AT THE END. SINCE
;2^Y=2^INT(Y)*2^(Y-INT(Y)) AND 2^INT(Y) IS EASY TO COMPUTE.
;NOW COMPUTE 2^(X*LOG2(E)-INT(X*LOG2(E)) BY
;P(LN(2)*(INT(X*LOG2(E))+1)-X) WHERE P IS AN APPROXIMATION
;POLYNOMIAL. THE RESULT IS THEN SCALED BY THE POWER OF 2
;PREVIOUSLY SAVED.

logeb2: .byte $81,$38,$AA,$3B,$29       ;LOG(E) BASE 2.

expcon: .byte 7                ;DEGREE-1
        .byte $71,$34,$58,$3E,$56       ; .000021498763697
        .byte $74,$16,$7E,$B3,$1B       ; .00014352314036
        .byte $77,$2F,$EE,$E3,$85       ; .0013422634824
        .byte $7A,$1D,$84,$1C,$2A       ; .0096140170119
        .byte $7C,$63,$59,$58,$0A       ; .055505126860
        .byte $7E,$75,$FD,$E7,$C6       ; .24022638462
        .byte $80,$31,$72,$18,$10       ; .69314718608
        .byte $81,0,0,0,0               ; 1.0

exp:
        lda #<logeb2            ;MULTIPLY BY LOG(E) BASE 2.
        ldy #>logeb2
        jsr fmult
        lda facov
        adc #$50
        bcc stold
        jsr incrnd
stold:  sta oldov
        jsr movef               ;TO SAVE IN ARG WITHOUT ROUND.
        lda facexp
        cmp #$88                ;IF ABS(FAC) .GE. 128, TOO BIG.
        bcc exp1
gomldv: jsr mldvex              ;OVERFLOW OR OVERFLOW.
exp1:   jsr int
        lda integr              ;GET LOW PART.
        clc
        adc #$81
        beq gomldv              ;OVERFLOW OR OVERFLOW !!
        sec
        sbc #1                  ;SUBTRACT 1.
        pha                     ;SAVE A WHILE.
        ldx #4+addprc           ;PREP TO SWAP FAC AND ARG.
swaplp: lda argexp,x
        ldy facexp,x
        sta facexp,x
        sty argexp,x
        dex
        bpl swaplp
        lda oldov
        sta facov
        jsr fsubt
        jsr negop               ;NEGATE FAC.
        lda #<expcon
        ldy #>expcon
        jsr poly
        lda #0                  ;MULTIPLY BY POSITIVE 1.0.
        sta arisgn
        pla                     ;GET SCALE FACTOR.
        jsr mldexp              ;MODIFY FACEXP AND CHECK FOR OVERFLOW.
        rts                     ;HAS TO DO JSR DUE TO PULAS IN MULDIV.

; ----- Polynomial evaluator and the random number generator -----
;EVALUATE P(X^2)*X
;POINTER TO DEGREE IS IN [Y,A].
;THE CONSTANTS FOLLOW THE DEGREE.
;FOR X=FAC, COMPUTE:
; C0*X+C1*X^3+C2*X^5+C3*X^7+...+C(N)*X^(2*N+1)
polyx:  sta polypt              ;RETAIN POLYNOMIAL POINTER FOR LATER.
        sty polypt+1
        jsr mov1f               ;SAVE FAC IN FACTMP.
        lda #tempf1
        jsr fmult               ;COMPUTE X^2.
        jsr poly1               ;COMPUTE P(X^2).
        lda #<tempf1
        ldy #>tempf1
        jmp fmult               ;MULTIPLY BY FAC AGAIN.

                                ;POLYNOMIAL EVALUATOR.
                                ;POINTER TO DEGREE IS IN [Y,A].
                                ;COMPUTE:
; C0+C1*X+C2*X^2+C3*X^3+C4*X^4+...+C(N-1)*X^(N-1)+C(N)*X^N.
poly:   sta polypt
        sty polypt+1
poly1:  jsr mov2f               ;SAVE FAC.
        lda (polypt),y
        sta degree
        ldy polypt
        iny
        tya
        bne poly3
        inc polypt+1
poly3:  sta polypt
        ldy polypt+1
poly2:  jsr fmult
        lda polypt              ;GET CURRENT POINTER.
        ldy polypt+1
        clc
        adc #4+addprc
        bcc poly4
        iny
poly4:  sta polypt
        sty polypt+1
        jsr fadd                ;ADD IN CONSTANT.
        lda #<tempf2            ;MULTIPLY THE ORIGINAL FAC.
        ldy #>tempf2
        dec degree              ;DONE?
        bne poly2
randrt: rts                     ;YES.

                                ;PSUEDO-RANDOM NUMBER GENERATOR.
                                ;IF ARG=0, THE LAST RANDOM NUMBER GENERATED IS RETURNED.
                                ;IF ARG .LT. 0, A NEW SEQUENCE OF RANDOM NUMBERS IS
                                ;STARTED USING THE ARGUMENT.
;   TO FORM THE NEXT RANDOM NUMBER IN THE SEQUENCE,
;MULTIPLY THE PREVIOUS RANDOM NUMBER BY A RANDOM CONSTANT
                                ;AND ADD IN ANOTHER RANDOM CONSTANT. THE THEN HO
                                ;AND LO BYTES ARE SWITCHED, THE EXPONENT IS PUT WHERE
                                ;IT WILL BE SHIFTED IN BY NORMAL, AND THE EXPONENT IN THE FAC
                                ;IS SET TO 200 SO THE RESULT WILL BE LESS THAN 1. THIS
                                ;IS THEN NORMALIZED AND SAVED FOR THE NEXT TIME.
                                ;THE HO AND LOW BYTES WERE SWITCHED SO THERE WILL BE A
                                ;RANDOM CHANCE OF GETTING A NUMBER LESS THAN OR GREATER
                                ;THAN .5 .

rmulzc: .byte $98,$35,$44,$7A
raddzc: .byte $68,$28,$B1,$46

rnd:    jsr sign                ;GET SIGN INTO ACCX.
        tax                     ;GET INTO ACCX, SINCE "MOVFM" USES ACCX.
        bmi rnd1                ;START NEW SEQUENCE IF NEGATIVE.

qsetnr: lda #<rndx              ;GET LAST ONE INTO FAC.
        ldy #>rndx
        jsr movfm
        txa                     ;FAC WAS ZERO?
        beq randrt              ;RESTORE LAST ONE.
        lda #<rmulzc            ;MULTIPLY BY RANDOM CONSTANT.
        ldy #>rmulzc
        jsr fmult
        lda #<raddzc
        ldy #>raddzc
        jsr fadd                ;ADD RANDOM CONSTANT.
rnd1:   ldx faclo
        lda facho
        sta faclo
        stx facho               ;REVERSE HO AND LO.

strnex: lda #0                  ;MAKE NUMBER POSITIVE.
        sta facsgn
        lda facexp              ;PUT EXP WHERE IT WILL
        sta facov               ;BE SHIFTED IN BY NORMAL.
        lda #$80
        sta facexp              ;MAKE RESULT BETWEEN 0 AND 1.
        jsr normal              ;NORMALIZE.
        ldx #<rndx
        ldy #>rndx
gmovmf: jmp movmf               ;PUT NEW ONE INTO MEMORY.

; ----- Sine, cosine and tangent functions -----

                                ;COSINE FUNCTION.
                                ;USE COS(X)=SIN(X+PI/2)
cos:    lda #<pi2               ;PNTR TO PI/2.
        ldy #>pi2
        jsr fadd                ;ADD IT IN.
                                ;FALL INTO SIN.

                                ;SINE FUNCTION.
                                ;USE IDENTITIES TO GET FAC IN QUADRANTS I OR IV.
                                ;THE FAC IS DIVIDED BY 2*PI AND THE INTEGER PART IS IGNORED
                                ;BECAUSE SIN(X+2*PI)=SIN(X). THEN THE ARGUMENT CAN BE COMPARED
                                ;WITH PI/2 BY COMPARING THE RESULT OF THE DIVISION
                                ;WITH PI/2/(2*PI)=1/4.
                                ;IDENTITIES ARE THEN USED TO GET THE RESULT IN QUADRANTS
                                ;I OR IV. AN APPROXIMATION POLYNOMIAL IS THEN USED TO
                                ;COMPUTE SIN(X).
sin:    jsr movaf
        lda #<twopi             ;GET PNTR TO DIVISOR.
        ldy #>twopi
        ldx argsgn              ;GET SIGN OF RESULT.
        jsr fdivf
        jsr movaf               ;GET RESULT INTO ARG.
        jsr int                 ;INTEGERIZE FAC.
        lda #0                  ;ALWAYS HAVE THE SAME SIGN.
        sta arisgn
        jsr fsubt               ;KEEP ONLY THE FRACTIONAL PART.
        lda #<fr4               ;GET PNTR TO 1/4.
        ldy #>fr4
        jsr fsub                ;COMPUTE 1/4-FAC.
        lda facsgn              ;SAVE SIGN FOR LATER.
        pha
        bpl sin1                ;FIRST QUADRANT.
        jsr faddh               ;ADD 1/2 TO FAC.
        lda facsgn              ;SIGN IS NEGATIVE?
        bmi sin2
        lda tansgn              ;QUADRANTS II AND III COME HERE.
        eor #$FF
        sta tansgn
sin1:   jsr negop               ;IF POSITIVE, NEGATE IT.
sin2:   lda #<fr4               ;POINTER TO 1/4.
        ldy #>fr4
        jsr fadd                ;ADD IT IN.
        pla                     ;GET ORIGINAL QUADRANT.
        bpl sin3
        jsr negop               ;IF NEGATIVE, NEGATE RESULT.
sin3:   lda #<sincon
        ldy #>sincon
gpolyx: jmp polyx               ;DO APPROXIMATION POLYNOMIAL.

                                ;TANGENT FUNCTION.
tan:    jsr mov1f               ;MOVE FAC INTO TEMPORARY.
        lda #0                  ;REMEMBER WHETHER TO NEGATE.
        sta tansgn
        jsr sin                 ;COMPUTE THE SIN.
        ldx #<tempf3
        ldy #>tempf3
        jsr gmovmf              ;PUT SIGN INTO OTHER TEMP.
        lda #<tempf1
        ldy #>tempf1
        jsr movfm               ;PUT THIS MEMORY LOC INTO FAC.
        lda #0                  ;START OFF POSITIVE.
        sta facsgn
        lda tansgn
        jsr cosc                ;COMPUTE COSINE.
        lda #<tempf3            ;ADDRESS OF SINE VALUE.
        ldy #>tempf3
gfdiv:  jmp fdiv                ;DIVIDE SINE BY COSINE AND RETURN.
cosc:   pha
        jmp sin1

pi2:    .byte $81               ;PI/2
        .byte $49
        .byte $0F
        .byte $DB-addprc
        .byte $A2
twopi:  .byte $83               ;2*PI.
        .byte $49
        .byte $0F
        .byte $DB-addprc
        .byte $A2
fr4:    .byte $7F,0,0,0,0               ;1/4

sincon: .byte 5                ;DEGREE-1
        .byte $84,$E6,$1A,$2D,$1B       ; -14.381383816
        .byte $86,$28,7,$FB,$F8         ; 42.07777095
        .byte $87,$99,$68,$89,1         ; -76.704133676
        .byte $87,$23,$35,$DF,$E1       ; 81.605223690
        .byte $86,$A5,$5D,$E7,$28       ; -41.34170209
        .byte $83,$49,$0F,$DA,$A2       ; 6.2831853070
; ----- Arctangent function -----
;USE IDENTITIES TO GET ARG BETWEEN 0 AND 1 AND THEN USE AN
;APPROXIMATION POLYNOMIAL TO COMPUTE ARCTAN(X).
        .org $F09E
atn:    lda facsgn              ;WHAT IS SIGN?
        pha                     ;(MEANWHILE SAVE FOR LATER.)
        bpl atn1
        jsr negop               ;IF NEGATIVE, NEGATE FAC.
                                ;USE ARCTAN(X)=-ARCTAN(-X) .
atn1:   lda facexp
        pha                     ;SAVE THIS TOO FOR LATER.
        cmp #$81                ;SEE IF FAC .GE. 1.0 .
        bcc atn2                ;IT IS LESS THAN 1.
        lda #<fone              ;GET PNTR TO 1.0 .
        ldy #>fone
        jsr fdiv                ;COMPUTE RECIPROCAL.
                                ;USE ARCTAN(X)=PI/2-ARCTAN(1/X) .
atn2:   lda #<atncon            ;PNTR TO ARCTAN CONSTANTS.
        ldy #>atncon
        jsr polyx
        pla
        cmp #$81                ;WAS ORIGINAL ARGUMENT .LT. 1 ?
        bcc atn3                ;YES.
        lda #<pi2
        ldy #>pi2
        jsr fsub                ;SUBTRACT ARCTAGN FROM PI/2.
atn3:   pla                     ;WAS ORIGINAL ARGUMENT POSITIVE?
        bpl atn4                ;YES.
        jmp negop               ;IF NEGATIVE, NEGATE RESULT.
atn4:   rts                     ;ALL DONE.

atncon: .byte $0B                ;DEGREE-1
        .byte $76,$B3,$83,$BD,$D3       ; -.0006847939119
        .byte $79,$1E,$F4,$A6,$F5       ; .004850942156
        .byte $7B,$83,$FC,$B0,$10       ; -.01611170184
        .byte $7C,$0C,$1F,$67,$CA       ; .03420963805
        .byte $7C,$DE,$53,$CB,$C1       ; -.05427913276
        .byte $7D,$14,$64,$70,$4C       ; .07245719654
        .byte $7D,$B7,$EA,$51,$7A       ; -.08980239538
        .byte $7D,$63,$30,$88,$7E       ; .1109324134
        .byte $7E,$92,$44,$99,$3A       ; -.1428398077
        .byte $7E,$4C,$CC,$91,$C7       ; .1999991205
        .byte $7F,$AA,$AA,$AA,$13       ; -.3333333157
        .byte $81,0,0,0,0               ; 1.0

; =================================================================================================
; From here on it’s all MacApple2’s: what Applesoft has beyond Microsoft’s BASIC.
; =================================================================================================

; ----- Starting -----
; What’s copied to CHRGET, and the first random number.
initat: inc txtptr
        bne chzgot
        inc txtptr+1
chzgot: lda $EA60               ;A LOAD WITH AN EXT ADDR.
        cmp #':'                ;IS IT A ":"?
        bcs chzrts              ;IT IS .GE. ":"
        cmp #' '                ;SKIP SPACES.
        beq initat
        sec
        sbc #'0'                ;ALL CHARS .GT. "9" HAVE RET'D SO
        sec
        sbc #256-'0'            ;SEE IF NUMERIC.
chzrts: rts
        .byte 128,79,199,82,88  ;THE INITIAL RANDOM NUMBER.
initen:

        .org $F128
cold:   ldx #255                ;MAKE IT LOOK DIRECT IN CASE OF ERROR MESSAGE.
        stx curlin+1
        ldx #stkend-256
        txs
        ldx #initen-initat
movchg: lda initat-1,x
        sta chrget-1,x
        dex
        bne movchg
        ldx #6
coldv:  lda vecs-1,x
        sta $FF,x               ;(which is $00 on)
        dex
        bne coldv
        lda #76                 ;JMP INSTRUCTION.
        sta usrpok
        sta jmper
        lda #<fcerr
        sta usrpok+1
        lda #>fcerr
        sta usrpok+2
        stx trcflg
        stx lock
        stx onerr
        stx ormask
        stx bits
        stx lastpt+1
        txa
        pha                     ;PUT ZERO AT THE END OF THE STACK SO FNDFOR WILL STOP
        inx
        stx speedz
        stx buf-3               ;SET PRE-BUF BYTES NON-ZERO FOR CHEAD
        stx buf-4
        stx txttab              ;$0801, with a zero in front
        lda #strsiz
        sta four6
        lda #tempst
        sta temppt
        ldy #8
        sty txttab+1
        dex
        stx $0800
; How much there is: from the top down, the first page that keeps what it’s given.
        stx linnum
        ldy #0
        ldx #$C0
sizing: dex
        stx linnum+1
        lda (linnum),y
        eor #1
        sta (linnum),y
        eor (linnum),y
        bne sizing
        lda (linnum),y          ;(and as it was)
        eor #1
        sta (linnum),y
        inx
        sty memsiz
        stx memsiz+1
        jsr scrtch
        jmp ready

vecs:   jmp ready
        jmp strout

; ----- Odds and ends -----
        .org at_upper
; A character of the line that’s being typed, as a capital.
upper:  lda bufofs,x
        .if iie                 ;(a II+’s GETLN has seen to it)
        cmp #'a'
        bcc upper1
        cmp #'z'+1
        bcs upper1
        sbc #31                 ;(carry’s clear)
upper1:
        .endif
        rts
        .org at_getnm
getnm:  jsr frmnum
        jmp getadr
        .org at_trclin
; TRACE, at the start of each statement.
trclin: ldx curlin+1
        inx
        beq trcrts
        lda #'#'
        jsr outdo
        lda curlin+1
        ldx curlin
        jsr linprt
        jmp outspc
trcrts: rts
        .org at_lstout
; LIST’s characters, with a new line before the edge, and its words.
lstout: pha
        jsr lstedg
        pla
        jmp outdo
lstedg: ldx #32
        .if iie
        lda wndwdth
        cmp #41
        bcc lsted1
        sbc #8
        tax
lsted1:
        .endif
        cpx ch
        bcs lstrts
        jsr crdo
        ldx #5
lsted2: jsr outspc
        dex
        bne lsted2
lstrts: rts
        .org at_lsttok
lsttok: sec
        sbc #127                ;GET RID OF SIGN BIT AND ADD 1.
        pha
        jsr lstedg
        jsr outspc
        pla
        tax                     ;MAKE IT A COUNTER.
        lda #<reslst
        sta index
        lda #>reslst
        sta index+1
        ldy #0
        beq lstto2
lstto1: lda (index),y
        jsr lstinc
        asl a                   ;END OF ENTRY?
        bcc lstto1
lstto2: dex                     ;IS THIS THE RES'D WORD?
        bne lstto1
lstto3: lda (index),y
        php
        and #127
        jsr outdo
        jsr lstinc
        plp
        bpl lstto3
        rts
lstinc: inc index
        bne lstin1
        inc index+1
lstin1: rts
        .org at_pop
pop:    beq pop1
        rts
pop1:   ldx #0
        jmp retu0
        .org at_setvar
setvar: lda prgend
        ldy prgend+1
        sta vartab
        sty vartab+1
        rts
setend: lda vartab
        ldy vartab+1
        sta prgend
        sty prgend+1
        rts
        .org at_popret
; RETURN and POP, having found the GOSUB.
popret: pla
        bit charac
        bpl popdro
        pla
        sta curlin              ;GET LINE NUMBER "GOSUB" WAS FROM.
        pla
        sta curlin+1
        pla
        sta txtptr              ;GET TEXT PNTR FROM "GOSUB".
        pla
        sta txtptr+1
        jmp data
popdro: pla
        pla
        pla
        pla
        rts
        .org at_comma
; A comma: on to the next column of 16, or the next line if that’s nearly the end of this one.
comma:  lda wndwdth
        sbc #clmwid             ;(and one more, as the carry’s clear)
        bcc comcr
        cmp ch
        bcc comcr
        lda ch
        ora #$F0
        eor #$FF
        tax
        inx
        jmp xspac
comcr:  jsr crdo
        jmp notabr
        .org at_scrnf
; SCRN(X,Y)
scrnf:  jsr chrget
        jsr plotxy
        ldy first
        jsr scrn
        tay
        jsr sngflt
        jmp chkcls

        .org at_call
call:   jsr getnm
        jmp (linnum)
        .org at_innum
innum:  jsr getbyt
        txa
        jmp inport
        .org at_prnum
prnum:  jsr getbyt
        txa
        jmp outport
; Two numbers for lo-res: the first to FIRST, less than 40, and the second to A, less than 48.
        .org at_plotxy
plotxy: jsr getbyt
        cpx #40
        bcs goerr
        stx first
        jsr combyt
ploty:  cpx #48
        bcs goerr
        txa
        rts
linfns: jsr getbyt              ;A,B AT C
        stx first
        jsr combyt
        stx v2
        lda #attk
        jsr synchr
        jsr getbyt
        jmp ploty
vtabs:  jsr getbyt
        dex
        cpx #24
        bcs goerr
        txa
        jmp tabv
goerr:  jmp fcerr
        .org at_plot
plot:   jsr plotxy
        ldy first
        jmp gr_plot
        .org at_hlin
hlin:   jsr linfns
        ldy v2
        sty h2
        ldy first
        jmp hline
        .org at_vlin
vlin:   jsr linfns
        tay
        lda first
        jmp vline
        .org at_colour
colour: jsr getbyt
        txa
        jmp setcol
        .org at_speed
speed:  jsr getbyt
        dex
        txa
        eor #$FF
        sta speedz              ;(256 less it)
        rts
        .org at_trace
trace:  lda #$80
        .byte $2C
notrace: lda #0
        sta trcflg
        rts
        .org at_inverse
inverse: ldy #$3F
        .byte $2C
normvid: ldy #$FF
        lda #0
        beq style
flash:  ldy #$7F
        lda #$40
style:  sta ormask
        jmp setifl
        .org at_himem
himem:  jsr getnm
himem1: ldx linnum
        ldy linnum+1
        cpx strend
        tya
        sbc strend+1
        bcc gomerr
        stx memsiz
        sty memsiz+1
        stx fretop
        sty fretop+1
        rts
lomem:  jsr getnm
        ldx linnum
        tay
        cpx prgend
        tya
        sbc prgend+1
        bcc gomerr
        cpy memsiz+1
        bcs gomerr
        stx vartab
        sty vartab+1
        jmp clearc
gomerr: jmp omerr
        .org at_onerrs
onerrs: lda #gototk
        jsr synchr
        ldx #1                  ;where it is, and the line
onerr1: lda txtptr,x
        sta onetxt,x
        lda curlin,x
        sta onelin,x
        dex
        bpl onerr1
        stx onerr               ;($FF)
        jmp data
        .org $F2E9
handler: stx errnum
        ldx remstk
        stx errstk
        txs
        ldx #1
handl1: lda curlin,x            ;where it was goes to where RESUME looks,
        sta errtxt,x
        lda oldtxt,x
        sta errpos,x
        lda onelin,x            ;and it’s off to ONERR’s GOTO
        sta curlin,x
        lda onetxt,x
        sta txtptr,x
        dex
        bpl handl1
        ldx #tempst             ;(strings it was in the middle of are let go)
        stx temppt
        lda #0
        sta subflg
        sta lastpt+1
        jsr chrgot
        jsr goto
        jmp newstt
        .org $F318
resume: ldx #1
resum1: lda errtxt,x
        sta curlin,x
        lda errpos,x
        sta txtptr,x
        dex
        bpl resum1
        ldx errstk
        txs
        jmp newstt
        .org at_del
; DEL A,B
del:    bcs gosner
        jsr linget
        lda linnum
        pha
        lda linnum+1
        pha
        lda #','
        jsr synchr
        jsr linget
        bne gosner
        jsr setvar
        lda linnum
        sta opptr
        lda linnum+1
        sta opptr+1
        pla
        sta linnum+1
        pla
        sta linnum
del1:   jsr fndlin
        ldy #1
        lda (lowtr),y
        beq del2
        lda opptr
        iny
        cmp (lowtr),y
        lda opptr+1
        iny
        sbc (lowtr),y
        bcc del2
        jsr delline
        jsr lnkprg              ;(or the next would be looked for by the old links)
        jmp del1
del2:   jmp fini
gosner: jmp snerr
        .org at_delline
; Takes out the line at LOWTR.
delline: ldy #1
        lda (lowtr),y
        sta index1+1
        lda vartab
        sta index1
        lda lowtr+1             ;SET TRANSFER TO.
        sta index2+1
        lda lowtr
        dey
        sbc (lowtr),y           ;COMPUTE NEGATIVE LENGTH.
        clc
        adc vartab              ;COMPUTE NEW VARTAB.
        sta vartab
        sta index2              ;SET LOW OF TRANS TO.
        lda vartab+1
        adc #255
        sta vartab+1            ;COMPUTE HIGH OF VARTAB.
        sbc lowtr+1             ;COMPUTE NUMBER OF BLOCKS TO MOVE.
        tax
        sec
        lda lowtr
        sbc vartab              ;COMPUTE OFFSET.
        tay
        bcs qdect1              ;IF VARTAB.LE.LOWTR,
        inx                     ;DECR DUE TO CARRY, AND
        dec index2+1            ;DECREMENT STORE SO CARRY WORKS.
qdect1: clc
        adc index1
        bcc mloop
        dec index1+1
        clc                     ;FOR LATER ADCQ
mloop:  lda (index1),y
        sta (index2),y
        iny
        bne mloop               ;BLOCK DONE?
        inc index1+1
        inc index2+1
        dex
        bne mloop               ;DO ANOTHER BLOCK. ALWAYS.
        jmp setend
        .org $F390
gr:     lda lores
        lda mixset
        jmp setgr
        .org $F399
text:   lda lowscr
        jmp settxt
; ----- Hi-res -----
        .org $F3D8
hgr2:   lda #$40
        ldx #1                  ;page 2, and no text
        bne hgr1
        .org $F3E2
hgr:    lda #$20
        ldx #0
hgr1:   sta hgrpag
        lda lowscr,x
        txa
        eor #1
        tax
        jmp hgr3
        .org at_hgr3
hgr3:   lda mixclr,x
        lda hires
        lda txtclr
        jmp hclr
        .org $F3F2
hclr:   lda #0
        sta hcolor1
        .org $F3F6
bkgnd:  jmp bkgnd1
; The colour of the last dot, all over: HX is what’s different between one column and the next.
        .org at_bkgnd1
bkgnd1: jsr hturns
        sta hx
        lda hgrpag
        sta gbasl+1
        ldy #0
        sty gbasl
        ldx #32
        lda hcolor1
bkgnd2: sta (gbasl),y
        eor hx
        iny
        bne bkgnd2
        inc gbasl+1
        dex
        bne bkgnd2
        rts
; Finds the byte and the bit for a place: A is how far down, X and Y (low and high) how far across.
        .org $F411
hposn:  jsr hpos1
hposc:  lda hgrclr
        sta hcolor1
        tya
        lsr a
        bcs hshift
        rts
; The next column’s colour. If there’s a dot on and the next one off, they’re the other way round a byte along.
hshift: jsr hturns
        eor hcolor1
        sta hcolor1
        rts
hturns: lda hcolor1
        lsr a
        eor hcolor1             ;(bit 0’s now whether the first two are different)
        lsr a
        lda #0
        bcc hturn1
        lda #$7F
hturn1: rts
hpos1:  sta hgry
        stx hgrx
        sty hgrx+1
        jsr hbase
        lda hgrx
        ldx hgrx+1
        jmp hdiv
        .org $F457
hplot0: jsr hposn
hdot:   lda hmask                ;one dot, in the colour
        eor #$FF
        and (gbasl),y
        sta (gbasl),y
        lda hcolor1
        and hmask
        ora (gbasl),y
        sta (gbasl),y
        rts
        .org at_hdiv
; The column in Y and the bit in HMASK, from A and X (low and high).
hdiv:   ldy #255
        inx
hdiv1:  sec
hdiv2:  iny
        sbc #7
        bcs hdiv2
        dex                     ;(there may be 256 to borrow from)
        bne hdiv1
        adc #7
        tax
        lda hbits,x
        sta hmask
        sty hbyte
        rts
        .org at_hbits
hbits:  .byte $81,$82,$84,$88,$90,$A0,$C0
        .org at_hmove
; Which way: up, right, down or left, from 0. A shape can go off one side and come on at the other.
hmove:  lsr a
        bcs hmove1
        lsr a
        bcs hdown
hup:    dec hgry                ;a line up,
        dec hgry
hdown:  inc hgry                ;or down (off the bottom’s only the holes between lines: it does no harm)
hbase:  lda hgry
        lsr a
        lsr a
        lsr a
        jsr gbascalc
        lda hgry
        and #7
        asl a
        asl a
        ora hgrpag
        eor #4                  ;(text’s at $0400)
        eor gbasl+1
        sta gbasl+1
        rts
hmove1: lsr a
        lda hmask
        bcs hleft
hright: asl a                   ;(the top bit goes, and there’s another if it’s gone off this byte)
        bpl hstep
        iny
        cpy #40
        bcc hrigh1
        ldy #0
hrigh1: lda #1
        bne hcross
hleft:  and #$7F
        lsr a
        bne hstep
        dey
        bpl hleft1
        ldy #39
hleft1: lda #$40
hcross: jsr hstep
        jmp hshift
hstep:  ora #$80
        sta hmask
        rts
; Where line HGRY starts: that’s where the row of text it’d be in starts, 4 pages on for each line down the row.
; A line from the last place to A and X (low and high) across, Y down, a step at a time across or down.
; What it’s got wrong so far is in HERR: a step across adds the height to it, a step down takes the width off.
        .org $F53A
hglin:  sta hdx
        stx hdx+1
        sty hdy
        lda hgry
        ldx hgrx
        ldy hgrx+1
        jsr hpos1
        sec
        lda hdx
        sbc hgrx
        pha
        lda hdx+1
        sbc hgrx+1
        ldx hdx                 ;(where it’ll be)
        stx hgrx
        ldx hdx+1
        stx hgrx+1
        sta hdx+1
        pla
        sta hdx
        ror hquad
        bmi hglin2
        sec
        lda #0
        sbc hdx
        sta hdx
        lda #0
        sbc hdx+1
        sta hdx+1
hglin2: jmp hglin0
        .org $F5CB
; Where it is, from the byte and the bit.
hfind:  sty hbyte
        tya
        ldx #0
        stx hgrx+1
        asl a
        asl a
        asl a                   ;(320 at most, so the carry counts)
        rol hgrx+1
        sec
        sbc hbyte
        bcs hfind1
        dec hgrx+1
hfind1: sta hgrx
        lda hmask
hfind2: lsr a
        bcs hfind3
        inc hgrx
        bne hfind2
        inc hgrx+1
        bne hfind2
hfind3: rts
; A shape: X and Y (low and high) point to it, and A’s how far round. In 64ths.
        .org $F601
drawsh: stx shapel
        sty shapel+1
        .org $F605
drawag: clc                     ;(the same shape again)
        jmp shape2
        .org $F65D
xdrawsh: stx shapel
        sty shapel+1
        .org $F661
xdrawag: sec
        jmp shape2
        .org $F6B9
; Hi-res’s two numbers: A’s how far down, X and Y (low and high) how far across.
hfns:   jsr getnm
        lda linnum
        cmp #<280
        lda linnum+1
        sbc #>280
        bcs gofce
        jsr combyt              ;(which leaves LINNUM alone)
        cpx #192
        bcs gofce
        txa
        ldx linnum
        ldy linnum+1
        rts
gofce:  jmp fcerr
        .org $F6E9
hcolor: jsr getbyt
        cpx #8
        bcs gofce
        .org $F6F0
sethcol: lda hctab,x
        sta hgrclr
        rts
hctab:  .byte $00,$2A,$55,$7F,$80,$AA,$D5,$FF
        .org at_hplot
hplot:  cmp #totk
        beq hplot2
        jsr hfns
        jsr hplot0
hplot1: jsr chrgot
        cmp #totk
        bne hplrts
hplot2: jsr chrget
        jsr hfns
        tay
        txa
        ldx linnum+1            ;(HFNS has left it there)
        jsr hglin
        jmp hplot1
hplrts: rts
        .org at_rot
rot:    jsr getbyt
        stx hrot
        rts
        .org at_scale
scale:  jsr getbyt
        stx hscale
        rts
        .org at_xdraw
; DRAW and XDRAW: which shape, and AT where, or where the last thing ended.
xdraw:  sec
        .byte $24
draw:   clc
        php
        jsr getbyt
        txa
        beq drwbad
        ldy #0
        cmp (hshtab),y          ;(as many as the table says)
        beq xdraw1
        bcs drwbad
xdraw1:                         ;where it’s got how far on the shape is
        asl a
        tay
        lda hshtab
        sta shapel
        lda hshtab+1
        adc #0
        sta shapel+1
        clc
        lda (shapel),y
        adc hshtab
        tax
        iny
        lda (shapel),y
        adc hshtab+1
        stx shapel
        sta shapel+1
        jmp drwat
drwbad: jmp fcerr
        .org at_drwat
drwat:  lda hgry
        ldx hgrx
        ldy hgrx+1
        pha
        jsr chrgot
        cmp #attk
        bne drwat1
        pla
        jsr chrget
        jsr hfns
        pha
drwat1: pla
        jsr hposn
        lda hrot
        plp
        jmp shape2
        .org $F7D9
getarypt:                       ;an array by its name, for STORE and RECALL
        .if iie
        lda #$40
        sta subflg
        jsr ptrget
        jmp getar1
        .else
        ldx #errod              ;(it’s never found)
        jmp error
        .endif
        .org at_htab
htab:   jsr getbyt
        dex
htab1:  cpx #40
        bcc htab2
        .if iie
        cpx wndwdth
        bcc htab2
        .endif
        txa
        sbc #40
        tax
        jsr crdo
        jmp htab1
htab2:  stx ch
        rts

; ----- What didn’t fit where it’s called from -----
; The rest of HGLIN: how far down, and the walk. HQUAD’s bit 7 is for down, and bit 6 for right.
        .org at_hglin0
hglin0: sec
        lda hdy
        sbc hgry
        ror hquad
        bmi hglin3
        eor #$FF
        clc
        adc #1
hglin3: sta hdy
        clc                     ;as many steps as both together
        adc hdx
        tax
        lda hdx+1
        adc #0
        sta hcount
        sec                     ;(half of one less the other shares the mistake out)
        lda hdy
        sbc hdx
        sta herr
        lda #0
        sbc hdx+1
        cmp #$80
        ror a
        sta herr+1
        ror herr
hglin4: jsr hdot
        txa
        bne hglin5
        dec hcount
        bmi hglrts
hglin5: dex
        lda herr+1
        bmi hglin7
        lda herr
        sec
        sbc hdx
        sta herr
        lda herr+1
        sbc hdx+1
        sta herr+1
        lda #2
        bit hquad
        bmi hglin6
        lda #0
        beq hglin6
hglin7: lda herr
        clc
        adc hdy
        sta herr
        bcc hglin8
        inc herr+1
hglin8: lda #1
        bit hquad
        bvs hglin6
        lda #3
hglin6: jsr hmove
        jmp hglin4
hglrts: rts
        .org at_shape2
; A shape’s vectors, three to a byte: each is a direction (up, right, down, left) and whether there’s a dot first.
; What’s turned goes along both ways at once, by a table: the overflows are the moves.
shape2: sta hturn
        ror hxor                ;(bit 7’s for XDRAW)
        ldy hbyte
        ldx #0
        stx hcoll
        lda #$80
        sta hfracx
        sta hfracy
shape3: lda (shapel,x)
        beq shaped
shape4: pha
        jsr hvect
        pla
        lsr a
        lsr a
        lsr a
        bne shape4
        tax
        inc shapel
        bne shape3
        inc shapel+1
        bne shape3
shaped: jmp hfind
        .org at_hvect
hvect:  sta hquad
        asl a                   ;the direction’s quarters of a turn
        asl a
        asl a
        asl a
        clc
        adc hturn
        sta hang
        and #15
        tax
        lda hcos,x
        sta hmain
        txa
        eor #15
        tax
        lda hcos+1,x
        sta hside
        lda hang
        lsr a
        lsr a
        lsr a
        lsr a
        sta hang                ;which way’s the main one
        ldx hscale
        stx first
hvect1: lda hquad
        and #4
        beq hvect2
        jsr hblot
hvect2: ldx #1                  ;the main one, and then the other
hvect3: lda hside,x
        beq hvect4
        sec
        adc hfracx,x
        sta hfracx,x
        bcc hvect4
        txa                     ;(the other’s a quarter further round)
        eor #1
        clc
        adc hang
        jsr hmove
hvect4: dex
        bpl hvect3
        dec first
        bne hvect1
        rts
        .org at_hcos
n32768: .byte 144,128,0,0,0     ;-32768.
hcos:   .byte 255,254,250,244,236,225,212,197,180,161,141,120,97,73,49,24,0
        .org at_hblot
hblot:  lda (gbasl),y           ;(PEEK(234) counts the dots that were lit already)
        and hmask
        and #$7F
        beq hblot1
        inc hcoll
hblot1: bit hxor
        bmi hblot2
        jmp hdot
hblot2: lda hmask
        and #$7F
        eor (gbasl),y
        sta (gbasl),y
        rts
; STORE, RECALL and SHLOAD go through the Monitor’s tape routines, which a II+ hasn’t got: there they say ERR. The room
; that saves is where its disassembler keeps the names, and some more of it’s in the other gaps.
        .org at_spare
        .if !iie
        .include "names.asm"
        .else
; Finds an array by its name: LOWTR’s where it starts.
getar1: lda #0
        sta subflg
        ldx arytab
        lda arytab+1
getar2: stx lowtr
        sta lowtr+1
        cpx strend
        bne getar3
        cmp strend+1
        beq getar5
getar3: ldy #0
        lda (lowtr),y
        iny
        cmp varnam
        bne getar4
        lda (lowtr),y
        cmp varnam+1
        beq getar6
getar4: iny
        clc
        lda (lowtr),y
        adc lowtr
        tax
        iny
        lda (lowtr),y
        adc lowtr+1
        bcc getar2
getar5: ldx #errod
        jmp error
getar6: rts
; STORE and RECALL: an array of numbers, from its dimensions on, to A1 and A2 for the Monitor.
arydat: jsr getarypt
        jsr chknum
        lda lowtr
        clc
        adc #4
        sta a1l
        lda lowtr+1
        adc #0
        sta a1l+1
        ldy #2
        lda (lowtr),y
        clc
        adc lowtr
        tax
        iny
        lda (lowtr),y
        adc lowtr+1
        tay
seta2:  txa                     ;(one less)
        bne seta21
        dey
seta21: dex
        stx a2l
        sty a2l+1
        rts
store:  jsr arydat
        jmp write
recall: jsr arydat
        jmp readtp
shload: jsr vartio
        dec a2l                 ;(two bytes: how long it is)
        jsr readtp
        ldx memsiz              ;it ends just under where HIMEM: was, and then that’s at its start
        ldy memsiz+1
        jsr seta2
        sec
        lda memsiz
        sbc linnum
        sta linnum
        sta a1l
        sta hshtab
        lda memsiz+1
        sbc linnum+1
        sta linnum+1
        sta a1l+1
        sta hshtab+1
        jsr himem1
        jmp readtp
        .endif
        .if !iie
        .org at_store
store:
recall:
shload: jsr write
        jmp data
        .endif
