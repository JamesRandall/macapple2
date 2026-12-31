; Harp: Bach's first prelude, in C, from the Well-Tempered Clavier, on the Mockingboard, with every string that
; sounds seen to. Space stops it and starts it, the left and right arrows change how fast, and ESC stops.
;
; Written for MacApple2; any Apple II with 48K and a Mockingboard in slot 4. Six voices are taken in turn, so
; that each note rings on while the next five are played.

VIA     = $C400                 ; its first chip's; the second's is $80 on
VOICES  = 6
STRINGS = 32
TOP     = 38                    ; the line the longest starts at
FLOOR   = 168                   ; and where they all end
EDGE    = 4                     ; the column the first's in

row     = $06
from    = $08
count   = $19
line    = $1A
column  = $1B
temp    = $1C
bar     = $1D
step    = $1E
tick    = $1F
speed   = $CE
voice   = $CF
playing = $D7
phase   = $E3
loud    = $EB
string  = $EC
chip    = $ED

        .org $6000
        .run start

start:
        jsr rows
        lda PAGE1
        lda HIRES
        lda FULL
        lda GRAPHICS
        jsr paint
        jsr sound
        lda #11
        sta speed
        lda #1
        sta playing
again:  lda #0
        sta bar
        sta step
        sta voice
        sta phase
        lda #30
        sta tick
        ldx #VOICES-1
        lda #0
@quiet  sta left,x
        sta note,x
        dex
        bpl @quiet

loop:
        jsr wait
        lda playing
        beq @keys
        dec tick
        bne @ring
        jsr next
@ring   jsr ring
@keys   lda KBD
        bpl loop
        sta STROBE
        cmp #ESC
        beq @leave
        cmp #LEFTKEY
        beq @slower
        cmp #RIGHTKEY
        beq @faster
        lda playing             ; anything else stops it, or goes on
        eor #1
        sta playing
        bne loop
        jsr hush
        jmp loop
@slower lda speed
        cmp #20
        bcs loop
        inc speed
        bne loop
@faster lda speed
        cmp #7
        bcc loop
        dec speed
        bne loop
@leave  jsr hush
        jmp leave

; Until the next sixtieth of a second, by the card's own timer: a II+ has nothing else to go by.
wait:
@until  lda VIA+13
        and #$40
        beq @until
        sta VIA+13
        rts

; ----- The music -----
; A bar is five notes, played 1 2 3 4 5 3 4 5, twice. The last three aren't like the others, and are written out.
next:
        lda speed
        sta tick
        lda bar
        cmp #32
        bcs @end
        asl a
        asl a
        adc bar                 ; (no carry: it's never more than 132)
        sta temp
        lda step
        and #7
        tax
        lda order,x
        clc
        adc temp
        tax
        lda bars,x
        jmp @play
@end    sbc #32                 ; (the carry's set)
        asl a
        asl a
        asl a
        asl a
        ora step
        tax
        lda ending,x
        beq @rest
@play   jsr pluck
@rest   inc step
        lda step
        cmp #16
        bcc @done
        lda #0
        sta step
        inc bar
        lda bar
        cmp #34                 ; the last chord goes slower, and is left to ring
        bcs @last
        rts
@last   cmp #35
        bcs @over
        lda #6
        sta tick
@done   rts
@over   lda #0
        sta bar
        lda #180
        sta tick
        rts

; Plays string A - 1, on the voice that was played the longest ago.
pluck:
        sta string
        dec string
        ldx voice
        lda note,x              ; whatever it was playing is still, now
        beq @new
        ldy left,x
        beq @new
        sec
        sbc #1
        tay
        lda #0
        jsr shake
@new    ldx voice
        ldy string              ; one that's already going starts again, on this voice
        iny
        tya
        ldy #VOICES-1
@same   cmp note,y
        bne @other
        lda #0
        sta left,y
        sta note,y
        lda string
        clc
        adc #1
@other  dey
        bpl @same
        sta note,x
        lda #LONG
        sta left,x
        ldy string
        lda pitchlo,y           ; how high, in two registers
        pha
        lda tone,x
        ldy board,x
        sty chip
        tay
        pla
        jsr put
        ldy string
        lda pitchhi,y
        ldx voice
        ldy tone,x
        iny
        jsr put
        ldx voice
        inx
        cpx #VOICES
        bcc @kept
        ldx #0
@kept   stx voice
        rts

; Each voice gets quieter, and its string moves less, and the other way from last time.
ring:
        inc phase
        ldx #VOICES-1
@voice  stx count
        lda left,x
        beq @next
        dec left,x
        lsr a
        lsr a
        tay
        lda fade,y
        sta loud
        lda board,x
        sta chip
        lda volume,x
        tay
        lda loud
        jsr put
        ldx count
        txa                     ; three of them this time and three the next
        eor phase
        and #1
        bne @next
        ldy left,x
        bne @moving
        lda note,x
        beq @next
        tay
        dey
        lda #0
        beq @shake
@moving lda note,x
        tay
        dey
        lda loud
        lsr a
        lsr a
        clc
        adc #1
        asl a
        sta temp
        lda phase
        lsr a
        and #1
        ora temp
@shake  jsr shake
@next   ldx count
        dex
        bpl @voice
        rts

; Register Y of the chip that CHIP says is A.
put:
        ldx chip
        pha
        tya
        sta VIA+1,x
        lda #7                  ; its number,
        sta VIA,x
        lda #4
        sta VIA,x
        pla
        sta VIA+1,x
        lda #6                  ; and then what's in it
        sta VIA,x
        lda #4
        sta VIA,x
        rts

sound:
        ldx #0
@chip   lda #$FF
        sta VIA+3,x
        lda #7
        sta VIA+2,x
        lda #0
        sta VIA,x               ; (reset)
        lda #4
        sta VIA,x
        stx chip
        ldy #7
        lda #$38                ; three tones, and no noise
        jsr put
        lda chip
        eor #$80
        tax
        bne @chip
        lda #$40                ; and the timer goes round and round
        sta VIA+11
        lda #$7F
        sta VIA+14
        lda #<17028
        sta VIA+4
        lda #>17028
        sta VIA+5
        rts
hush:
        ldx #VOICES-1
@each   stx count
        lda board,x
        sta chip
        ldy volume,x
        lda #0
        jsr put
        ldx count
        dex
        bpl @each
        rts

; ----- The strings -----
; String Y, as it is with A: 0 still, and from 2 up, how far it's going by twos, and which way in bit 0. It
; goes furthest in the middle: a quarter of its length has the same picture all the way down.
shake:
        sta temp
        tya
        pha
        tax
        lda #FLOOR              ; an eighth of how long it is,
        sec
        sbc starts,x
        pha
        lsr a
        lsr a
        lsr a
        sta quarter8
        pla                     ; and what's over stays as it was, at the top
        and #7
        clc
        adc starts,x
        sta line
        txa
        clc
        adc #EDGE
        sta column
        ldx #0
@part   stx eighth
        lda temp
        asl a
        asl a
        asl a
        ora eighth
        tax
        lda wave,x
        sta shapely
        ldx quarter8
        ldy line
@line   lda rowlo,y
        sta row
        lda rowhi,y
        sta row+1
        sty line
        ldy column
        lda shapely
        sta (row),y
        ldy line
        iny
        dex
        bne @line
        sty line
        ldx eighth
        inx
        cpx #8
        bne @part
        pla
        tay
        rts

; ----- The picture -----
paint:
        lda #0
        tay
        sta row
        ldx #$20
        stx row+1
@clear  sta (row),y
        iny
        bne @clear
        inc row+1
        dex
        bne @clear
        lda #STRINGS-1
        sta string
@string ldy string
        lda #0
        jsr shake
        ldx string
        lda starts,x
        sta line
        txa
        clc
        adc #EDGE
        tay
        ldx #8
@short  stx count               ; (the few lines at the top that never move)
        ldx line
        lda rowlo,x
        sta row
        lda rowhi,x
        sta row+1
        lda #$08
        sta (row),y
        inc line
        ldx count
        dex
        bne @short
        dec string
        bpl @string
; The neck: gold, over the tops of the strings, as thick as it is wide.
        ldx #EDGE-1
@neck   stx column
        lda starts              ; (the one at each end has no string)
        cpx #EDGE
        bcc @top
        lda starts+STRINGS-1
        cpx #EDGE+STRINGS
        bcs @top
        lda starts-EDGE,x
@top    sec
        sbc #13
        sta line
        lda #14
        sta count
        jsr gold
        ldx column
        inx
        cpx #EDGE+STRINGS+1
        bne @neck
; The soundboard, and the pillar at the left.
        ldx #EDGE-1
@board  stx column
        lda #FLOOR
        sta line
        lda #10
        sta count
        jsr gold
        ldx column
        inx
        cpx #EDGE+STRINGS+1
        bne @board
        lda #EDGE-1
        sta column
        lda #TOP-13
        sta line
        lda #FLOOR-TOP+23
        sta count
; COUNT lines of gold down from LINE, with a dark one near the bottom.
gold:
        ldy line
        lda rowlo,y
        sta row
        lda rowhi,y
        sta row+1
        lda column
        tay
        lsr a
        lda #$AA                ; orange
        bcc @even
        lda #$D5
@even   ldx count
        cpx #2
        bne @not
        lda #$FF                ; and a shine
@not    sta (row),y
        inc line
        dec count
        bne gold
        rts

; ----- What it's made of -----
LONG    = 124                   ; how many sixtieths a note rings for
fade:   .byte 0,1,1,2,2,3,3,4,4,5,5,6,6,7,7,7,8,8,8,9,9,9,10,10,11,11,12,12,13,13,14,13
; Which chip a voice is on, and its registers there: the first note goes left, the next right, and so on.
board:  .byte $00,$80,$00,$80,$00,$80
tone:   .byte 0,0,2,2,4,4
volume: .byte 8,8,9,9,10,10
; A byte of string for each eighth of it: still, (one that's not used), then four sizes, each this way and that.
wave:   .byte $08,$08,$08,$08,$08,$08,$08,$08,$08,$08,$08,$08,$08,$08,$08,$08
        .byte $08,$08,$0C,$0C,$0C,$0C,$08,$08,$08,$08,$18,$18,$18,$18,$08,$08
        .byte $08,$0C,$0C,$14,$14,$0C,$0C,$08,$08,$18,$18,$14,$14,$18,$18,$08
        .byte $0C,$14,$94,$A2,$A2,$94,$14,$0C,$18,$14,$94,$A2,$A2,$94,$14,$18
        .byte $0C,$94,$A2,$C1,$C1,$A2,$94,$0C,$18,$94,$A2,$C1,$C1,$A2,$94,$18
order:  .byte 0,1,2,3,4,2,3,4
; The bars, by their strings from 1, and then the last three in full (0's a rest).
bars:
        .byte 17,20,23,26,29,  17,18,24,28,30,  16,18,23,28,30,  17,20,23,26,29
        .byte 17,20,24,29,32,  17,18,22,24,28,  16,18,23,28,31,  16,17,20,23,26
        .byte 14,17,20,23,26,  8,14,18,22,26,  12,16,18,23,25,  12,15,20,23,27
        .byte 11,14,18,24,28,  11,13,18,21,25,  10,12,17,23,26,  10,11,14,17,21
        .byte 8,11,14,17,21,  4,8,12,16,21,  7,10,12,17,20,  7,12,15,17,20
        .byte 2,11,14,17,20,  3,7,14,17,19,  5,11,16,17,18,  4,11,12,16,18
        .byte 4,10,12,17,20,  4,8,12,17,21,  4,8,12,16,21,  4,9,14,17,22
        .byte 4,10,12,17,23,  4,8,12,17,21,  4,8,12,16,21,  1,7,12,15,20
ending:
        .byte 1,7,11,14,17,21,17,14,17,14,11,14,11,8,11,8
        .byte 1,6,12,16,18,21,18,16,18,16,12,16,8,11,10,8
        .byte 1,7,10,12,17,0,0,0,0,0,0,0,0,0,0,0
; How long each string's wave is, in sixteens of the card's clock: 32 of them, from the C two below the middle one.
pitchlo: .byte 207,219,178,139,102,5,232,178,154,131,109,69,51,34,18,2,244,217,205,193
        .byte 183,172,163,145,129,122,115,109,97,91,81,72
pitchhi: .byte 3,2,2,2,2,2,1,1,1,1,1,1,1,1,1,1,0,0,0,0
        .byte 0,0,0,0,0,0,0,0,0,0,0,0
; The line each starts at.
starts: .byte 38,37,36,35,35,35,36,37,39,41,44,48,51,55,60,64,69,74,78,82
        .byte 86,90,93,96,98,100,102,103,103,104,104,104
        .include "lib/apple2.asm"

rowlo:  .ds 192
rowhi:  .ds 192
left:   .ds VOICES              ; how long each voice has left to ring
note:   .ds VOICES              ; and its string, from 1
quarter8: .ds 1
eighth: .ds 1
shapely: .ds 1
