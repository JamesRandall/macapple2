; Starlings: sixty-four of them at dusk, in hi-res. Space startles them, the arrows call them left and right,
; and ESC stops.
;
; Written for MacApple2; any Apple II with 48K will do. There are two screens, one shown while the other's
; drawn, and a third with only the sky on, which is what's put back where a bird was.

BIRDS   = 64

row     = $06
back    = $08
from    = $EB
count   = $19
line    = $1A
column  = $1B
temp    = $1C
first   = $1D                   ; colours, for the sky
second  = $1E
level   = $1F
page    = $CE                   ; 0 or $20: the screen being drawn
seed    = $CF
frame   = $D7
aimx    = $E5
aimy    = $FA
call    = $FB                   ; frames for which they've been called, and to where
callx   = $FC
part    = $FD
middle  = $E0                   ; and what's being drawn, for a blob
top     = $E1
width   = $E2
lines   = $E3
light   = $E4

        .org $0C00
        .run start

start:
        jsr rows
        jsr sines
        jsr places
        jsr shapes
        lda #$5A
        sta seed
        lda #0
        sta frame
        sta call
        sta page
        lda PAGE1
        lda HIRES
        lda FULL
        lda GRAPHICS
        jsr paint
        jsr copies
        ldx #BIRDS-1
@each   jsr random              ; from beyond the left
        lsr a
        lsr a
        sta xh,x
        jsr random
        lsr a
        adc #10
        sta yh,x
        lda #1
        sta vxh,x
        lda #0
        sta vyh,x
        sta vyl,x
        sta wasy,x
        sta wasy+BIRDS,x
        sta wasc,x
        sta wasc+BIRDS,x
        dex
        bpl @each

loop:
        lda page                ; draw on the one that isn't shown
        eor #$20
        sta page
        jsr erase
        jsr aim
        jsr fly
        jsr draw
        ldx #0
        lda page
        beq @one
        inx
@one    lda PAGE1,x
        inc frame
        lda KBD
        bpl loop
        sta STROBE
        cmp #ESC
        beq @leave
        cmp #LEFTKEY
        beq @left
        cmp #RIGHTKEY
        beq @right
        jsr startle
        jmp loop
@left   lda #30
        bne @call
@right  lda #225
@call   sta callx
        lda #90
        sta call
        jmp loop
@leave  jmp leave

; Where they'd all like to be: round and up and down, at speeds that take a long time to come together.
aim:
        lda call
        beq @wander
        dec call
        lda callx
        jmp @across
@wander lda frame
        asl a
        tax
        lda sine,x
        lsr a
        sta temp
        lsr a
        clc
        adc temp
        adc #32
@across sta aimx
        lda frame
        asl a
        adc frame
        tax
        lda sine,x
        lsr a
        lsr a
        sta temp
        lsr a
        adc temp
        adc #18
        sta aimy
        rts

; Each goes faster towards there, by how far away it is; every so often it does as the next bird's doing; and
; it's never quite steady.
fly:
        ldx #BIRDS-1
@bird   lda aimx
        sec
        sbc xh,x
        ror a                   ; half of it, with its sign
        eor #$80
        bpl @right
        clc
        adc vxl,x
        sta vxl,x
        bcs @updown
        dec vxh,x
        jmp @updown
@right  clc
        adc vxl,x
        sta vxl,x
        bcc @updown
        inc vxh,x
@updown lda aimy
        sec
        sbc yh,x
        ror a
        eor #$80
        bpl @down
        clc
        adc vyl,x
        sta vyl,x
        bcs @steady
        dec vyh,x
        jmp @steady
@down   clc
        adc vyl,x
        sta vyl,x
        bcc @steady
        inc vyh,x
@steady txa
        eor frame
        and #7
        bne @move
        lda vxh+1,x             ; (the last one follows nobody)
        cmp #3
        bcc @same
        cmp #$FE
        bcs @same
        lda vxh,x               ; too fast: half as fast
        cmp #$80
        ror a
        sta vxh,x
        jmp @other
@same   sta vxh,x
@other  lda vyh+1,x
        cmp #2
        bcc @same2
        cmp #$FE
        bcs @same2
        lda vyh,x
        cmp #$80
        ror a
        sta vyh,x
        jmp @jolt
@same2  sta vyh,x
@jolt   jsr random
        sta vyl,x
        jsr random
        sta vxl,x
@move   clc
        lda xl,x
        adc vxl,x
        sta xl,x
        lda vxh,x
        bmi @west
        adc xh,x
        bcs @turn
        bcc @in
@west   adc xh,x
        bcc @turn
@in     sta xh,x
        jmp @height
@turn   lda #0                  ; the edge
        sbc vxh,x
        sta vxh,x
@height clc
        lda yl,x
        adc vyl,x
        sta yl,x
        lda yh,x
        adc vyh,x
        cmp #140
        bcs @turn2
        sta yh,x
        dex
        bmi @done
        jmp @bird
@turn2  lda #0
        sbc vyh,x
        sta vyh,x
        dex
        bmi @done
        jmp @bird
@done   rts

startle:
        ldx #BIRDS-1
@each   jsr random
        and #7
        sec
        sbc #4
        sta vxh,x
        jsr random
        and #7
        sbc #4
        sta vyh,x
        lda SPEAKER             ; wings
        ldy vyl,x
@wait   dey
        bne @wait
        dex
        bpl @each
        rts

; Puts the sky back where they were on this screen.
erase:
        lda #BIRDS-1
        ldx page
        beq @one
        lda #BIRDS*2-1
@one    sta temp
        ldx #BIRDS-1
@bird   stx count
        ldx temp
        ldy wasy,x
        lda wasc,x
        sta column
        ldx #3
@line   lda rowlo,y
        sta row
        sta from
        lda rowhi,y
        ora #SKY
        sta from+1
        and #$3F
        clc
        adc page
        sta row+1
        sty line
        ldy column
        lda (from),y
        sta (row),y
        iny
        lda (from),y
        sta (row),y
        ldy line
        iny
        dex
        bne @line
        dec temp
        ldx count
        dex
        bpl @bird
        rts

; One line of a bird: which of its three, and where in SHAPE that is.
        .macro stroke down, at
        ldy line
        lda rowlo+\down,y
        sta row
        lda rowhi+\down,y
        clc
        adc page
        sta row+1
        ldy column
        lda (row),y
        and shape+\at,x
        sta (row),y
        iny
        lda (row),y
        and shape+\at+28,x
        sta (row),y
        .endm

; Black, over what's there. The nearer half are bigger, and each beats its wings in its own time.
draw:
        lda #0
        ldx page
        beq @one
        lda #BIRDS
@one    sta temp
        ldx #BIRDS-1
@bird   stx count
        txa
        asl a
        asl a
        asl a
        adc frame
        and #4
        beq @up
        lda #7
@up     cpx #BIRDS/2
        bcc @big
        adc #13                 ; (and the carry)
@big    sta part
        lda yh,x
        sta line
        ldy xh,x
        lda bytes,y
        sta column
        lda bits,y
        clc
        adc part
        sta part
        txa
        adc temp
        tax
        lda line
        sta wasy,x
        lda column
        sta wasc,x
        ldx part
        stroke 0, 0
        stroke 1, 56
        stroke 2, 112
        ldx count
        dex
        bmi @done
        jmp @bird
@done   rts

; The four shapes, moved along by 0 to 6 dots: SHAPE has 28 left halves and 28 right halves for each line,
; with a 0 for each dot of the bird.
shapes:
        ldx #0                  ; which line of which shape, as they're in PICTURE
        ldy #0
@line   lda picture,x
        sta first
        lda #0
        sta second
        lda #7
        sta count
@shift  lda first
        eor #$FF
        jsr @put
        asl first               ; along one: bit 7 goes to the next byte
        lda first
        asl a
        rol second
        lda first
        and #$7F
        sta first
        iny
        dec count
        bne @shift
        inx
        txa
        and #3
        bne @line               ; four shapes make 28
        tya
        clc
        adc #28
        tay
        cpx #12
        bne @line
        rts
@put    sta shape,y
        lda second
        eor #$FF
        sta shape+28,y
        rts

; ----- The picture -----
paint:
        jsr dusk
        ldx #0                  ; the sun, half gone
        jsr blob
; A hill. For each byte across, everything's black from its top down.
        ldy #0
@column sty column
        tya
        asl a
        asl a
        asl a
        adc #20
        tax
        lda sine,x
        lsr a
        lsr a
        lsr a
        sta temp
        tya
        asl a
        asl a
        eor #$FF
        tax
        lda sine,x
        lsr a
        lsr a
        lsr a
        adc temp
        lsr a
        adc #146
        sta line
@down   ldx line
        ldy column
        lda rowlo,x
        sta row
        sta back
        lda rowhi,x
        sta row+1
        ora #SKY
        sta back+1
        lda #0
        sta (row),y
        sta (back),y
        inc line
        lda line
        cmp #192
        bne @down
        ldy column
        iny
        cpy #40
        bne @column

        ldx #trees-blobs        ; and what's on them
@more   jsr blob
        cpx #allblobs-blobs
        bne @more
        rts

random:
        lda seed
        asl a
        bcc @no
        eor #$1D
@no     eor frame
        adc #$3B
        sta seed
        rts

; ----- What it's made of -----
; Where each lot of the sky starts, how many times to halve the lines for how far it's got, and its colours:
; each has bit 0 for its even dots, 1 for its odd ones, and 7 for which four it's from.
bands:  .byte 0,32,48,80,96,192
steep:  .byte 1,0,1,0,3
colours: .byte $80,$81,$81,$82,$82,$83
; Middle, top, first width, lines, colour.
blobs:  .byte 196,120,0,40,$83
trees:  .byte 40,137,bush-widths,13,$80,40,150,trunk-widths,14,$80
        .byte 27,146,bush-widths,11,$80,51,145,bush-widths,12,$80
        .byte 85,146,bush-widths,10,$80,85,155,trunk-widths,6,$80
        .byte 226,146,poplar-widths,24,$80,235,152,poplar-widths,24,$80
        .byte 218,156,poplar-widths,20,$80
allblobs:
widths: .byte 4,8,11,13,15,16,17,18,19,20,21,22,22,23,23,24,24,25,25,25,26,26,26,26,26,26,26,26,26,26,25,25,25,24,24,23,23,22,22,21
bush:   .byte 2,4,6,7,8,8,9,9,8,8,7,5,2
trunk:  .byte 1,1,1,1,1,1,1,1,1,1,1,2,2,3
poplar: .byte 1,1,1,2,2,2,3,3,3,3,3,3,3,3,3,3,3,3,3,2,2,2,1,1
; Big with its wings up and down, and small: a line of each, and then the next line.
picture: .byte %10001,%00000,%101,%000
        .byte %01010,%11011,%010,%111
        .byte %00100,%00100,%000,%000

        .include "lib/apple2.asm"
        .include "lib/sine.asm"
        .include "lib/sky.asm"

        .align 256
sine:   .ds 256
rowlo:  .ds 192
rowhi:  .ds 192
bytes:  .ds 256
bits:   .ds 256
shape:  .ds 168
xl:     .ds BIRDS
xh:     .ds BIRDS
yl:     .ds BIRDS
yh:     .ds BIRDS
vxl:    .ds BIRDS
vxh:    .ds BIRDS+1
vyl:    .ds BIRDS
vyh:    .ds BIRDS+1
wasy:   .ds BIRDS*2
wasc:   .ds BIRDS*2
