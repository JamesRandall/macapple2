; Magpie: bring the shiny things home to the nest, and mind the hawk and the cat. The left and right arrows flap
; that way, space flaps, and so does a joystick's button, whichever way the stick's held. ESC stops.
;
; Written for MacApple2; any Apple II with 48K will do. There are two screens, one shown while the other's
; drawn. What's put back is at $6000, and the moving pictures, ready made for each of the seven dots they can
; start at, from $8000.

VIA     = $C400                 ; a Mockingboard's timer keeps time, if there is one
TALL    = 12                    ; lines in a picture, of three bytes
FRAMES  = 19
images  = $8000                 ; 72 bytes each, for 19 pictures at seven places

NESTX   = 34
NESTY   = 66
GROUND  = 157                   ; where something stands
SPOTS   = 10

row     = $06
back    = $08
from    = $EB
into    = $ED
count   = $19
line    = $1A
column  = $1B
temp    = $1C
first   = $1D
second  = $1E
level   = $1F
page    = $CE
seed    = $CF
part    = $D7
middle  = $E3                   ; a blob
top     = $E4
width   = $E5
lines   = $E6
light   = $E7
aimx    = $FA
frame   = $FB
flap    = $FC
way     = $FD
timed   = $FE
sprites = $FF                   ; how many so far, this time

        .org $0C00
        .run start

start:
        jsr rows
        jsr sines
        jsr places
        lda #$35
        sta seed
        lda #0
        sta page
        sta wasn
        sta wasn+1
        sta besthi
        sta best
        lda PAGE1
        lda HIRES
        lda FULL
        lda GRAPHICS
        jsr paint
        jsr copies
        jsr pictures
        jsr clock

title:
        lda #0
        sta scorehi
        sta score
        lda #1
        sta day
        lda #3
        sta lives
        jsr status
        jsr heading
        jsr setup
        lda #0
        sta carrying
@wait   jsr random              ; it flies about by itself, and so do they
        lda #0
        sta flap
        sta way
        lda birdy
        cmp #92
        bcc @key
        inc flap
        lda #1
        sta way
@key    jsr bird
        jsr show
        lda KBD
        bpl @button
        sta STROBE
        cmp #ESC
        bne @play
        jmp leave
@button lda BUTTON0
        bpl @wait
@play   jsr cleared

; ----- The game -----
morning:
        jsr setup
        jsr status
        ldx #0
        jsr tune
loop:
        jsr input
        cmp #ESC
        beq @stop
        jsr bird
        jsr hawk
        jsr cat
        jsr touch
        jsr show
        lda lives
        beq over
        lda todo
        bne loop
        inc day                 ; that's all of them
        lda lives
        cmp #5
        bcs @enough
        inc lives
@enough ldx #tuned-tunes
        jsr tune
        jmp morning
@stop   jmp title

over:
        ldx #tuneo-tunes
        jsr tune
        lda score
        sec
        sbc best
        lda scorehi
        sbc besthi
        bcc @not
        lda score
        sta best
        lda scorehi
        sta besthi
@not    jsr status
        ldx #ended-words
        jsr print
        lda #0
        sta STROBE
        ldy #60
@wait   jsr show
        dey
        bpl @wait
@key    jsr show
        lda KBD
        bmi @on
        lda BUTTON0
        bpl @key
@on     sta STROBE
        jsr cleared
        jmp title

setup:
        lda #NESTX
        sta birdx
        lda #NESTY-8
        sta birdy
        lda #0
        sta birdvx
        sta birdvxh
        sta birdvy
        sta birdvyh
        sta facing
        sta beating
        sta carrying
        sta hawkon
        sta catup
        sta catway
        lda #200
        sta catx
        lda #GROUND
        sta caty
        lda #60
        sta safe
        lda #240
        sta hawkin
        lda #6
        sta todo
        lda #0
        sta thing
        sta thing+1
        sta thing+2
        ldx #2
@each   jsr another
        dex
        bpl @each
        rts

; Shiny thing X is somewhere that no other is.
another:
@try    jsr random
        and #15
        cmp #SPOTS
        bcs @try
        ldy #2
@same   cmp spot,y
        beq @try
        dey
        bpl @same
        sta spot,x
        jsr random
        and #7
        tay
        lda sorts,y
        sta thing,x
        rts
sorts:  .byte 1,1,1,2,2,3,3,4

; FLAP, and WAY: 0 is as it was. A is the key.
input:
        lda #0
        sta flap
        sta way
        lda BUTTON0
        and #$80
        cmp button
        sta button
        beq @key
        bcc @key                ; let go
        inc flap
        ldx #0
        jsr PREAD
        cpy #80
        bcs @notleft
        dec way
@notleft cpy #176
        bcc @key
        inc way
@key    lda KBD
        bpl @none
        sta STROBE
        cmp #LEFTKEY
        bne @right
        ldx #$FF
        bne @flap
@right  cmp #RIGHTKEY
        bne @up
        ldx #1
        bne @flap
@up     ldx #0
        cmp #" "|$80
        beq @flap
        cmp #$8B
        bne @done
@flap   stx way
        ldx #1
        stx flap
@done   rts
@none   lda #0
        rts

bird:
        lda beating
        beq @still
        dec beating
@still  lda flap
        beq @fall
        lda #8
        sta beating
        lda #$60                ; up, though not as well with something to carry
        ldx carrying
        beq @light
        lda #$A8
@light  sta birdvy
        lda #$FE
        sta birdvyh
        lda way
        beq @beat
        bmi @left
        lda #0
        sta facing
        clc
        lda birdvx
        adc #$80
        sta birdvx
        lda birdvxh
        adc #0
        cmp #2
        bne @across
        lda #0
        sta birdvx
        lda #2
        bne @across
@left   lda #3
        sta facing
        sec
        lda birdvx
        sbc #$80
        sta birdvx
        lda birdvxh
        sbc #0
        cmp #$FD
        bne @across
        lda #0
        sta birdvx
        lda #$FE
@across sta birdvxh
@beat   lda #90
        ldx #6
        ldy #20
        jsr chirp
@fall   clc
        lda birdvy
        adc #$18
        sta birdvy
        lda birdvyh
        adc #0
        cmp #2
        bne @down
        lda #0
        sta birdvy
        lda #2
@down   sta birdvyh
        clc
        lda birdyl
        adc birdvy
        sta birdyl
        lda birdy
        adc birdvyh
        cmp #12                 ; not over the top,
        bcs @high
        lda #0
        sta birdvy
        sta birdvyh
        lda #12
@high   cmp #GROUND             ; nor under the ground
        bcc @air
        lda #0
        sta birdvy
        sta birdvyh
        lda birdvx              ; it stops there, soon enough
        clc
        adc birdvxh             ; (any of it left?)
        lda birdvxh
        cmp #$80
        ror a
        sta birdvxh
        ror birdvx
        lda #GROUND
@air    sta birdy
        clc
        lda birdxl
        adc birdvx
        sta birdxl
        lda birdx
        adc birdvxh
        jsr around
        sta birdx
        rts

; Off one side is on at the other: places across go up to 244.
around:
        cmp #245
        bcc @in
        bit birdvxh
        bmi @left
        lda #0
        rts
@left   lda #244
@in     rts

; It comes from the side that's further off, and goes for the magpie as it crosses. More often every day.
hawk:
        lda hawkon
        bne @fly
        dec hawkin
        bne @done
        lda birdx
        ldx #0                  ; from the left, unless it's near there
        ldy #1
        cmp #122
        bcs @side
        ldx #244
        ldy #$FF
@side   stx hawkx
        sty hawkon
        jsr random
        and #63
        adc #20
        sta hawky
        lda #30                 ; and it's heard
        ldx #40
        ldy #2
        jmp chirp
@done   rts
@fly    lda frame
        and #1
        bne @cross
        lda birdy               ; half as fast up and down
        cmp hawky
        beq @cross
        bcc @up
        inc hawky
        lda hawky
        cmp #140                ; (it doesn't like the ground)
        bcc @cross
@up     dec hawky
@cross  lda day
        cmp #4
        bcc @slow
        lda #4
@slow   lsr a
        adc #1
        bit hawkon
        bmi @left
        adc hawkx
        cmp #245
        bcs @gone
        sta hawkx
        rts
@left   sta temp
        lda hawkx
        sec
        sbc temp
        bcc @gone
        sta hawkx
        rts
@gone   lda #0
        sta hawkon
        lda day
        asl a
        asl a
        asl a
        asl a
        cmp #160
        bcc @often
        lda #160
@often  eor #$FF
        sbc #20
        sta hawkin
        rts

; Up and down, after the magpie if it's anywhere near the ground, and it jumps.
cat:
        lda catup
        bne @air
        lda birdy
        cmp #112
        bcc @walk
        lda birdx
        cmp catx
        lda #0
        ldx #$FF
        bcc @turn
        lda #0
        tax
@turn   stx catway
        lda birdx
        sec
        sbc catx
        bcs @far
        eor #$FF
@far    cmp #22
        bcs @walk
        lda birdy
        cmp #122
        bcc @walk
        jsr random              ; not every time
        and #7
        bne @walk
        lda #1
        sta catup
        lda #20
        ldx #12
        ldy #10
        jsr chirp
        jmp @walk
@air    tax                     ; a jump's a list of how far up it goes each time
        lda jump-1,x
        clc
        adc caty
        sta caty
        inc catup
        lda catup
        cmp #jumped-jump+1
        bne @walk
        lda #0
        sta catup
        lda #GROUND
        sta caty
@walk   lda frame
        and #3
        ldx day                 ; three steps in four, and then every one
        cpx #3
        bcs @step
        cmp #0
        beq @done
@step   bit catway
        bmi @left
        inc catx
        lda catx
        cmp #236
        bcc @done
        dec catway
        rts
@left   dec catx
        lda catx
        cmp #54                 ; (not as far as the nest's tree)
        bcs @done
        inc catway
@done   rts
jump:   .byte $FC,$FC,$FC,$FD,$FD,$FD,$FE,$FE,$FF,$FF,0,0,1,1,2,2,3,3,3,4,4,4
jumped:

; What the magpie's touching.
touch:
        lda safe
        beq @ware
        dec safe
        jmp @things
@ware   lda hawkon
        beq @cat
        lda hawkx
        ldx hawky
        jsr near
        bcs @far2
        jmp @hurt
@far2
@cat    lda catx
        ldx caty
        jsr near
        bcc @hurt
@things lda carrying
        bne @home
        ldx #2
@each   stx count
        lda thing,x
        beq @next
        ldy spot,x
        lda spoty,y
        pha
        lda spotx,y
        tay
        pla
        tax
        tya
        jsr near
        bcs @next
        ldx count
        lda thing,x
        sta carrying
        stx taken
        lda #0
        sta thing,x
        lda #70
        ldx #24
        ldy #$FE
        jsr chirp
        rts
@next   ldx count
        dex
        bpl @each
        rts
@home   lda #NESTX
        ldx #NESTY-4
        jsr near
        bcs @done
        ldx carrying
        sed
        lda score
        clc
        adc worth,x
        sta score
        lda scorehi
        adc #0
        sta scorehi
        cld
        lda #0
        sta carrying
        dec todo
        lda todo
        cmp #3
        bcc @last
        ldx taken               ; there's another somewhere, until the last three
        jsr another
@last   jsr status
        ldx #tuneh-tunes
        jmp tune
@done   rts
@hurt   lda #40
        ldx #80
        ldy #1
        jsr chirp
        lda carrying            ; it's back where it was
        beq @empty
        ldx taken
        sta thing,x
@empty  dec lives
        lda #NESTX
        sta birdx
        lda #NESTY-8
        sta birdy
        lda #0
        sta birdvx
        sta birdvxh
        sta birdvy
        sta birdvyh
        sta carrying
        lda #60
        sta safe
        jmp status
; In tens.
worth:  .byte 0,1,2,3,5

; Carry clear if A across and X down are where the magpie is, or close enough.
near:
        sec
        sbc birdx
        bcs @right
        eor #$FF
@right  cmp #10
        bcs @no
        txa
        sec
        sbc birdy
        bcs @below
        eor #$FF
@below  cmp #9
@no     rts

; ----- Showing it -----
show:
        lda page                ; on the one that isn't shown
        eor #$20
        sta page
        jsr erase
        inc frame
        ldx #2
@each   stx second
        lda thing,x
        beq @next
        ldy spot,x
        clc
        adc #13
        sta first
        lda frame               ; a twinkle, now and then
        lsr a
        lsr a
        and #15
        cmp second
        bne @plain
        lda #18
        sta first
@plain  ldx spotx,y
        lda spoty,y
        tay
        lda first
        jsr draw
@next   ldx second
        dex
        bpl @each
        lda frame
        lsr a
        lsr a
        lsr a
        lda #10
        adc #0
        bit catway
        bpl @cat
        adc #2
@cat    ldx catx
        ldy caty
        jsr draw
        lda hawkon
        beq @bird
        lda frame
        lsr a
        lsr a
        lsr a
        lsr a
        lda #6
        adc #0
        bit hawkon
        bpl @hawk
        adc #2
@hawk   ldx hawkx
        ldy hawky
        jsr draw
@bird   lda safe                ; it's there and not there while it can't be hurt
        and #2
        bne @flip
        lda carrying
        beq @empty
        clc
        adc #13
        ldx birdx
        pha
        lda birdy
        adc #7
        tay
        pla
        jsr draw
@empty  ldx beating
        lda beats,x
        clc
        adc facing
        ldx birdx
        ldy birdy
        jsr draw
@flip   jsr wait
        ldx #0
        lda page
        beq @one
        inx
@one    lda PAGE1,x
        rts
beats:  .byte 0,2,2,2,0,1,1,1,1

wait:
        lda timed
        beq @done
@until  lda VIA+13
        and #$40
        beq @until
        sta VIA+13
@done   rts

; A timer in slot 4 has counted six between one look and the next.
clock:
        lda #0
        sta timed
        ldx #4
@look   lda VIA+4
        sec
        sbc VIA+4
        cmp #6
        bne @none
        dex
        bne @look
        lda #$40
        sta VIA+11
        lda #$7F
        sta VIA+14
        lda #<34056             ; twice round the screen
        sta VIA+4
        lda #>34056
        sta VIA+5
        inc timed
@none   rts

; Picture A at X across and Y down.
draw:
        sty line
        sta temp
        asl a                   ; seven of each
        asl a
        asl a
        sec
        sbc temp
        clc
        adc bits,x
        tay
        lda bytes,x
        sta column
        lda imagelo,y
        sta @mask+1
        clc
        adc #TALL*3
        sta @dots+1
        lda imagehi,y
        sta @mask+2
        adc #0
        sta @dots+2
        ldx page                ; remember it, for taking it off again
        beq @one
        ldx #1
@one    ldy wasn,x
        inc wasn,x
        txa
        beq @low
        tya
        clc
        adc #8
        tay
@low    lda line
        sta wasy,y
        lda column
        sta wasc,y
        ldx #0
@line   ldy line
        lda rowlo,y
        sta row
        lda rowhi,y
        clc
        adc page
        sta row+1
        ldy column
        lda #3
        sta count
@byte   lda (row),y
@mask   and $FFFF,x
@dots   ora $FFFF,x
        sta (row),y
        iny
        inx
        dec count
        bne @byte
        inc line
        cpx #TALL*3
        bne @line
        rts

erase:
        ldx page
        beq @one
        ldx #1
@one    lda wasn,x
        beq @done
        sta count
        lda #0
        sta wasn,x
        txa
        beq @low
        lda #8
@low    clc
        adc count
        sta temp
@each   dec temp
        ldx temp
        lda wasy,x
        sta line
        lda wasc,x
        sta column
        ldx #TALL
@line   ldy line
        lda rowlo,y
        sta row
        sta back
        lda rowhi,y
        ora #SKY
        sta back+1
        eor #SKY
        clc
        adc page
        sta row+1
        ldy column
        lda (back),y
        sta (row),y
        iny
        lda (back),y
        sta (row),y
        iny
        lda (back),y
        sta (row),y
        inc line
        dex
        bne @line
        dec count
        bne @each
@done   rts

; ----- Words -----
; Puts a message from WORDS,X on both screens and in the clean copy: its column, its line, and then letters, to
; a 0. They're black on white.
print:
        lda words,x
        sta column
        inx
        lda words,x
        sta top
        inx
@each   lda words,x
        beq @done
        jsr letter
        inx
        bne @each
@done   rts
letter:
        stx temp
        sec
        sbc #32
        sta from
        lda #0
        asl from
        asl from
        rol a
        asl from
        rol a
        sta from+1
        clc
        lda from
        adc #<letters
        sta from
        lda from+1
        adc #>letters
        sta from+1
        lda top
        sta line
        ldy #0
@line   sty count
        ldx line
        lda (from),y
        eor #$7F
        tay
        lda rowlo,x
        sta row
        lda rowhi,x
        sta row+1
        tya
        ldy column
        sta (row),y
        jsr third
        jsr third
        inc line
        ldy count
        iny
        cpy #8
        bne @line
        inc column
        ldx temp
        rts
; To the next copy of the same place.
third:
        pha
        lda row+1
        clc
        adc #$20
        sta row+1
        pla
        sta (row),y
        rts
; A as two figures.
figures:
        pha
        lsr a
        lsr a
        lsr a
        lsr a
        jsr @one
        pla
        and #15
@one    clc
        adc #"0"
        jmp letter

status:
        ldx #strip-words
        jsr print
        lda #0
        sta top
        lda #7
        sta column
        lda scorehi
        jsr figures
        lda score
        jsr figures
        lda #"0"
        jsr letter
        lda #19
        sta column
        lda besthi
        jsr figures
        lda best
        jsr figures
        lda #"0"
        jsr letter
        lda #30
        sta column
        lda day
        clc
        adc #"0"
        cmp #"9"+1
        bcc @small
        lda #"9"
@small  jsr letter
        lda #33
        sta column
        lda lives
        sta part
@life   beq @done
        lda #96
        jsr letter
        dec part
        jmp @life
@done   rts

; The title: letters seven times as wide and five times as tall, and what to press.
heading:
        lda #0
        sta part                ; which letter
@letter ldy part
        lda big,y
        sec
        sbc #32
        asl a                   ; (they're all past the first 32, so it's 256 and more on)
        asl a
        asl a
        sta from
        lda #1
        sta from+1
        clc
        lda from
        adc #<letters
        sta from
        lda from+1
        adc #>letters
        sta from+1
        tya
        asl a
        sta temp
        asl a
        adc temp
        adc #2
        sta column
        lda #0
        sta count               ; which line of it
@line   ldy count
        lda (from),y
        sta first
        lda count
        asl a
        asl a
        adc count
        adc #14
        sta top
        lda column
        sta level
@dot    lsr first
        bcc @next
        lda #5
        sta lines
        ldx top
@down   lda rowlo,x
        sta row
        lda rowhi,x
        sta row+1
        ldy level
        lda #$80
        cpx #40
        bcc @upper
@upper  sta (row),y
        jsr third
        inx
        dec lines
        bne @down
@next   inc level
        lda first
        bne @dot
        inc count
        lda count
        cmp #7
        bne @line
        inc part
        lda part
        cmp #6
        bne @letter
        ldx #how-words
        jsr print
        ldx #how2-words
        jsr print
        ldx #how3-words
        jmp print
big:    .asc "MAGPIE"

; Paints again what's under the words, the plain sky with its clouds and the field, and then both screens.
cleared:
        lda PAGE1
        lda #0
        sta wasn
        sta wasn+1
        sta page
        lda #8
        ldx #56
        ldy #0
        jsr @fill
        ldx #0
@cloud  jsr blob
        cpx #land-blobs
        bne @cloud
        lda #168
        ldx #192
        ldy #2
        jsr @fill
        lda #$20
        jsr copyto
        jmp copies
@fill   sta line
        stx first
        sty second
@line   ldx line
        lda rowlo,x
        sta row
        sta back
        lda rowhi,x
        sta row+1
        ora #SKY
        sta back+1
        ldy #39
@byte   tya
        lsr a
        lda second
        adc #0
        tax
        lda plain,x
        sta (row),y
        sta (back),y
        dey
        bpl @byte
        inc line
        lda line
        cmp first
        bne @line
        rts
plain:  .byte $D5,$AA,$AA,$D5

words:
strip:  .byte 0,0
        .text " SCORE 00000  BEST 00000  DAY 1         ",0
how:    .byte 7,168
        .text " BRING IT ALL TO THE NEST ",0
how2:   .byte 7,176
        .text " <- AND ->  FLAP THAT WAY ",0
how3:   .byte 7,184
        .text "   SPACE FLAPS AND STARTS ",0
ended:  .byte 12,24
        .text " THAT'S THE LOT ",0

; ----- Noises -----
; A is how long each half of a wave is, X how many, and Y how much longer each is than the last.
chirp:
        sta first
        stx second
        sty level
@half   ldy first
@wait   dey
        bne @wait
        lda SPEAKER
        lda first
        clc
        adc level
        sta first
        dec second
        bne @half
        rts

; Notes from TUNES,X: how long half a wave is, and how many eights of them, to a 0.
tune:
        lda tunes,x
        beq @done
        sta first
        inx
        lda tunes,x
        asl a
        asl a
        asl a
        sta second
@half   ldy first
@wait   dey
        nop
        nop
        bne @wait
        lda SPEAKER
        dec second
        bne @half
        inx
        bne tune
@done   rts
tunes:  .byte 215,8,170,10,143,12,106,24,0
tuned:  .byte 143,12,127,13,106,16,85,20,106,16,71,31,0
tuneo:  .byte 106,14,127,12,143,20,170,10,215,24,0
tuneh:  .byte 106,10,85,12,71,20,0

random:
        lda seed
        asl a
        bcc @no
        eor #$1D
@no     adc #$3B
        eor frame
        sta seed
        rts

; ----- Making the pictures -----
; Each frame's from one of twelve, as it is or the other way round. First where it starts at the first dot of a
; byte, and then each of the others from the one before.
pictures:
        lda #<images
        sta into
        lda #>images
        sta into+1
        lda #0
        sta part
@frame  ldx part
        lda whose,x
        and #$7F
        tay                     ; 48 bytes each
        lda #0
        sta from+1
        tya
        asl a
        asl a
        asl a
        asl a
        sta from
        sty temp
        lda temp
        lsr a
        lsr a
        lsr a
        lsr a
        sta from+1
        lda from
        asl a
        rol from+1
        sta first
        lda from+1
        sta second
        tya
        lsr a
        lsr a
        lsr a
        lsr a
        sta level
        clc
        lda first
        adc from
        sta from
        lda second
        adc level
        sta from+1
        clc
        lda from
        adc #<drawn
        sta from
        lda from+1
        adc #>drawn
        sta from+1
        lda #0
        sta width               ; which of the seven
@shift  lda part
        asl a
        asl a
        asl a
        sec
        sbc part
        clc
        adc width
        tax
        lda into
        sta imagelo,x
        lda into+1
        sta imagehi,x
        lda #0
        sta line
@line   lda line
        asl a
        asl a
        tay
        jsr @get                ; what's solid
        lda line
        asl a
        clc
        adc line
        tay
        ldx #0
@solid  lda three,x
        eor #$FF
        sta (into),y
        iny
        inx
        cpx #3
        bne @solid
        lda line
        asl a
        asl a
        tay
        iny
        iny
        jsr @get                ; and what of that's white
        lda line
        asl a
        clc
        adc line
        adc #TALL*3
        tay
        ldx #0
@white  lda three,x
        sta (into),y
        iny
        inx
        cpx #3
        bne @white
        inc line
        lda line
        cmp #TALL
        bne @line
        clc
        lda into
        adc #TALL*6
        sta into
        bcc @page
        inc into+1
@page   inc width
        lda width
        cmp #7
        bne @shift
        inc part
        lda part
        cmp #FRAMES
        beq @made
        jmp @frame
@made   rts
; Fourteen dots from (FROM),Y into THREE bytes, WIDTH dots along.
@get    lda (from),y
        sta first
        iny
        lda (from),y
        asl first               ; to the top of the two
        rol a
        asl first
        rol a
        sta second
        lda #0
        sta three
        sta three+1
        sta three+2
        ldy width
        ldx part
        lda whose,x
        bmi @round
        lda #14
        sta count
@dot    asl first
        rol second
        bcc @out
        jsr @lit
@out    iny
        dec count
        bne @dot
        rts
@round  tya
        clc
        adc #13
        tay
        lda #14
        sta count
@dot2   asl first
        rol second
        bcc @out2
        jsr @lit
@out2   dey
        dec count
        bne @dot2
        rts
@lit    ldx whichbyte,y
        lda whichbit,y
        ora three,x
        sta three,x
        rts
whichbyte: .byte 0,0,0,0,0,0,0,1,1,1,1,1,1,1,2,2,2,2,2,2,2
whichbit: .byte 1,2,4,8,16,32,64,1,2,4,8,16,32,64,1,2,4,8,16,32,64
whose:  .byte 0,1,2,$80,$81,$82,3,4,$83,$84,5,6,$85,$86,7,8,9,10,11

; ----- The scene -----
paint:
        jsr dusk
        ldx #0
@cloud  jsr blob
        cpx #land-blobs
        bne @cloud
; Hills, and then a field.
        ldy #0
@column sty column
        tya
        asl a
        asl a
        asl a
        adc #90
        tax
        lda sine,x
        lsr a
        lsr a
        lsr a
        adc #124
        sta line
@down   ldx line
        lda rowlo,x
        sta row
        sta back
        lda rowhi,x
        sta row+1
        ora #SKY
        sta back+1
        lda #0
        cpx #165
        bcc @hill
        ldy #2
        cpx #167
        bcc @lit                ; a line of black between
        ldy #4
        bne @lit
@hill   tay
@lit    lda column
        lsr a
        tya
        adc #0
        tay
        lda fields,y
        ldy column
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
        ldx #land-blobs
@more   jsr blob
        cpx #allblobs-blobs
        bne @more
        rts
fields: .byte $2A,$55,$80,$80,$AA,$D5

bands:  .byte 0,48,64,192
steep:  .byte 2,0,3
colours: .byte $81,$81,$81,$83
; Middle, top, first width, lines, colour.
blobs:  .byte 100,30,cloud-widths,10,$83,118,24,cloud-widths,14,$83,136,32,cloud-widths,8,$83
        .byte 206,52,cloud-widths,8,$83,222,48,cloud-widths,12,$83
land:   .byte 40,100,$82,24,$80,40,124,$82,32,$00,40,156,trunk-widths,10,$00   ; the nest's tree
        .byte 24,96,leaves-widths,22,$00,54,100,leaves-widths,20,$00,40,86,leaves-widths,26,$00
        .byte 24,98,leaves-widths,18,$02,54,102,leaves-widths,16,$02,40,88,leaves-widths,22,$02
        .byte 40,78,nest-widths,9,$80,37,75,egg-widths,4,$83,44,75,egg-widths,4,$83
        .byte 204,126,$98,22,$83,204,148,$98,18,$03                    ; the house
        .byte 219,100,$83,20,$80
        .byte 204,104,roof-widths,24,$82
        .byte 204,146,$84,20,$80,191,136,$85,9,$80,217,136,$85,9,$80
        .byte 124,128,$81,10,$80,124,138,$81,28,$00,124,136,$8D,3,$80,124,120,head-widths,8,$80,124,118,$87,2,$80
allblobs:
widths:
cloud:  .byte 4,7,9,11,12,13,13,13,12,12,11,10,8,5
trunk:  .byte 2,3,3,3,3,4,4,5,6,8
leaves: .byte 5,8,10,12,13,14,15,16,16,17,17,17,17,16,16,15,15,14,13,12,10,8,7,6,5,3
nest:   .byte 12,13,13,12,12,11,10,8,6
egg:    .byte 2,3,3,3
roof:   .byte 3,4,6,7,8,9,10,12,13,14,15,16,18,19,20,21,22,24,25,26,27,28,30,30
head:   .byte 3,4,4,4,4,4,3,2

; Where shiny things turn up: on the ground, the roof, the chimney, a window, a cloud, the scarecrow.
spotx:  .byte 74,100,148,236,204,219,186,118,222,111
spoty:  .byte 157,157,157,157,94,89,126,14,38,126

; ----- The pictures -----
; What's solid, and then what of it's white.
drawn:
; glide
        .word %00000000000000, %00000000000000
        .word %00000000001100, %00000000000000
        .word %10000000011110, %00000000000000
        .word %11110000011111, %00000000001000
        .word %01111111111110, %00000000000000
        .word %00011111111100, %00000000000100
        .word %00001111111100, %00000011100100
        .word %00001111111000, %00000111111000
        .word %00000111110000, %00000011110000
        .word %00000001010000, %00000000000000
        .word %00000000000000, %00000000000000
        .word %00000000000000, %00000000000000
; up
        .word %00001100000000, %00000000000000
        .word %00001110000000, %00000000000000
        .word %00001111000000, %00000000000000
        .word %00000111101100, %00000011000000
        .word %10000111111110, %00000011000000
        .word %11110111111011, %00000000010000
        .word %01111111111110, %00000000000000
        .word %00011111111100, %00000000000100
        .word %00001111111100, %00000011111100
        .word %00000011110000, %00000011110000
        .word %00000001010000, %00000000000000
        .word %00000000000000, %00000000000000
; down
        .word %00000000000000, %00000000000000
        .word %00000000001100, %00000000000000
        .word %10000000011110, %00000000000000
        .word %11110000011111, %00000000001000
        .word %01111111111110, %00000000000000
        .word %00011111111100, %00000000001100
        .word %00001111111100, %00000110011100
        .word %00000111111000, %00000011011000
        .word %00000111100000, %00000011000000
        .word %00000011100000, %00000000000000
        .word %00000011000000, %00000000000000
        .word %00000000000000, %00000000000000
; hawk
        .word %10000000000000, %00000000000000
        .word %11000000000000, %00000000000000
        .word %01110000000000, %00000000000000
        .word %01111100000000, %00000000000000
        .word %00111111001110, %00000000000000
        .word %00011111111111, %00000000000010
        .word %11011111111101, %00000000000000
        .word %01111111111000, %00000010100000
        .word %00111111100000, %00000101000000
        .word %00011110000000, %00000000000000
        .word %01110000000000, %00000000000000
        .word %11000000000000, %00000000000000
; hawk2
        .word %00000000000000, %00000000000000
        .word %00000000000000, %00000000000000
        .word %00000000000000, %00000000000000
        .word %10000000001110, %00000000000000
        .word %11001111111111, %00000000000010
        .word %01111111111101, %00000000000000
        .word %00111111111000, %00000010100000
        .word %00111111110000, %00000001000000
        .word %01111110000000, %00000000000000
        .word %01111000000000, %00000000000000
        .word %11100000000000, %00000000000000
        .word %11000000000000, %00000000000000
; cat
        .word %00000000000000, %00000000000000
        .word %00000000000000, %00000000000000
        .word %11000000100100, %00000000000000
        .word %01100000111100, %00000000000000
        .word %00100000111100, %00000000100100
        .word %00110000111110, %00000000000000
        .word %00011111111100, %00000000000000
        .word %00011111111000, %00000000000000
        .word %00011111111100, %00000000000000
        .word %00011000011100, %00000000000000
        .word %00110000001100, %00000000000000
        .word %00100000000100, %00000000000000
; cat2
        .word %00000000000000, %00000000000000
        .word %10000000000000, %00000000000000
        .word %11000000100100, %00000000000000
        .word %01000000111100, %00000000000000
        .word %01100000111100, %00000000100100
        .word %00100000111110, %00000000000000
        .word %00011111111100, %00000000000000
        .word %00011111111000, %00000000000000
        .word %00011111111000, %00000000000000
        .word %00011100111000, %00000000000000
        .word %00001101100000, %00000000000000
        .word %00001000100000, %00000000000000
; coin
        .word %00000000000000, %00000000000000
        .word %00000000000000, %00000000000000
        .word %00000000000000, %00000000000000
        .word %00001111000000, %00000000000000
        .word %00011111100000, %00001111000000
        .word %00111111110000, %00011001100000
        .word %00111111110000, %00011011100000
        .word %00111111110000, %00011001100000
        .word %00011111100000, %00001111000000
        .word %00001111000000, %00000000000000
        .word %00000000000000, %00000000000000
        .word %00000000000000, %00000000000000
; ring
        .word %00000000000000, %00000000000000
        .word %00000110000000, %00000000000000
        .word %00001111000000, %00000110000000
        .word %00000110000000, %00000000000000
        .word %00011111100000, %00000110000000
        .word %00111111110000, %00011001100000
        .word %00111001110000, %00010000100000
        .word %00111001110000, %00010000100000
        .word %00111111110000, %00011001100000
        .word %00011111100000, %00000110000000
        .word %00000110000000, %00000000000000
        .word %00000000000000, %00000000000000
; key
        .word %00000000000000, %00000000000000
        .word %00000000000000, %00000000000000
        .word %00000000000000, %00000000000000
        .word %00111000000000, %00000000000000
        .word %01111111111100, %00111000000000
        .word %11111111111110, %01101111111100
        .word %11111111111110, %01101100010100
        .word %01111100111110, %00111000010100
        .word %00111000010100, %00000000000000
        .word %00000000000000, %00000000000000
        .word %00000000000000, %00000000000000
        .word %00000000000000, %00000000000000
; spoon
        .word %00000000000000, %00000000000000
        .word %00000000000000, %00000000000000
        .word %00000000011100, %00000000000000
        .word %00000000111110, %00000000011100
        .word %00000000111110, %00000000011100
        .word %00000001111100, %00000000111000
        .word %00000011111000, %00000001000000
        .word %00000111000000, %00000010000000
        .word %00001110000000, %00000100000000
        .word %00011100000000, %00001000000000
        .word %00001000000000, %00000000000000
        .word %00000000000000, %00000000000000
; spark
        .word %00000000000000, %00000000000000
        .word %00000100000000, %00000000000000
        .word %00001110000000, %00000100000000
        .word %00001110000000, %00000100000000
        .word %00111111100000, %00001110000000
        .word %01111111110000, %00111111100000
        .word %00111111100000, %00001110000000
        .word %00001110000000, %00000100000000
        .word %00001110000000, %00000100000000
        .word %00000100000000, %00000000000000
        .word %00000000000000, %00000000000000
        .word %00000000000000, %00000000000000

        .include "lib/apple2.asm"
        .include "lib/sine.asm"
        .include "lib/sky.asm"
        .include "lib/letters.asm"
        .byte $60,$70,$38,$3C,$1C,$0E,$02,$01   ; and a feather, after the last

three:  .ds 3
wasn:   .ds 2
wasy:   .ds 16
wasc:   .ds 16
score:  .ds 1
scorehi: .ds 1
best:   .ds 1
besthi: .ds 1
day:    .ds 1
lives:  .ds 1
todo:   .ds 1
safe:   .ds 1
button: .ds 1
thing:  .ds 3
spot:   .ds 3
taken:  .ds 1
carrying: .ds 1
facing: .ds 1
beating: .ds 1
birdxl: .ds 1
birdx:  .ds 1
birdyl: .ds 1
birdy:  .ds 1
birdvx: .ds 1
birdvxh: .ds 1
birdvy: .ds 1
birdvyh: .ds 1
hawkon: .ds 1
hawkin: .ds 1
hawkx:  .ds 1
hawky:  .ds 1
catx:   .ds 1
caty:   .ds 1
catway: .ds 1
catup:  .ds 1

; Tables that are filled in, after the pictures.
sine    = $A600
rowlo   = $A700
rowhi   = $A7C0
bytes   = $A900
bits    = $AA00
imagelo = $AB00
imagehi = $AB90
