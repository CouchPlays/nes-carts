; COUCH DIVER - Couch Plays demo cart (NROM). MIT licence, computermouth.
;
; A tiny diver digs down between the cushions of an endless couch. Each move
; is one tile, and the world only advances when the diver acts (turn-based):
; after every move, loose things (keys, phones, mugs) with nothing under them
; fall one tile, and dust bunnies take one step toward the diver. A loose
; thing that is falling and lands on the diver squashes them; a bunny that
; steps onto the diver catches them. One life. Buried lost things (coins,
; popcorn, a remote) are points. Springs take two digs (the first bends it,
; which also takes a turn). Loose things can be pushed sideways into a gap.
;
; Turns, for solo play and for Crowd rooms (Democracy, Anarchy, Pass):
;   - a turn is a NEW press of a direction (a press edge). If several
;     directions are new at once: down, then left, right, up.
;   - at most one turn per TURN_GAP (10) frames: 6 turns a second at most.
;     One press that arrives while the game is still drawing the last turn
;     is kept (the latest wins) and played as soon as it may; nothing queues
;     beyond that.
;   - a direction HELD for REPEAT_DELAY (32) frames repeats every REPEAT_RATE
;     (16) frames (3.75 turns a second). 32 is above the largest Crowd
;     hold_frames (30), so a Democracy winner (held hold_frames once a
;     round) is always exactly one move, and an Anarchy press held 6 frames
;     is one move. A busy Anarchy crowd that keeps one direction held gets
;     the slow repeat, not a move per press.
;   - bumping into a wall, a bunny or a loose thing you can't push is not a
;     turn (nothing moves).
;   - game over: A or Start starts a new dive after 1.5 s (presses that were
;     already on their way don't restart it by accident); Select: title.
;
; One player, controller 1 only. Deterministic: RAM is cleared at reset, the
; couch is generated from a PRNG seeded with the frame counter at the moment
; Start (or A) is pressed, and nothing reads anything but controller 1.
; No result block: the cart clears the "CL" magic at $07F0, so the app
; records no scores for it (no score recording for 1-player games).
;
; Screen: 16 x 15 cells of 16x16 px. The top row is the HUD, the next 14 are
; the couch (columns 0 and 15 are the couch's arms). The view scrolls down a
; cell at a time (horizontal mirroring: nametables $2000 and $2800 form a
; ring of 30 cell rows); the HUD is redrawn into whichever ring row is at
; the top. The world is a ring of 32 rows x 16 cells in RAM.

MIRRORING = 0
.include "common.s"

ST_TITLE     = 0
ST_PLAY      = 1
ST_OVER      = 2

TURN_GAP     = 10
REPEAT_DELAY = 32
REPEAT_RATE  = 16
SCROLL_AT    = 6            ; the view scrolls when the diver goes below cell row 6
START_X      = 7
START_K      = 2            ; the diver starts on world row 2 (row 1 is the seat)
OVER_PANEL   = 30           ; frames after the end before the panel is drawn
OVER_AGAIN   = 90           ; frames after the end before A restarts
CTRL         = $88          ; NMI on, BG table 0, sprites table 1, nametable $2000
FALLING      = $40          ; cell flags: falling (loose things)
MOVED        = $80          ;             moved this turn (cleared after it)

SFX_STEP     = 1
SFX_DIG      = 2
SFX_PUSH     = 3
SFX_THUD     = 4
SFX_SPRING   = 5
SFX_ITEM     = 6
SFX_DEAD     = 7

.segment "ZEROPAGE"
state:      .res 1
ticks:      .res 2          ; main loop frames since reset
rng:        .res 2
cam:        .res 2          ; world row at the top of the screen (the HUD row)
cam_ring:   .res 1          ; its ring row in VRAM (0-29)
scroll_y:   .res 1
dv_x:       .res 1          ; diver column (1-14)
dv_k:       .res 1          ; diver row on screen (1-14), world row = cam + dv_k
depth:      .res 2          ; deepest row reached, below the start
score:      .res 2
n_coin:     .res 1          ; found: coins, popcorn, remotes (keep in this order)
n_pop:      .res 1
n_remote:   .res 1
cool:       .res 1          ; frames until the next turn may start
rep:        .res 1          ; held-direction repeat countdown
latch:      .res 1          ; the press waiting to be played (direction bits)
job:        .res 1          ; scroll in progress: 1 draw the incoming row, 2 switch
dq_head:    .res 1
dq_tail:    .res 1
hud_dirty:  .res 1
dead_why:   .res 1          ; the cell type that got the diver
over_t:     .res 1
face:       .res 1          ; $40 = facing left
pose_t:     .res 1
sfx_want:   .res 1
tdir:       .res 1
nk:         .res 1
nx:         .res 1
sk:         .res 1
sx:         .res 1
cur_t:      .res 1
cur_r:      .res 1
bdx:        .res 1
bdy:        .res 1
gen:        .res 2          ; world row being generated
level:      .res 1
safe:       .res 1
rsave:      .res 1
msave:      .res 1
mtmp:       .res 1
ptr2:       .res 2
dig:        .res 5

.segment "BSS"
world:      .res 512        ; 32 rows x 16 cells: type (low 4 bits) + flags
sattr:      .res 128        ; shadow of both attribute tables
dq:         .res 128        ; cells to redraw: k * 16 + column
hudbuf:     .res 64
linebuf:    .res 32

.segment "CODE"

.assert <world = 0, error, "world must be page aligned"

main:
    lda #0
    sta RESULT              ; no result block (see the top of this file)
    sta RESULT+1
    jsr enter_title
@loop:
    inc ticks
    bne :+
    inc ticks+1
:   jsr read_pads
    jsr dispatch
    jsr update_sprites
    jsr present_scroll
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
    .word st_title-1, st_play-1, st_over-1

; Like present, then set the vertical scroll while still in vblank (the
; shared NMI handler resets the scroll to 0,0 after its uploads; the VRAM
; uploads here are kept under ~80 bytes a frame so there is time left).
present_scroll:
    lda #1
    sta nmi_ready
    jsr wait_frame
    lda #0
    sta PPUSCROLL
    lda scroll_y
    sta PPUSCROLL
    rts

; ---------------------------------------------------------------- helpers

; Random byte in A (16-bit Galois LFSR, polynomial $0039). Keeps X and Y.
rand:
    sty rsave
    ldy #8
    lda rng
@l:
    asl a
    rol rng+1
    bcc :+
    eor #$39
:   dey
    bne @l
    sta rng
    ldy rsave
    rts

; A = world row (low byte) -> ptr = its 16 cells. Keeps X and Y.
row_ptr:
    and #31
    sta ptr
    lsr a
    lsr a
    lsr a
    lsr a
    clc
    adc #>world
    sta ptr+1
    lda ptr
    asl a
    asl a
    asl a
    asl a
    sta ptr
    rts

; A = screen row k -> ptr = world row cam + k.
row_ptr_k:
    clc
    adc cam
    jmp row_ptr

; A = screen row k -> ptr2 = world row cam + k. Keeps X and Y.
row_ptr2_k:
    clc
    adc cam
    and #31
    sta ptr2
    lsr a
    lsr a
    lsr a
    lsr a
    clc
    adc #>world
    sta ptr2+1
    lda ptr2
    asl a
    asl a
    asl a
    asl a
    sta ptr2
    rts

; X = ring row of screen row sk.
ring_of_k:
    lda cam_ring
    clc
    adc sk
    cmp #30
    bcc :+
    sbc #30
:   tax
    rts

; tmp3:tmp2 (16-bit) -> five ASCII digits in dig.
to_dig:
    ldy #0
@place:
    ldx #'0'
@sub:
    lda tmp2
    sec
    sbc pow_lo,y
    sta tmp4
    lda tmp3
    sbc pow_hi,y
    bcc @next
    sta tmp3
    lda tmp4
    sta tmp2
    inx
    bne @sub
@next:
    stx dig,y
    iny
    cpy #4
    bne @place
    lda tmp2
    ora #'0'
    sta dig+4
    rts

; A = 0-99 -> tens digit in tmp0, ones digit in A (ASCII).
two_dig:
    ldx #'0'
@t:
    cmp #10
    bcc @o
    sbc #10
    inx
    bne @t
@o:
    stx tmp0
    ora #'0'
    rts

; Copy the 1024-byte screen at (ptr) to nametable 0 (rendering off).
copy_screen:
    lda #$20
    sta PPUADDR
    lda #$00
    sta PPUADDR
    ldy #0
    ldx #4
@l:
    lda (ptr),y
    sta PPUDATA
    iny
    bne @l
    inc ptr+1
    dex
    bne @l
    rts

load_palette:
    lda #$3F
    sta PPUADDR
    lda #$00
    sta PPUADDR
    ldx #0
@l:
    lda palette,x
    sta PPUDATA
    inx
    cpx #32
    bne @l
    rts

; Queue cell (A = k, X = column) for a redraw (rows past the screen are
; skipped). Keeps X and Y.
mark:
    cmp #15
    bcs @r
    sty msave
    asl a
    asl a
    asl a
    asl a
    stx mtmp
    ora mtmp
    ldy dq_tail
    sta dq,y
    iny
    tya
    and #$7F
    cmp dq_head
    beq @full               ; full: drop it (only the picture would lag)
    sta dq_tail
@full:
    ldy msave
@r:
    rts

; Shadow attribute for column sx of ring row cur_r gets palette A.
; Returns X = the shadow byte's index.
set_attr:
    sta tmp1
    ldx cur_r
    lda sx
    and #1
    ora ring_q2,x
    sta tmp2                ; quadrant 0-3
    lda sx
    lsr a
    clc
    adc ring_sidx,x
    tax
    ldy tmp2
    lda sattr,x
    and qclear,y
    sta tmp3
    lda tmp1
    asl a
    asl a
    ora tmp2
    tay
    lda palq,y
    ora tmp3
    sta sattr,x
    rts

; Queue the 8 attribute bytes of ring row cur_r.
queue_attr_row:
    ldx cur_r
    ldy vbuf_len
    lda ring_ahi,x
    sta VBUF,y
    lda ring_alo,x
    sta VBUF+1,y
    lda #8
    sta VBUF+2,y
    sta tmp0
    lda ring_sidx,x
    tax
    iny
    iny
    iny
@l:
    lda sattr,x
    sta VBUF,y
    inx
    iny
    dec tmp0
    bne @l
    lda #$FF
    sta VBUF,y
    sty vbuf_len
    rts

; Queue screen row A (0-15) of the world, tiles and attributes (78 bytes).
queue_row:
    sta sk
    jsr row_ptr_k
    jsr ring_of_k
    stx cur_r
    ldy vbuf_len
    lda ring_hi,x
    sta VBUF,y
    iny
    lda ring_lo,x
    sta VBUF,y
    iny
    lda #64                 ; both tile rows of the cell row in one run
    sta VBUF,y
    iny
    lda #0
    sta sx
@top:
    sty tmp0
    ldy sx
    lda (ptr),y
    and #$0F
    tax
    ldy tmp0
    lda mt_tl,x
    sta VBUF,y
    iny
    lda mt_tr,x
    sta VBUF,y
    iny
    inc sx
    lda sx
    cmp #16
    bne @top
    lda #0
    sta sx
@bot:
    sty tmp0
    ldy sx
    lda (ptr),y
    and #$0F
    tax
    ldy tmp0
    lda mt_bl,x
    sta VBUF,y
    iny
    lda mt_br,x
    sta VBUF,y
    iny
    inc sx
    lda sx
    cmp #16
    bne @bot
    lda #$FF
    sta VBUF,y
    sty vbuf_len
    lda #0
    sta sx
@attr:
    ldy sx
    lda (ptr),y
    and #$0F
    tax
    lda mt_pal,x
    jsr set_attr
    inc sx
    lda sx
    cmp #16
    bne @attr
    jmp queue_attr_row

; Queue one cell (A = k * 16 + column): 2 tile pairs + 1 attribute (14 bytes).
queue_cell:
    pha
    and #$0F
    sta sx
    pla
    lsr a
    lsr a
    lsr a
    lsr a
    sta sk
    jsr row_ptr_k
    jsr ring_of_k
    stx cur_r
    ldy sx
    lda (ptr),y
    and #$0F
    sta tmp4
    lda sx
    asl a
    clc
    adc ring_lo,x
    sta tmp0
    ldy vbuf_len
    lda ring_hi,x
    sta VBUF,y
    sta VBUF+5,y
    lda tmp0
    sta VBUF+1,y
    clc
    adc #32
    sta VBUF+6,y
    lda #2
    sta VBUF+2,y
    sta VBUF+7,y
    ldx tmp4
    lda mt_tl,x
    sta VBUF+3,y
    lda mt_tr,x
    sta VBUF+4,y
    lda mt_bl,x
    sta VBUF+8,y
    lda mt_br,x
    sta VBUF+9,y
    tya
    clc
    adc #10
    sta vbuf_len
    lda mt_pal,x
    jsr set_attr
    ldy vbuf_len
    lda sattr,x
    sta VBUF+3,y
    ldx cur_r
    lda ring_ahi,x
    sta VBUF,y
    lda sx
    lsr a
    clc
    adc ring_alo,x
    sta VBUF+1,y
    lda #1
    sta VBUF+2,y
    lda #$FF
    sta VBUF+4,y
    tya
    clc
    adc #4
    sta vbuf_len
    rts

; Up to 5 queued cells (70 bytes).
flush_cells:
    lda #5
    sta tmp5
@n:
    ldx dq_head
    cpx dq_tail
    beq @done
    lda dq,x
    pha
    inx
    txa
    and #$7F
    sta dq_head
    pla
    jsr queue_cell
    dec tmp5
    bne @n
@done:
    rts

; ---------------------------------------------------------------- HUD

; hudbuf = the two HUD lines with the current numbers.
hud_build:
    ldx #63
@c:
    lda hud_tpl,x
    sta hudbuf,x
    dex
    bpl @c
    lda depth
    sta tmp2
    lda depth+1
    sta tmp3
    jsr to_dig
    ldx #3
@d:
    lda dig+1,x
    sta hudbuf+32+7,x
    dex
    bpl @d
    lda n_coin
    jsr two_dig
    sta hudbuf+32+17
    lda tmp0
    sta hudbuf+32+16
    lda n_pop
    jsr two_dig
    sta hudbuf+32+23
    lda tmp0
    sta hudbuf+32+22
    lda n_remote
    jsr two_dig
    sta hudbuf+32+29
    lda tmp0
    sta hudbuf+32+28
    rts

; Queue hudbuf into the top ring row (67 bytes).
queue_hud_text:
    lda #0
    sta sk
    jsr ring_of_k
    stx cur_r
    ldy vbuf_len
    lda ring_hi,x
    sta VBUF,y
    iny
    lda ring_lo,x
    sta VBUF,y
    iny
    lda #64
    sta VBUF,y
    iny
    ldx #0
@l:
    lda hudbuf,x
    sta VBUF,y
    iny
    inx
    cpx #64
    bne @l
    lda #$FF
    sta VBUF,y
    sty vbuf_len
    rts

; HUD text plus its attributes (78 bytes).
queue_hud:
    jsr queue_hud_text
    lda #0
    sta sx
@a:
    ldx sx
    lda hud_pal,x
    jsr set_attr
    inc sx
    lda sx
    cmp #16
    bne @a
    jmp queue_attr_row

; ---------------------------------------------------------------- sound

; Remember the most important sound of this turn (A = SFX_*).
want_sfx:
    cmp sfx_want
    bcc :+
    sta sfx_want
:   rts

play_sfx:
    lda sfx_want
    beq @r
    ldx #0
    stx sfx_want
    asl a
    tax
    lda sfx_tbl-1,x
    pha
    lda sfx_tbl-2,x
    pha
@r:
    rts

sfx_tbl:
    .word sfx_step-1, sfx_dig-1, sfx_push-1, sfx_thud-1, sfx_spring-1, sfx_item-1, sfx_dead-1

sfx_step:                   ; soft triangle tick
    lda #$06
    sta $4008
    lda #$C0
    sta $400A
    lda #$08
    sta $400B
    rts

sfx_dig:                    ; noise "chff"
    lda #$04
    sta $400C
    lda #$05
    sta $400E
    lda #$10
    sta $400F
    rts

sfx_push:                   ; lower scrape
    lda #$05
    sta $400C
    lda #$0A
    sta $400E
    lda #$10
    sta $400F
    rts

sfx_thud:                   ; something landed
    lda #$06
    sta $400C
    lda #$0D
    sta $400E
    lda #$18
    sta $400F
    rts

sfx_spring:                 ; pulse 1 "boing", falling
    lda #$85
    sta $4000
    lda #$93
    sta $4001
    lda #$40
    sta $4002
    lda #$21
    sta $4003
    rts

sfx_item:                   ; pulse 2 "ding", rising
    lda #$84
    sta $4004
    lda #$8A
    sta $4005
    lda #$50
    sta $4006
    lda #$10
    sta $4007
    rts

sfx_dead:                   ; low triangle + falling pulse + noise
    lda #$7F
    sta $4008
    lda #$40
    sta $400A
    lda #$0B
    sta $400B
    lda #$8C
    sta $4000
    lda #$83
    sta $4001
    lda #$C0
    sta $4002
    lda #$29
    sta $4003
    lda #$08
    sta $400C
    lda #$0C
    sta $400E
    lda #$20
    sta $400F
    rts

sfx_bump:                   ; low "bonk"
    lda #$83
    sta $4000
    lda #$08
    sta $4001
    lda #$00
    sta $4002
    lda #$0B
    sta $4003
    rts

; ---------------------------------------------------------------- sprites

; The diver: 4 sprites. Title: in the tunnel; play: at its cell.
update_sprites:
    lda state
    bne @game
    lda #TITLE_DIVER_X
    sta tmp0
    lda #TITLE_DIVER_Y-1
    sta tmp1
    lda #0
    sta face
    lda ticks
    and #$30
    cmp #$30
    bne :+
    lda #SPR_DIG
    jmp @put
:   lda #SPR_STAND
    jmp @put
@game:
    lda dv_x
    asl a
    asl a
    asl a
    asl a
    sta tmp0
    lda dv_k
    asl a
    asl a
    asl a
    asl a
    sec
    sbc #1
    sta tmp1
    lda state
    cmp #ST_OVER
    bne :+
    lda over_t              ; hidden once the game-over panel is up
    cmp #OVER_PANEL
    bcc @flat
    lda #$F0
    sta tmp1
@flat:
    lda #SPR_FLAT
    bne @put
:   lda pose_t
    beq :+
    dec pose_t
    lda #SPR_DIG
    bne @put
:   lda #SPR_STAND
@put:
    sta tmp2
    ; sprite i (0-3): y = tmp1 + 8 * (i >> 1), x = tmp0 + 8 * (i & 1);
    ; flipped, each takes the tile of the other column
    ldx #0
    ldy #0
@s:
    sty tmp3
    lda tmp1
    cpy #2
    bcc :+
    clc
    adc #8
:   sta OAM,x
    tya
    ldy face
    beq :+
    eor #1
:   clc
    adc tmp2
    sta OAM+1,x
    lda face
    sta OAM+2,x
    lda tmp3
    and #1
    beq :+
    lda #8
:   clc
    adc tmp0
    sta OAM+3,x
    inx
    inx
    inx
    inx
    ldy tmp3
    iny
    cpy #4
    bne @s
    rts

; ---------------------------------------------------------------- title

enter_title:
    jsr rendering_off
    lda #CTRL
    sta ppuctrl_s
    sta PPUCTRL
    lda #0
    sta scroll_y
    lda #<title_nt
    sta ptr
    lda #>title_nt
    sta ptr+1
    jsr copy_screen
    jsr load_palette
    lda #ST_TITLE
    sta state
    jmp rendering_on

st_title:
    lda ticks               ; blink PRESS START
    and #$1F
    bne @noblink
    lda ticks
    and #$20
    beq :+
    lda #<s_press_off
    ldx #>s_press_off
    bne :++
:   lda #<s_press
    ldx #>s_press
:   sta ptr
    stx ptr+1
    jsr vb_str
@noblink:
    lda pad_new
    and #(BTN_START | BTN_A)
    beq @done
    jmp start_game
@done:
    rts

; ---------------------------------------------------------------- game

start_game:
    ; seed from the moment Start was pressed (deterministic: a frame count)
    lda rng
    eor ticks
    sta rng
    lda rng+1
    eor ticks+1
    sta rng+1
    ora rng
    bne :+
    inc rng
:   lda #$60
    ldx #$00
    jsr beep
    jsr rendering_off
    lda #CTRL
    sta ppuctrl_s
    sta PPUCTRL
    lda #0
    ldx #(dig - cam)        ; clear cam .. the end of the game's variables
@clr:
    sta cam,x
    dex
    bpl @clr
    ldx #127
@ca:
    sta sattr,x
    dex
    bpl @ca
    lda #START_X
    sta dv_x
    lda #START_K
    sta dv_k
    lda #0                  ; world rows 0-15
    sta gen
    sta gen+1
@gen:
    jsr gen_row
    inc gen
    lda gen
    cmp #16
    bne @gen
    lda #1                  ; draw the couch straight to VRAM
    sta tmp5
@draw:
    lda tmp5
    jsr queue_row
    jsr flush_vbuf
    inc tmp5
    lda tmp5
    cmp #15
    bne @draw
    jsr hud_build
    jsr queue_hud
    jsr flush_vbuf
    jsr set_scroll
    lda #ST_PLAY
    sta state
    jmp rendering_on

; scroll_y and the nametable bit from cam_ring.
set_scroll:
    lda cam_ring
    ldx #CTRL
    cmp #15
    bcc :+
    sbc #15
    ldx #(CTRL | 2)
:   asl a
    asl a
    asl a
    asl a
    sta scroll_y
    stx ppuctrl_s
    rts

; Generate world row gen (16-bit).
gen_row:
    lda gen
    jsr row_ptr
    ldy #0
    lda #C_ARM_L
    sta (ptr),y
    ldy #15
    lda #C_ARM_R
    sta (ptr),y
    lda gen+1
    bne @deep
    lda gen
    cmp #2
    bcs @deep
    tax                     ; row 0 (behind the HUD) is empty, row 1 is the seat
    lda row01,x
    ldy #14
@r01:
    sta (ptr),y
    dey
    bne @r01
    rts
@deep:
    lda gen+1               ; level = min(row / 32, 7); rows 2-5 are safe
    bne @l7
    lda gen
    cmp #6
    lda #0
    rol a
    eor #1
    sta safe
    lda gen
    lsr a
    lsr a
    lsr a
    lsr a
    lsr a
    cmp #8
    bcc :+
@l7:
    lda #7
:   sta level
    lda gen+1
    beq :+
    lda #0
    sta safe
:   ldy #1
@cell:
    ldx level
    jsr rand
    cmp th_gap,x
    bcs :+
    lda #C_EMPTY
    jmp @put
:   cmp th_spring,x
    bcs :+
    lda #C_SPRING
    jmp @put
:   cmp th_loose,x
    bcs @notloose
    lda safe
    bne @stuff
    jsr rand
    and #3
    tax
    lda loose_tbl,x
    jmp @put
@notloose:
    cmp th_bunny,x
    bcs @notbunny
    lda safe
    bne @stuff
    lda #C_BUNNY
    sta (ptr),y
    cpy #14
    bcs @next
    iny
    lda #C_EMPTY            ; a little pocket next to it
    jmp @put
@notbunny:
    cmp th_item,x
    bcs @stuff
    jsr rand
    cmp #154
    bcs :+
    lda #C_COIN
    bne @put
:   cmp #230
    bcs :+
    lda #C_POPCORN
    bne @put
:   lda #C_REMOTE
    bne @put
@stuff:
    jsr rand
    and #7
    bne :+
    lda #C_TUFT
    bne @put
:   lda #C_STUFF
@put:
    sta (ptr),y
@next:
    iny
    cpy #15
    bne @cell
    lda gen+1               ; the diver's starting cell
    bne @done
    lda gen
    cmp #START_K
    bne @done
    ldy #START_X
    lda #C_EMPTY
    sta (ptr),y
@done:
    rts

st_play:
    lda cool
    beq :+
    dec cool
:   jsr read_turn_input
    jsr pipeline
    bcs @r
    lda latch
    beq @r
    lda cool
    bne @r
    lda latch
    jsr pick_dir
    ldx #0
    stx latch
    ldx #TURN_GAP
    stx cool
    jmp do_turn
@r:
    rts

; New presses latch at once; a held direction repeats slowly (see the top).
read_turn_input:
    lda pad_new
    and #$0F
    beq @nonew
    sta latch
    lda #REPEAT_DELAY
    sta rep
    rts
@nonew:
    lda pad
    and #$0F
    bne @held
    sta rep
    rts
@held:
    ldx rep
    bne :+
    ldx #REPEAT_DELAY+1     ; held since before play began: start counting
:   dex
    stx rep
    bne @r
    sta latch
    lda #REPEAT_RATE
    sta rep
@r:
    rts

; A = direction buttons -> A = direction (0 up, 1 right, 2 down, 3 left).
pick_dir:
    tax
    and #BTN_DOWN
    beq :+
    lda #2
    rts
:   txa
    and #BTN_LEFT
    beq :+
    lda #3
    rts
:   txa
    and #BTN_RIGHT
    beq :+
    lda #1
    rts
:   lda #0
    rts

; One VRAM job per frame: cells, then the HUD, then a scroll step.
; Carry set if the game is still busy drawing (no turn this frame).
pipeline:
    lda dq_head
    cmp dq_tail
    beq @nodq
    jsr flush_cells
    sec
    rts
@nodq:
    lda hud_dirty
    beq @nohud
    lda #0
    sta hud_dirty
    jsr hud_build
    jsr queue_hud_text
    sec
    rts
@nohud:
    lda job
    beq @idle
    cmp #1
    bne @switch
    lda #2
    sta job
    lda #15                 ; the row that comes into view, still below the screen
    jsr queue_row
    sec
    rts
@switch:
    lda #0
    sta job
    jsr scroll_step
    sec
    rts
@idle:
    clc
    rts

; The view moves down one cell: the HUD goes into the new top row.
scroll_step:
    inc cam
    bne :+
    inc cam+1
:   ldx cam_ring
    inx
    cpx #30
    bne :+
    ldx #0
:   stx cam_ring
    dec dv_k
    lda cam
    clc
    adc #15
    sta gen
    lda cam+1
    adc #0
    sta gen+1
    jsr gen_row
    jsr hud_build
    jsr queue_hud
    jmp set_scroll

; Play one turn in direction A.
do_turn:
    sta tdir
    tax
    lda dv_x
    clc
    adc dir_dx,x
    sta nx
    lda dv_k
    clc
    adc dir_dy,x
    sta nk
    bne :+
    jmp bump                ; row 0 is the HUD: the diver can't climb out of the view
:   jsr row_ptr_k
    ldy nx
    lda (ptr),y
    and #$0F
    sta cur_t
    tax
    lda cell_kind,x
    bne :+
    jmp @move
:   cmp #1
    bne :+
    jmp @dig
:   cmp #2
    beq @spring
    cmp #3
    beq @item
    cmp #4
    bne :+
    jmp @push
:   jmp bump
@spring:
    lda #C_BENT
    sta (ptr),y
    lda nk
    ldx nx
    jsr mark
    lda #SFX_SPRING
    jsr want_sfx
    jsr set_face
    jmp world_turn
@item:
    lda cur_t
    sec
    sbc #C_COIN
    tax
    lda n_coin,x
    cmp #99
    bcs :+
    inc n_coin,x
:   lda score
    clc
    adc item_pts,x
    sta score
    lda score+1
    adc #0
    sta score+1
    bcc :+
    lda #$FF                ; 65535 is plenty
    sta score
    sta score+1
:   lda #SFX_ITEM
    jsr want_sfx
    jmp @clear
@push:
    lda tdir
    and #1
    bne :+
    jmp bump                ; only sideways
:   ldx tdir
    lda nx
    clc
    adc dir_dx,x
    sta tmp5
    tay
    lda (ptr),y
    and #$0F
    beq :+
    jmp bump                ; nothing to push it into
:   lda cur_t
    sta (ptr),y
    lda nk
    ldx tmp5
    jsr mark
    lda #SFX_PUSH
    jsr want_sfx
    jmp @clear
@dig:
    lda #SFX_DIG
    jsr want_sfx
@clear:
    lda #C_EMPTY
    ldy nx
    sta (ptr),y
    lda nk
    ldx nx
    jsr mark
@move:
    lda #SFX_STEP
    jsr want_sfx
    lda nx
    sta dv_x
    lda nk
    sta dv_k
    jsr set_face
    ; fall through

; After the diver's action: things fall, then bunnies step.
world_turn:
    jsr do_falls
    lda state
    cmp #ST_OVER
    beq :+
    jsr do_bunnies
:   jsr clear_moved
    ; depth = deepest (cam + dv_k - START_K) so far, up to 9999
    lda cam
    clc
    adc dv_k
    sta tmp0
    lda cam+1
    adc #0
    sta tmp1
    lda tmp0
    sec
    sbc #START_K
    sta tmp0
    lda tmp1
    sbc #0
    sta tmp1
    bcc @nod                ; above the start
    cmp depth+1
    bcc @nod
    bne @deeper
    lda tmp0
    cmp depth
    bcc @nod
    beq @nod
@deeper:
    lda tmp1
    cmp #>10000
    bcc :+
    bne @nod
    lda tmp0
    cmp #<10000
    bcs @nod
:   lda tmp0
    sta depth
    lda tmp1
    sta depth+1
@nod:
    lda #1
    sta hud_dirty
    jsr play_sfx
    lda state
    cmp #ST_PLAY
    bne @r
    lda dv_k
    cmp #SCROLL_AT+1
    bcc @r
    lda #1
    sta job
@r:
    rts

bump:
    jmp sfx_bump

set_face:
    lda #6
    sta pose_t
    lda tdir
    cmp #1
    bne :+
    lda #0
    sta face
    rts
:   cmp #3
    bne :+
    lda #$40
    sta face
:   rts

; Loose things, bottom row first: with nothing under them they fall one
; cell (and are "falling"); a falling thing that meets the diver squashes.
do_falls:
    lda #14
    sta sk
@row:
    lda sk
    jsr row_ptr_k
    lda sk
    clc
    adc #1
    jsr row_ptr2_k
    ldy #1
@cell:
    lda (ptr),y
    tax
    and #$0F
    cmp #C_KEYS
    bcc @next
    cmp #C_MUG+1
    bcs @next
    sta cur_t
    txa
    bmi @next               ; already moved this turn
    lda sk
    clc
    adc #1
    cmp dv_k
    bne @free
    cpy dv_x
    bne @free
    txa
    and #FALLING
    beq @next               ; resting on the diver's helmet: fine, for now
    lda cur_t               ; it lands on the diver
    sta (ptr2),y
    lda #C_EMPTY
    sta (ptr),y
    tya
    tax
    lda sk
    jsr mark
    lda sk
    clc
    adc #1
    jsr mark
    lda cur_t
    jmp die
@free:
    lda (ptr2),y
    and #$0F
    bne @land
    lda cur_t
    ora #(FALLING | MOVED)
    sta (ptr2),y
    lda #C_EMPTY
    sta (ptr),y
    tya
    tax
    lda sk
    jsr mark
    lda sk
    clc
    adc #1
    jsr mark
    jmp @next
@land:
    txa
    and #FALLING
    beq @next
    lda cur_t               ; landed
    sta (ptr),y
    lda #SFX_THUD
    jsr want_sfx
@next:
    iny
    cpy #15
    beq :+
    jmp @cell
:   dec sk
    beq :+
    jmp @row
:   rts

; A = what got the diver.
die:
    sta dead_why
    lda #ST_OVER
    sta state
    lda #0
    sta over_t
    sta job
    lda #SFX_DEAD
    jmp want_sfx

; Dust bunnies, top row first: one step toward the diver through gaps.
do_bunnies:
    lda #1
    sta sk
@row:
    lda sk
    jsr row_ptr_k
    ldy #1
@cell:
    lda (ptr),y
    cmp #C_BUNNY            ; (a moved bunny has the MOVED flag)
    bne @next
    sty sx
    jsr bunny_step
    lda state
    cmp #ST_OVER
    beq @r
    lda sk
    jsr row_ptr_k
    ldy sx
@next:
    iny
    cpy #15
    bne @cell
    inc sk
    lda sk
    cmp #15
    bne @row
@r:
    rts

; The bunny at (sk, sx): along the longer distance first, else the other.
bunny_step:
    lda dv_x
    sec
    sbc sx
    sta bdx
    lda dv_k
    sec
    sbc sk
    sta bdy
    lda bdx
    bpl :+
    eor #$FF
    clc
    adc #1
:   sta tmp0                ; |dx|
    lda bdy
    bpl :+
    eor #$FF
    clc
    adc #1
:   cmp tmp0                ; |dy| >= |dx|: vertical first
    bcc @hfirst
    jsr try_v
    bcs @r
    jmp try_h
@hfirst:
    jsr try_h
    bcs @r
    jmp try_v
@r:
    rts

try_v:
    lda bdy
    beq no_step
    lda sx
    sta nx
    lda sk
    ldx bdy
    bmi :+
    clc
    adc #2
:   sec
    sbc #1
    sta nk
    jmp try_to

try_h:
    lda bdx
    beq no_step
    lda sk
    sta nk
    lda sx
    ldx bdx
    bmi :+
    clc
    adc #2
:   sec
    sbc #1
    sta nx
    jmp try_to

no_step:
    clc
    rts

; Bunny from (sk, sx) to (nk, nx) if that's a gap; carry set if it moved.
try_to:
    lda nk
    jsr row_ptr2_k
    lda nk
    cmp dv_k
    bne :+
    lda nx
    cmp dv_x
    beq @caught
:   ldy nx
    lda (ptr2),y
    and #$0F
    beq @go
    clc
    rts
@caught:
    jsr @go
    lda #C_BUNNY
    jsr die
    sec
    rts
@go:
    ldy nx
    lda #(C_BUNNY | MOVED)
    sta (ptr2),y
    lda sk
    jsr row_ptr_k
    ldy sx
    lda #C_EMPTY
    sta (ptr),y
    lda nk
    ldx nx
    jsr mark
    lda sk
    ldx sx
    jsr mark
    sec
    rts

; Clear the MOVED flags (rows 1-15).
clear_moved:
    lda #1
    sta sk
@row:
    lda sk
    jsr row_ptr_k
    ldy #14
@c:
    lda (ptr),y
    and #<~MOVED
    sta (ptr),y
    dey
    bne @c
    inc sk
    lda sk
    cmp #16
    bne @row
    rts

; ---------------------------------------------------------------- game over

st_over:
    jsr pipeline            ; finish drawing the last turn first
    bcs @r
    lda over_t
    cmp #$FF
    beq :+
    inc over_t
:   lda over_t
    cmp #OVER_PANEL
    bcc @r
    cmp #OVER_PANEL+6
    bcs @again
    sec                     ; two panel lines a frame
    sbc #OVER_PANEL
    asl a
    sta tmp5
    jsr panel_row
    lda tmp5
    cmp #10
    beq @r
    inc tmp5
    jmp panel_row
@again:
    cmp #OVER_AGAIN
    bcc @r
    bne @poll
    lda #9
    sta tmp5
    jmp panel_row
@poll:
    lda pad_new
    and #(BTN_A | BTN_START)
    beq :+
    jmp start_game
:   lda pad_new
    and #BTN_SELECT
    beq @r
    jmp enter_title
@r:
    rts

; Panel line tmp5 (0-10) onto screen tile row 9 + tmp5.
panel_row:
    lda tmp5
    jsr build_line
    lda tmp5
    clc
    adc #9
    pha
    lsr a
    sta sk
    jsr ring_of_k
    ldy vbuf_len
    lda ring_hi,x
    sta VBUF,y
    pla
    and #1
    beq :+
    lda #32
:   clc
    adc ring_lo,x
    sta VBUF+1,y
    lda #32
    sta VBUF+2,y
    iny
    iny
    iny
    ldx #0
@l:
    lda linebuf,x
    sta VBUF,y
    iny
    inx
    cpx #32
    bne @l
    lda #$FF
    sta VBUF,y
    sty vbuf_len
    rts

; linebuf = panel line A (0-10), numbers filled in.
build_line:
    pha
    asl a
    tax
    lda panel_tbl,x
    sta ptr
    lda panel_tbl+1,x
    sta ptr+1
    pla
    cmp #3
    bne :+
    lda dead_why            ; the reason line
    sec
    sbc #C_KEYS
    asl a
    tax
    lda why_tbl,x
    sta ptr
    lda why_tbl+1,x
    sta ptr+1
    jmp @copy
:   cmp #9
    bne @copy
    lda over_t
    cmp #OVER_AGAIN
    bcc @copy               ; blank until A may restart
    lda #<l_again
    sta ptr
    lda #>l_again
    sta ptr+1
@copy:
    ldy #31
@c:
    lda (ptr),y
    sta linebuf,y
    dey
    bpl @c
    lda ptr                 ; numbers
    cmp #<l_depth
    bne @tally
    lda ptr+1
    cmp #>l_depth
    bne @tally
    lda depth
    sta tmp2
    lda depth+1
    sta tmp3
    jsr to_dig
    ldx #3
:   lda dig+1,x
    sta linebuf+13,x
    dex
    bpl :-
    lda score
    sta tmp2
    lda score+1
    sta tmp3
    jsr to_dig
    ldx #4
:   lda dig,x
    sta linebuf+25,x
    dex
    bpl :-
    rts
@tally:
    lda ptr
    cmp #<l_tally
    bne @r
    lda ptr+1
    cmp #>l_tally
    bne @r
    lda n_coin
    jsr two_dig
    sta linebuf+7
    lda tmp0
    sta linebuf+6
    lda n_pop
    jsr two_dig
    sta linebuf+19
    lda tmp0
    sta linebuf+18
    lda n_remote
    jsr two_dig
    sta linebuf+30
    lda tmp0
    sta linebuf+29
@r:
    rts

; ---------------------------------------------------------------- data

.segment "RODATA"

palette:
    .byte $0F, $06, $16, $30    ; 0 couch fabric (dark red, red), text white
    .byte $0F, $17, $28, $30    ; 1 gold: coins, popcorn, keys
    .byte $0F, $00, $10, $30    ; 2 grey: springs, remote, phone, dust bunnies
    .byte $0F, $02, $22, $30    ; 3 blue: the mug
    .byte $0F, $1A, $28, $2C    ; sprites 0: the diver (suit, helmet, visor)
    .byte $0F, $16, $27, $30
    .byte $0F, $1A, $28, $2C
    .byte $0F, $1A, $28, $2C

pow_lo:     .byte <10000, <1000, <100, <10
pow_hi:     .byte >10000, >1000, >100, >10
dir_dx:     .byte 0, 1, 0, <-1
dir_dy:     .byte <-1, 0, 1, 0
row01:      .byte C_EMPTY, C_SURFACE
loose_tbl:  .byte C_KEYS, C_PHONE, C_MUG, C_KEYS
item_pts:   .byte 10, 5, 50         ; coin, popcorn, remote
qclear:     .byte $FC, $F3, $CF, $3F
palq:       .byte $00, $00, $00, $00, $01, $04, $10, $40
            .byte $02, $08, $20, $80, $03, $0C, $30, $C0
; what moving into each cell type does: 0 walk, 1 dig, 2 bend a spring,
; 3 pick up, 4 push (sideways), 5 blocked
cell_kind:  .byte 0, 1, 1, 2, 1, 3, 3, 3, 4, 4, 4, 5, 5, 5, 1
; generation, per depth level (32 rows each): cumulative thresholds out of
; 256 for gap, spring, loose thing, bunny, buried item; the rest is fabric
th_gap:     .byte 14, 15, 16, 17, 18, 19, 20, 20
th_spring:  .byte 24, 28, 32, 36, 40, 44, 48, 48
th_loose:   .byte 34, 40, 46, 52, 58, 64, 70, 72
th_bunny:   .byte 37, 44, 51, 58, 65, 72, 79, 82
th_item:    .byte 53, 61, 69, 76, 84, 91, 99, 102

; VRAM ring: row R of 30 = nametable R / 15, cell row R mod 15
ring_hi:
.repeat 30, R
    .byte >($2000 + (R / 15) * $800 + (R .mod 15) * 64)
.endrepeat
ring_lo:
.repeat 30, R
    .byte <($2000 + (R / 15) * $800 + (R .mod 15) * 64)
.endrepeat
ring_ahi:
.repeat 30, R
    .byte $23 + (R / 15) * 8
.endrepeat
ring_alo:
.repeat 30, R
    .byte $C0 + ((R .mod 15) / 2) * 8
.endrepeat
ring_sidx:
.repeat 30, R
    .byte (R / 15) * 64 + ((R .mod 15) / 2) * 8
.endrepeat
ring_q2:
.repeat 30, R
    .byte ((R .mod 15) & 1) * 2
.endrepeat

; The web player (like a TV) hides the top 8 lines, so everything is on the
; HUD row's second line: the depth and what was found (the score is on the
; game-over panel).
hud_tpl:
    .byte "                                "
    .byte " DEPTH 0000   ", ICON_COIN, " 00  ", ICON_POP, " 00  ", ICON_REMOTE, " 00  "
hud_pal:    .byte 0, 0, 0, 0, 0, 0, 0, 1, 0, 0, 1, 0, 0, 2, 0, 0

.assert * - hud_tpl = 64 + 16, error, "HUD template must be 2 x 32"

; A 32-wide line with the text centred.
.macro CLINE text
    .res (32 - .strlen(text)) / 2, ' '
    .byte text
    .res 32 - .strlen(text) - (32 - .strlen(text)) / 2, ' '
.endmacro

l_blank:    CLINE ""
l_over:     CLINE "GAME OVER"
l_depth:    .byte "       DEPTH 0000  SCORE 00000  "
l_tally:    .byte "COINS 00  POPCORN 00  REMOTE 00 "
l_again:    CLINE "A: DIVE AGAIN"
l_keys:     CLINE "SQUASHED BY THE KEYS"
l_phone:    CLINE "SQUASHED BY A PHONE"
l_mug:      CLINE "SQUASHED BY A MUG"
l_bunny:    CLINE "CAUGHT BY A DUST BUNNY"
panel_tbl:  .word l_blank, l_over, l_blank, l_blank, l_blank, l_depth, l_blank, l_tally, l_blank, l_blank, l_blank
why_tbl:    .word l_keys, l_phone, l_mug, l_bunny

s_press:     STR 24, 10, "PRESS START"
s_press_off: STR 24, 10, "           "

.include "gfx.s"
.include "chr.s"
