; COUCH PONG - Couch Plays demo cart (NROM). MIT licence, computermouth.
;
; Two-player pong: paddles and ball are sprites, the score is on the
; background, and the ball speeds up with every paddle hit in a rally.
; Each player presses Start on the title to join; the match begins once both
; are in. Up/Down move your paddle. First to 7 wins.
; Fully deterministic: RAM is cleared at reset and only the controllers
; and frame counters drive the game.

MIRRORING = 0
.include "common.s"

ST_TITLE  = 0
ST_SERVE  = 1
ST_PLAY   = 2
ST_OVER   = 3

TOP_Y     = 48              ; first pixel row inside the walls
BOT_Y     = 208             ; first pixel row of the bottom wall
BALL_MINY = TOP_Y
BALL_MAXY = BOT_Y - 8
PAD_H     = 32
PAD_MINY  = TOP_Y
PAD_MAXY  = BOT_Y - PAD_H
PAD_SPEED = 3
P1_X      = 16
P2_X      = 232
SPEED0    = $0180           ; 1.5 px/frame
SPEED_INC = $0020
SPEED_MAX = $0400
WIN_SCORE = 7
BALL_TILE = $08
PAD_TILE  = $0B

.segment "ZEROPAGE"
state:      .res 1
timer:      .res 1
padl_y:     .res 2          ; paddle top, players 1/2
bxf:        .res 1          ; ball x (8.8)
bx:         .res 1
byf:        .res 1          ; ball y (8.8)
by:         .res 1
vx:         .res 2          ; signed 8.8 (lo, hi)
vy:         .res 2
speed:      .res 2          ; current magnitude (lo, hi)
score:      .res 2
serve_to:   .res 1          ; 0 = toward player 1, 1 = toward player 2
rally:      .res 1
winner:     .res 1
joined:     .res 1          ; bit 0 = P1, bit 1 = P2
cur:        .res 1

LOGO_TILE = $C8
LOGO_W    = 18
LOGO_COL  = 7

.segment "CODE"

main:
    jsr enter_title
@loop:
    jsr read_pads
    jsr dispatch
    jsr update_sprites
    jsr present
    jmp @loop

dispatch:
    lda state
    asl a
    tax
    lda state_tbl+1,x
    pha
    lda state_tbl,x
    pha
    rts

state_tbl:
    .word st_title-1, st_serve-1, st_play-1, st_over-1

any_start:
    lda pad_new
    ora pad_new+1
    and #BTN_START
    rts

; ---------------------------------------------------------------- title

enter_title:
    jsr rendering_off
    lda #0
    jsr clear_nametable
    lda #<title_strs
    sta ptr
    lda #>title_strs
    sta ptr+1
    jsr draw_strs
    lda #$20
    sta PPUADDR
    lda #$84                ; row 4, col 4: orange bar
    sta PPUADDR
    lda #$01
    ldx #24
@l1:
    sta PPUDATA
    dex
    bne @l1
    lda #$21
    sta PPUADDR
    lda #$24                ; row 9, col 4: blue bar
    sta PPUADDR
    lda #$02
    ldx #24
@l2:
    sta PPUDATA
    dex
    bne @l2
    ; 2x logo, rows 6-7
    lda #$20
    sta PPUADDR
    lda #(6*32 + LOGO_COL)
    sta PPUADDR
    lda #LOGO_TILE
    ldx #LOGO_W
@lg1:
    sta PPUDATA
    clc
    adc #1
    dex
    bne @lg1
    ldy #$20
    sty PPUADDR
    ldy #(7*32 + LOGO_COL)
    sty PPUADDR
    ldx #LOGO_W
@lg2:
    sta PPUDATA
    clc
    adc #1
    dex
    bne @lg2
    lda #<attr_title
    sta ptr
    lda #>attr_title
    sta ptr+1
    jsr load_attrs
    jsr write_attrs
    lda #ST_TITLE
    sta state
    jsr result_reset        ; same frame the title state returns
    lda #0
    sta timer
    sta joined
    jsr hide_all
    ldx #0
    jsr slot_vb
    ldx #1
    jsr slot_vb
    jmp rendering_on

hide_all:
    lda #$FF
    ldx #0
@h:
    sta OAM,x
    inx
    bne @h
    rts

; Queue join slot X (2x2 tiles, rows 16-17): solid if joined, else outline.
slot_vb:
    stx cur
    lda joined
    and bit_of,x
    beq @empty
    lda col_idx,x
    sta tmp0
    sta tmp1
    sta tmp2
    sta tmp3
    jmp @put
@empty:
    lda outline_of,x
    sta tmp0
    clc
    adc #1
    sta tmp1
    adc #1
    sta tmp2
    adc #1
    sta tmp3
@put:
    lda slot_col,x
    sta tmp4
    ldy vbuf_len
    lda #$22
    sta VBUF,y
    sta VBUF+5,y
    lda tmp4
    sta VBUF+1,y
    ora #$20
    sta VBUF+6,y
    lda #2
    sta VBUF+2,y
    sta VBUF+7,y
    lda tmp0
    sta VBUF+3,y
    lda tmp1
    sta VBUF+4,y
    lda tmp2
    sta VBUF+8,y
    lda tmp3
    sta VBUF+9,y
    lda #$FF
    sta VBUF+10,y
    tya
    clc
    adc #10
    sta vbuf_len
    ldx cur
    rts

st_title:
    lda joined
    cmp #3
    bne @join
    ; both in: short pause so the second swatch shows, then play
    inc timer
    lda timer
    cmp #45
    bcc @done
    jmp enter_game
@join:
    ldx #0
@pl:
    lda pad_new,x
    and #BTN_START
    beq @next
    lda joined
    and bit_of,x
    bne @next
    lda joined
    ora bit_of,x
    sta joined
    jsr slot_vb
    stx cur
    lda join_pitch,x
    ldx #$00
    jsr beep
    ldx cur
@next:
    inx
    cpx #2
    bne @pl
    lda joined
    cmp #3
    bne @done
    lda #<status_go
    sta ptr
    lda #>status_go
    sta ptr+1
    jsr vb_str
@done:
    rts

; ---------------------------------------------------------------- game

enter_game:
    jsr result_reset
    jsr rendering_off
    lda #0
    jsr clear_nametable
    ; walls: rows 4-5 and 26-27 (bevelled), net down columns 15/16
    lda #$20
    sta PPUADDR
    lda #$80
    sta PPUADDR
    lda #$81
    jsr fill_row
    lda #$88
    jsr fill_row
    lda #$23
    sta PPUADDR
    lda #$40
    sta PPUADDR
    lda #$89
    jsr fill_row
    lda #$86
    jsr fill_row
    lda #PPUCTRL_INC32
    sta PPUCTRL
    lda #$20
    sta PPUADDR
    lda #$CF                ; row 6, col 15
    sta PPUADDR
    lda #$09
    ldx #20
@net1:
    sta PPUDATA
    dex
    bne @net1
    lda #$20
    sta PPUADDR
    lda #$D0                ; row 6, col 16
    sta PPUADDR
    lda #$0A
    ldx #20
@net2:
    sta PPUDATA
    dex
    bne @net2
    lda ppuctrl_s
    sta PPUCTRL
    ; HUD swatches
    lda #>(score1_addr - 1)
    sta PPUADDR
    lda #<(score1_addr - 1)
    sta PPUADDR
    lda #$10
    sta PPUDATA
    lda #>(score2_addr + 1)
    sta PPUADDR
    lda #<(score2_addr + 1)
    sta PPUADDR
    lda #$11
    sta PPUDATA
    lda #<attr_arena
    sta ptr
    lda #>attr_arena
    sta ptr+1
    jsr load_attrs
    jsr write_attrs
    lda #0
    sta score
    sta score+1
    sta serve_to
    jsr draw_scores_direct
    lda #(TOP_Y + BOT_Y - PAD_H) / 2
    sta padl_y
    sta padl_y+1
    jsr start_serve
    jmp rendering_on

; 32 copies of tile A at the current PPU address.
fill_row:
    ldx #32
@f:
    sta PPUDATA
    dex
    bne @f
    rts

PPUCTRL_INC32 = $84         ; NMI on, VRAM increment 32 (columns)

draw_scores_direct:
    lda #>score1_addr
    sta PPUADDR
    lda #<score1_addr
    sta PPUADDR
    lda score
    ora #'0'
    sta PPUDATA
    lda #>score2_addr
    sta PPUADDR
    lda #<score2_addr
    sta PPUADDR
    lda score+1
    ora #'0'
    sta PPUDATA
    rts

score1_addr = $2000 + 2*32 + 12
score2_addr = $2000 + 2*32 + 19

start_serve:
    lda #ST_SERVE
    sta state
    lda #0
    sta timer
    sta rally
    sta bxf
    sta byf
    lda #124
    sta bx
    lda #(TOP_Y + BOT_Y - 8) / 2
    sta by
    lda #<SPEED0
    sta speed
    lda #>SPEED0
    sta speed+1
    rts

st_serve:
    jsr move_paddles
    inc timer
    lda timer
    cmp #60
    bcc @wait
    ; launch toward serve_to, vertical direction alternates with the score
    lda serve_to
    jsr set_vx
    lda score
    clc
    adc score+1
    and #1
    tax
    lda serve_vy_lo,x
    sta vy
    lda serve_vy_hi,x
    sta vy+1
    lda #ST_PLAY
    sta state
@wait:
    rts

; vx = +speed (A = 1, toward player 2) or -speed (A = 0, toward player 1).
set_vx:
    cmp #0
    bne @pos
    lda #0
    sec
    sbc speed
    sta vx
    lda #0
    sbc speed+1
    sta vx+1
    rts
@pos:
    lda speed
    sta vx
    lda speed+1
    sta vx+1
    rts

move_paddles:
    ldx #0
@p:
    lda pad,x
    and #BTN_UP
    beq @down
    lda padl_y,x
    sec
    sbc #PAD_SPEED
    cmp #PAD_MINY
    bcs :+
    lda #PAD_MINY
:   sta padl_y,x
@down:
    lda pad,x
    and #BTN_DOWN
    beq @next
    lda padl_y,x
    clc
    adc #PAD_SPEED
    cmp #PAD_MAXY
    bcc :+
    lda #PAD_MAXY
:   sta padl_y,x
@next:
    inx
    cpx #2
    bne @p
    rts

st_play:
    jsr move_paddles
    ; move ball
    lda bxf
    clc
    adc vx
    sta bxf
    lda bx
    adc vx+1
    sta bx
    lda byf
    clc
    adc vy
    sta byf
    lda by
    adc vy+1
    sta by
    ; top / bottom walls
    cmp #BALL_MINY
    bcs @nottop
    lda #BALL_MINY
    sta by
    jsr flip_vy
    jmp @walls_done
@nottop:
    cmp #BALL_MAXY+1
    bcc @walls_done
    lda #BALL_MAXY
    sta by
    jsr flip_vy
@walls_done:
    lda vx+1
    bmi @left
    ; ---- moving right: player 2 paddle or goal
    lda bx
    cmp #248
    bcc :+
    lda #0                  ; player 1 scores
    jmp point
:   cmp #(P2_X - 7)
    bcc @done
    cmp #(P2_X + 8)
    bcs @done
    ldx #1
    jsr paddle_overlap
    bcc @done
    lda #(P2_X - 8)
    sta bx
    ldx #1
    jsr hit
    lda #0
    jmp set_vx
@left:
    ; ---- moving left: player 1 paddle or goal
    lda bx
    cmp #4
    bcs :+
    lda #1                  ; player 2 scores
    jmp point
:   cmp #(P1_X + 8)
    bcs @done
    cmp #(P1_X - 7)
    bcc @done
    ldx #0
    jsr paddle_overlap
    bcc @done
    lda #(P1_X + 8)
    sta bx
    ldx #0
    jsr hit
    lda #1
    jmp set_vx
@done:
    rts

flip_vy:
    lda #0
    sec
    sbc vy
    sta vy
    lda #0
    sbc vy+1
    sta vy+1
    lda #$A0
    ldx #$00
    jmp beep

; Carry set if the ball overlaps paddle X vertically.
paddle_overlap:
    lda by
    clc
    adc #7
    cmp padl_y,x
    bcc @no                 ; ball bottom above paddle top
    lda padl_y,x
    clc
    adc #(PAD_H - 1)
    cmp by
    bcc @no                 ; paddle bottom above ball top
    sec
    rts
@no:
    clc
    rts

; Paddle X returned the ball: speed up, pick the bounce angle.
hit:
    inc rally
    lda speed
    clc
    adc #<SPEED_INC
    sta speed
    lda speed+1
    adc #>SPEED_INC
    sta speed+1
    cmp #>SPEED_MAX
    bcc :+
    lda #<SPEED_MAX
    sta speed
    lda #>SPEED_MAX
    sta speed+1
:   ; zone = (by + 4 - paddle_y + 3) / 4, clamped to 0..9
    lda by
    clc
    adc #7
    sec
    sbc padl_y,x
    bcs :+
    lda #0
:   lsr a
    lsr a
    cmp #10
    bcc :+
    lda #9
:   tay
    lda zone_vy_lo,y
    sta vy
    lda zone_vy_hi,y
    sta vy+1
    lda #$50
    ldx #$00
    jmp beep

; A = player who scored.
point:
    tax
    stx winner
    inc score,x
    lda score,x             ; mirror into the result block
    sta RES_SCORE,x
    ; receiver of the next serve is the player who conceded
    txa
    eor #1
    sta serve_to
    lda score_addr_lo,x
    sta vaddr
    lda #>score1_addr
    sta vaddr+1
    lda score,x
    ora #'0'
    jsr vb_put1
    lda #$FF
    ldx #$21
    jsr beep
    ldx winner
    lda score,x
    cmp #WIN_SCORE
    bcs @gameover
    jmp start_serve
@gameover:
    lda winner
    sta RES_WIN
    lda #1
    sta RES_OVER
    lda #ST_OVER
    sta state
    lda #0
    sta timer
    lda #$FF
    sta by                  ; hide ball
    ; message band rows 12-15, cols 8-23 on the text palette
    ldx #(3*8 + 2)
    sta ATTR,x
    sta ATTR+1,x
    sta ATTR+2,x
    sta ATTR+3,x
    lda #4
    sta tmp1
    jsr vb_attr_run
    lda #<msg_blank12
    sta ptr
    lda #>msg_blank12
    sta ptr+1
    jsr vb_str
    lda #<msg_blank15
    sta ptr
    lda #>msg_blank15
    sta ptr+1
    jsr vb_str
    lda #<msg_blank14
    sta ptr
    lda #>msg_blank14
    sta ptr+1
    jsr vb_str
    lda #<msg_win
    sta ptr
    lda #>msg_win
    sta ptr+1
    jsr vb_str
    ; patch the '#' (offset 8 of 16)
    lda vbuf_len
    sec
    sbc #(16 - 8)
    tax
    lda winner
    clc
    adc #'1'
    sta VBUF,x
    rts

st_over:
    lda timer
    cmp #60
    bcc @tick
    bne @poll
    lda #<msg_again
    sta ptr
    lda #>msg_again
    sta ptr+1
    jsr vb_str
@poll:
    jsr any_start
    beq @tick
    jmp enter_title
@tick:
    lda timer
    cmp #$FF
    beq :+
    inc timer
:   rts

; Paddles (4 sprites each) and ball into shadow OAM.
update_sprites:
    lda state
    bne :+
    rts                     ; title: nothing
:   ldy #0
    ldx #0
@pad:
    lda padl_y,x
    sec
    sbc #1
    sta tmp0
    lda #4
    sta tmp1
@seg:
    lda tmp0
    sta OAM,y
    lda #PAD_TILE
    sta OAM+1,y
    txa                     ; sprite palette 0 / 1 = player colour
    sta OAM+2,y
    lda paddle_x,x
    sta OAM+3,y
    iny
    iny
    iny
    iny
    lda tmp0
    clc
    adc #8
    sta tmp0
    dec tmp1
    bne @seg
    inx
    cpx #2
    bne @pad
    ; ball
    lda by
    cmp #$FF
    beq :+
    sec
    sbc #1
:   sta OAM,y
    lda #BALL_TILE
    sta OAM+1,y
    lda #2
    sta OAM+2,y
    lda bx
    sta OAM+3,y
    rts

; ---------------------------------------------------------------- data

.segment "RODATA"

palette:
    .byte $0F, $27, $21, $00    ; 0 field: swatches orange/blue, net grey
    .byte $0F, $27, $21, $00
    .byte $0F, $06, $16, $26    ; 2 walls / logo: site accent
    .byte $0F, $00, $10, $30    ; 3 text
    .byte $0F, $27, $0F, $30    ; sprites: P1 paddle orange
    .byte $0F, $21, $0F, $30    ;          P2 paddle sky blue
    .byte $0F, $30, $0F, $30    ;          ball white
    .byte $0F, $30, $0F, $30

paddle_x:       .byte P1_X, P2_X
score_addr_lo:  .byte <score1_addr, <score2_addr
serve_vy_lo:    .byte $80, $80
serve_vy_hi:    .byte $00, $FF      ; +0.5 / -0.5
zone_vy_lo:     .byte $00, $80, $00, $80, $C0, $40, $80, $00, $80, $00
zone_vy_hi:     .byte $FE, $FE, $FF, $FF, $FF, $00, $00, $01, $01, $02
bit_of:         .byte $01, $02
col_idx:        .byte 1, 2
outline_of:     .byte $60, $64
slot_col:       .byte 10, 20
join_pitch:     .byte $D0, $B0

title_strs:
    STR 12,  3, "P1-P2: PRESS START TO JOIN"
    STR 18, 10, "P1"
    STR 18, 20, "P2"
    STR 20,  4, "   WAITING FOR PLAYERS  "
    STR 22,  6, "UP/DOWN MOVES PADDLE"
    STR 24,  8, "FIRST TO 7 WINS"
    STR 26,  2, "COUCH PLAYS DEMO CART - MIT"
    .byte $FF

status_go:   STR 20, 4, "        GET READY       "
msg_blank12: STR 12, 8, "                "
msg_blank14: STR 14, 8, "                "
msg_blank15: STR 15, 8, "                "
msg_win:     STR 13, 8, " PLAYER # WINS! "
msg_again:   STR 15, 8, "  PRESS  START  "

.include "attr.s"
.include "chr.s"
