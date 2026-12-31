; Lanterns: let go over a lake at night, in double hi-res's sixteen colours. Any key lets another one go, and
; ESC stops.
;
; Written for MacApple2; it takes a IIe with 128K. Seven dots of colour are four bytes, two of them in the other
; memory, so a lantern is kept to a column that wide, and there are twenty. The picture with no lanterns is at
; $4000 and $6000, for putting back.

COUNT   = 20                    ; one for each column
SHORE   = 126                   ; the first line of the water
TALL    = 16                    ; lines in a lantern
STORE80 = $C001
COL80   = $C00D
VBL     = $C019
DOUBLE  = $C05E

row     = $06
back    = $08
pic     = $EB
mask    = $ED
x0      = $19
line    = $1A
temp    = $1B
colour  = $1C
first   = $1D
second  = $1E
level   = $1F
dots    = $CE
frame   = $CF
seed    = $D7
which   = $E3
top     = $E4
column  = $E5
flip    = $E6
bank    = $E7
bits    = $FA                   ; four bytes, for seven dots
last    = $FE

        .org $0C00
        .run start

start:
        lda $FBB3
        cmp #$06
        beq @go
        ldx #0
@say    lda sorry,x
        beq @said
        jsr $FDED
        inx
        bne @say
@said   rts
@go     jsr rows
        jsr sines
        lda #$A7
        sta seed
        lda #0
        sta frame
        sta STORE80
        sta COL80
        lda DOUBLE
        lda PAGE1
        lda HIRES
        lda FULL
        lda GRAPHICS
        lda #15                 ; the four bytes of each colour, all across
        sta which
@colour ldx #6
        lda which
@seven  sta seven,x
        dex
        bpl @seven
        ldx #0
        jsr pack
        lda which
        asl a
        asl a
        tax
        ldy #0
@four   lda bits,y
        sta patterns,x
        inx
        iny
        cpy #4
        bne @four
        dec which
        bpl @colour
        jsr paint
        jsr keep
        jsr pictures
        lda #0
        ldx #COUNT-1
@none   sta alive,x
        dex
        bpl @none
        lda #10
        sta which

loop:
@in     lda VBL                 ; (it's clear while there's no picture)
        bpl @in
@out    lda VBL
        bmi @out
        inc frame
        lda frame               ; one every second, up to twelve of them
        cmp #56
        bcc @keys
        lda #0
        sta frame
        ldx #COUNT-1
        ldy #0
@how    lda alive,x
        beq @not
        iny
@not    dex
        bpl @how
        cpy #12
        bcs @keys
        jsr launch
@keys   lda KBD
        bpl @rise
        sta STROBE
        cmp #ESC
        beq @leave
        jsr launch
@rise   ldx #COUNT-1
@each   stx column
        lda alive,x
        beq @next
        dec until,x
        bne @next
        lda pace,x
        sta until,x
        jsr rise
@next   ldx column
        dex
        bpl @each
        jmp loop
@leave  lda DOUBLE+1
        sta COL80-1
        sta STORE80-1
        jmp leave

; Another, from a column that hasn't got one, or from nowhere if they all have.
launch:
        jsr random
        and #15
        tax
        ldy #COUNT
@try    inx
        cpx #COUNT
        bcc @in
        ldx #0
@in     lda alive,x
        beq @here
        dey
        bne @try
        rts
@here   lda #SHORE-TALL-1
        sta height,x
        jsr random
        and #3                  ; far, middling, or near, and the near ones go faster
        cmp #3
        bne @kind
        lda #2
@kind   sta kind,x
        tay
        lda paces,y
        sta pace,x
        sta until,x
        jsr random
        sta sway,x
        inc alive,x
        rts

; Up a line. X is its column. Its bottom line is empty, so what was there goes as it's drawn.
rise:
        inc sway,x
        lda sway,x
        asl a
        asl a
        tay
        lda sine,y              ; 0, 1 or 2 dots along
        ldy #0
        cmp #80
        bcc @side
        iny
        cmp #176
        bcc @side
        iny
@side   tya
        ldy kind,x
        clc
        adc threes,y
        tay
        lda piclo,y
        sta pic
        lda pichi,y
        sta pic+1
        dec height,x
        lda height,x
        cmp #256-TALL           ; gone over the top
        bne @on
        lda #0
        sta alive,x
@on     lda height,x
        sta top
        lda #0
        sta flip
        jsr show
; And in the water, half as far down as it's up, upside down, and every other line.
        ldx column
        lda #SHORE-TALL
        sec
        sbc height,x
        lsr a
        sta top
        lsr a                   ; (and a little more, so that it's all gone at the end)
        lsr a
        lsr a
        lsr a
        clc
        adc top
        adc #SHORE-1
        sta top
        lda #1
        sta flip
; Sixteen lines from PIC, at line TOP of COLUMN: first the bytes in the other memory.
show:
        lda column
        asl a
        sta x0
        lda pic
        clc
        adc #TALL*4
        sta mask
        lda pic+1
        adc #0
        sta mask+1
        lda #0
        sta dots
        sta bank
        sta PAGE2
@bank   lda top
        sta line
        lda #0
        sta which
@line   ldx line
        cpx #192
        bcc @there
        jmp @skip
@there  lda rowlo,x
        sta row
        sta back
        lda rowhi,x
        sta row+1
        ldy bank                ; $4000 is the other memory's, and $6000 this one's
        clc
        adc backs,y
        sta back+1
        lda flip
        beq @up
        lda line                ; the water's lines keep still, while what's in them goes by
        lsr a
        bcs @clear
        lda #TALL-1
        sec
        sbc which
        bpl @get
@clear  ldy x0
        lda (back),y
        sta (row),y
        iny
        lda (back),y
        sta (row),y
        jmp @skip
@up     lda which
@get    asl a
        asl a
        ora bank
        tay
        lda (mask),y
        sta temp
        lda (pic),y
        sta colour
        iny
        iny
        lda (mask),y
        sta first
        lda (pic),y
        sta second
        ldy x0
        lda (back),y
        and temp
        ora colour
        sta (row),y
        iny
        lda (back),y
        and first
        ora second
        sta (row),y
@skip   inc line
        inc which
        lda which
        cmp #TALL
        bne @line
        sta PAGE1
        inc bank
        lda bank
        cmp #2
        beq @far0
        jmp @bank
@far0   rts
backs:  .byte $20,$40

; ----- What a lantern looks like -----
; Makes each of the three, each at three places across: TALL lines of four bytes, and then as many again of what
; shows through.
pictures:
        lda #0
        sta which
@each   ldx which
        lda piclo,x
        sta pic
        clc
        adc #TALL*4
        sta mask
        lda pichi,x
        sta pic+1
        adc #0
        sta mask+1
        lda #0
        sta line
@line   ldx which
        ldy kinds,x             ; five dots of it from here
        lda line
        asl a
        asl a
        clc
        adc line
        adc shapelo,y
        sta back
        lda shapehi,y
        adc #0
        sta back+1
        lda sides,x
        sta top
        ldx #0
@dot    txa
        sec
        sbc top
        bcc @clear
        cmp #5
        bcs @clear
        tay
        lda (back),y
        bne @lit
@clear  lda #0
        sta seven,x
        lda #15
        sta holes,x
        bne @on
@lit    sta seven,x
        lda #0
        sta holes,x
@on     inx
        cpx #7
        bne @dot
        ldx #0
        jsr pack
        lda line
        asl a
        asl a
        tay
        ldx #0
@put    lda bits,x
        sta (pic),y
        iny
        inx
        cpx #4
        bne @put
        ldx #7
        jsr pack
        lda line
        asl a
        asl a
        tay
        ldx #0
@put2   lda bits,x
        sta (mask),y
        iny
        inx
        cpx #4
        bne @put2
        inc line
        lda line
        cmp #TALL
        bne @line
        inc which
        lda which
        cmp #9
        beq @done
        jmp @each
@done   rts

; Seven dots of four bits, from SEVEN,X, as four bytes of seven, the lowest bit first. The numbers are lo-res's,
; which are a bit round from how double hi-res has them.
pack:
        ldy #0
        lda #$40
        sta temp                ; a 1 that says when there are seven
        lda #7
        sta dots
@dot    lda seven,x
        lsr a
        bcc @low
        ora #8
@low    sta colour
        lda #4
        sta level
@bit    lsr colour
        ror temp
        bcc @more
        lda temp                ; (seven are in bits 1 to 7)
        lsr a
        sta bits,y
        iny
        lda #$40
        sta temp
@more   dec level
        bne @bit
        inx
        dec dots
        bne @dot
        rts

; ----- The picture -----
paint:
        lda #0
        sta line
@line   jsr sky
        inc line
        lda line
        cmp #192
        bne @line
; Stars, not too near the hills.
        lda #70
        sta which
@star   jsr random
        lsr a
        cmp #92
        bcs @star
        sta line
        jsr random
        cmp #140
        bcs @star
        tax
        jsr random
        and #3
        tay
        lda stars,y
        jsr plot
        dec which
        bne @star
; The moon, and what there is of it in the water.
        lda #0
        sta which
@moon   lda which
        clc
        adc #22
        sta line
        ldy which
        lda moon,y
        sta top
        lda #15
        jsr across
        inc which
        lda which
        cmp #20
        bne @moon
        lda #SHORE+6
        sta line
@glint  jsr random
        and #3
        adc #1
        sta top
        lda #7
        jsr across
        lda line
        clc
        adc #3
        sta line
        cmp #180
        bcc @glint
; Two rows of hills, the further one blue, and windows on the nearer.
        ldx #139
@hill   txa
        asl a
        adc #40
        tay
        lda sine,y
        lsr a
        lsr a
        lsr a
        sta temp
        txa
        eor #$FF
        asl a
        asl a
        tay
        lda sine,y
        lsr a
        lsr a
        lsr a
        lsr a
        adc temp
        eor #$FF
        sec
        adc #SHORE-2
        ldy #2
        jsr down
        txa
        sta temp
        lsr a
        adc temp
        adc #130
        tay
        lda sine,y
        lsr a
        lsr a
        lsr a
        lsr a
        eor #$FF
        sec
        adc #SHORE-1
        ldy #0
        jsr down
        dex
        cpx #255
        bne @hill
        lda #11
        sta which
@window ldy which
        ldx windows,y
        lda #SHORE-3
        sta line
        lda #13
        jsr plot
        lda #SHORE+3            ; and in the water
        sta line
        ldy which
        ldx windows,y
        lda #8
        jsr plot
        dec which
        bpl @window
        rts

; From line A to the shore at X, in colour Y.
down:
        sta line
        sty top
@each   lda top
        jsr plot
        inc line
        lda line
        cmp #SHORE
        bne @each
        rts

; TOP dots each way from the moon's middle, in colour A.
across:
        sta level
        lda #100
        sec
        sbc top
        tax
        asl top
@each   lda level
        jsr plot
        inx
        dec top
        bne @each
        rts

; One dot, at X on LINE, in colour A. X is kept.
plot:
        sta colour
        stx x0
        ldy #0
        txa
@seven  cmp #7                  ; which column, and how far along it
        bcc @in
        sbc #7
        iny
        iny
        bne @seven
@in     sty column
        sta temp
        ldy line
        lda rowlo,y
        sta row
        lda rowhi,y
        sta row+1
        asl colour              ; four bytes for each colour
        asl colour
        ldy temp
        jsr @part
        lda temp
        clc
        adc #7
        tay
        lda bytes,y             ; there may be a bit more of it in the next
        bmi @done
        jsr @part
@done   ldx x0
        rts
@part   lda bytes,y
        sta back
        ora colour
        tax
        lda patterns,x
        and masks,y
        sta back+1
        lda masks,y
        eor #$7F
        sta pic
        lda back
        lsr a
        tax                     ; (0 or 1 along, and the carry says which memory)
        bcs @main
        sta PAGE2
@main   txa
        clc
        adc column
        tay
        lda (row),y
        and pic
        ora back+1
        sta (row),y
        sta PAGE1
        rts

; A line of sky, or of water, which has the sky in it. It's the same every four dots, and there are seven to
; a column, so four columns do for all of them.
sky:
        lda line
        cmp #SHORE
        bcc @up
        lda #SHORE*2            ; twice as squashed, and dark in between
        sec
        sbc line
        sec
        sbc #SHORE-65
        asl a
@up     sta top
        ldx #0
@band   inx
        cmp bands,x
        bcs @band
        sec
        sbc bands-1,x
        lsr a
        sta level
        lda night-1,x
        sta first
        lda night,x
        sta second
        lda line
        cmp #SHORE
        bcc @row
        lsr a
        bcs @row
        lda #0
        sta first
@row    lda line
        and #3
        asl a
        asl a
        sta which
        lda #0
        sta x0
        sta column
@column ldx #0
@dot    lda x0
        and #3
        ora which
        tay
        lda level
        cmp dither,y
        lda first
        bcc @use
        lda second
@use    sta seven,x
        inc x0
        inx
        cpx #7
        bne @dot
        lda level
        pha
        ldx #0
        jsr pack
        pla
        sta level
        ldy line
        lda rowlo,y
        sta row
        lda rowhi,y
        sta row+1
        ldy column
@same   sta PAGE2
        lda bits
        sta (row),y
        iny
        lda bits+2
        sta (row),y
        dey
        sta PAGE1
        lda bits+1
        sta (row),y
        iny
        lda bits+3
        sta (row),y
        tya
        clc
        adc #7
        tay
        cpy #40
        bcc @same
        inc column
        inc column
        lda column
        cmp #8
        bne @column
        rts

; The other memory's half of the picture to $4000, and this one's to $6000.
keep:
        lda #0
        sta row
        sta back
        tay
        sta PAGE2
        lda #$40
        jsr @half
        sta PAGE1
        lda #$60
@half   sta back+1
        lda #$20
        sta row+1
        tax
@each   lda (row),y
        sta (back),y
        iny
        bne @each
        inc row+1
        inc back+1
        dex
        bne @each
        rts

random:
        lda seed
        asl a
        bcc @no
        eor #$1D
@no     adc #$3B
        eor frame
        sta seed
        rts

; ----- What it's made of -----
sorry:  .asc "LANTERNS NEEDS A IIE.",0
; Where each lot of the sky starts, and its colours: black, dark blue, purple, and red.
bands:  .byte 0,34,68,100,132
night:  .byte 0,2,3,1,9
stars:  .byte 5,7,15,6
dither: .byte 1,9,3,11,13,5,15,7,4,12,2,10,16,8,14,6
moon:   .byte 2,3,3,4,4,5,5,5,5,5,5,5,5,5,5,4,4,3,3,2
windows: .byte 6,9,10,31,34,58,61,62,90,117,119,133
paces:  .byte 9,6,4
threes: .byte 0,3,6
kinds:  .byte 0,0,0,1,1,1,2,2,2
sides:  .byte 0,1,2,0,1,2,0,1,2
piclo:  .rept 9
        .byte <(images + (* - piclo) * TALL * 8)
        .endr
pichi:  .rept 9
        .byte >(images + (* - pichi) * TALL * 8)
        .endr
shapelo: .byte <far,<middling,<near
shapehi: .byte >far,>middling,>near
; Which of the four bytes the start of each of seven dots is in, and the rest of it, if it's in two.
bytes:  .byte 0,0,1,1,2,2,3
        .byte $FF,1,$FF,2,$FF,3,$FF
masks:  .byte $0F,$70,$1E,$60,$3C,$40,$78
        .byte 0,$01,0,$03,0,$07,0
; Five dots by sixteen lines, by lo-res's colours; 0 is what's behind it. The last's always empty.
near:   .byte 0,0,8,0,0, 0,8,9,8,0, 0,9,9,9,0, 8,9,13,9,8, 9,9,13,9,9, 9,13,13,13,9, 9,13,13,13,9, 9,13,15,13,9
        .byte 9,13,15,13,9, 9,13,15,13,9, 9,13,15,13,9, 0,9,15,9,0, 0,8,13,8,0, 0,1,8,1,0, 0,0,0,0,0, 0,0,0,0,0
middling: .byte 0,0,0,0,0, 0,0,0,0,0, 0,0,0,0,0, 0,0,8,0,0, 0,8,9,8,0, 0,9,13,9,0, 0,9,13,9,0, 0,9,13,9,0
        .byte 0,9,15,9,0, 0,9,15,9,0, 0,9,15,9,0, 0,8,13,8,0, 0,0,8,0,0, 0,0,0,0,0, 0,0,0,0,0, 0,0,0,0,0
far:    .byte 0,0,0,0,0, 0,0,0,0,0, 0,0,0,0,0, 0,0,0,0,0, 0,0,0,0,0, 0,0,0,0,0, 0,0,8,0,0, 0,0,9,0,0
        .byte 0,0,9,0,0, 0,0,13,0,0, 0,0,13,0,0, 0,0,9,0,0, 0,0,0,0,0, 0,0,0,0,0, 0,0,0,0,0, 0,0,0,0,0

        .include "lib/apple2.asm"
        .include "lib/sine.asm"

        .align 256
sine:   .ds 256
rowlo:  .ds 192
rowhi:  .ds 192
patterns: .ds 64
alive:  .ds COUNT
height: .ds COUNT
kind:   .ds COUNT
pace:   .ds COUNT
until:  .ds COUNT
sway:   .ds COUNT
seven:  .ds 7
holes:  .ds 7
images: .ds 9 * TALL * 8
