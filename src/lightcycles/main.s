; LIGHTCYCLES - Couch Plays demo cart (NROM). MIT licence, computermouth.
;
; Tron-style light cycles for 2-4 players (players 3/4 need a Four Score).
; On the title screen each player presses Start to join; with two or more
; joined, Start again (or a 3 second countdown after the last join) begins.
; D-pad steers, A boosts briefly. First to 5 round wins takes the match.
; Fully deterministic: RAM is cleared at reset and the game reads only the
; controllers and its own frame counters.

MIRRORING = 0
.include "common.s"

GRID      = $0300           ; 32x30 occupancy map: 0 free, 1-4 rider, $FF wall
GRID_W    = 32
WALL      = $FF
HEAD      = $13             ; directional heads $13-$16, by p_dir (lc_chr.s)
GHOST     = $17             ; countdown chevrons $17-$1A, one cell ahead
INT_X0    = 2               ; arena interior, in cells
INT_X1    = 29
INT_Y0    = 6
INT_Y1    = 25

ST_TITLE  = 0
ST_COUNT  = 1
ST_PLAY   = 2
ST_OVER   = 3
ST_MATCH  = 4

STEP_AT   = 20              ; accumulator threshold for one cell step
SPD_NORM  = 4               ; -> one cell per 5 frames
SPD_BOOST = 7               ; -> 1.75x normal speed
BOOST_LEN = 22
BOOST_CD  = 180
WIN_SCORE = 5
AUTO_START = 180            ; frames after the last join
NOBODY    = $FF

.segment "ZEROPAGE"
state:      .res 1
timer:      .res 1
joined:     .res 1          ; bit n = player n+1 joined
njoined:    .res 1
auto_t:     .res 1
last_secs:  .res 1
cur:        .res 1
winner:     .res 1
alive_cnt:  .res 1
p_x:        .res 4
p_y:        .res 4
p_dir:      .res 4          ; 0 up, 1 right, 2 down, 3 left
p_want:     .res 4          ; queued turns ($FF = none)
p_want2:    .res 4
p_alive:    .res 4
p_acc:      .res 4
p_boost:    .res 4
p_cool:     .res 4
p_step:     .res 4          ; 1 = moves this frame
p_die:      .res 4          ; 1 = crashes this frame
p_nx:       .res 4
p_ny:       .res 4
score:      .res 4
round_no:   .res 1          ; rounds played this match (spawn seed)
seed:       .res 1          ; LFSR state for spawn layouts
rank:       .res 1
sp_x:       .res 4          ; spawn slots 0-3 (4-fold rotation about the centre)
sp_y:       .res 4
sp_d:       .res 4

LOGO_TILE = $A0
LOGO_W    = 20
LOGO_COL  = 6

.segment "CODE"

main:
    jsr enter_title
@loop:
    jsr read_pads
    jsr dispatch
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
    .word st_title-1, st_count-1, st_play-1, st_over-1, st_match-1

; Z clear if any player pressed Start this frame.
any_start:
    lda pad_new
    ora pad_new+1
    ora pad_new+2
    ora pad_new+3
    and #BTN_START
    rts

hide_sprites:
    lda #$FF
    ldx #0
@h:
    sta OAM,x
    inx
    bne @h
    rts

; ---------------------------------------------------------------- title

enter_title:
    jsr rendering_off
    jsr hide_sprites
    lda #0
    jsr clear_nametable
    lda #<title_strs
    sta ptr
    lda #>title_strs
    sta ptr+1
    jsr draw_strs
    ; light-trail bars above and below the logo
    lda #$20
    sta PPUADDR
    lda #$84                ; row 4, col 4
    sta PPUADDR
    lda #$01
    ldx #24
@l1:
    sta PPUDATA
    dex
    bne @l1
    lda #$21
    sta PPUADDR
    lda #$24                ; row 9, col 4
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
    lda #0
    sta joined
    sta njoined
    sta auto_t
    sta timer
    lda #$FF
    sta last_secs
    lda #ST_TITLE
    sta state
    jsr result_reset        ; same frame the title state returns
    ; empty join slots go out with the first frame
    ldx #0
@slots:
    jsr slot_vb
    inx
    cpx #4
    bne @slots
    jmp rendering_on

; Queue join slot X (2x2 tiles on rows 16-17): solid colour if joined,
; outline if not. Preserves X.
slot_vb:
    stx cur
    ldy col_idx,x
    lda joined
    and bit_of,x
    beq @empty
    tya                     ; solid trail tile = colour index
    sta tmp0
    sta tmp1
    sta tmp2
    sta tmp3
    jmp @put
@empty:
    lda outline_of-1,y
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
    ldx #0
@pl:
    lda pad_new,x
    and #BTN_START
    beq @next
    lda joined
    and bit_of,x
    beq @join
    lda njoined             ; already in: Start again begins (2+ players)
    cmp #2
    bcc @next
    jmp start_match
@join:
    lda joined
    ora bit_of,x
    sta joined
    inc njoined
    jsr slot_vb
    lda #AUTO_START
    sta auto_t
    stx cur
    lda join_pitch,x
    ldx #$00
    jsr beep
    ldx cur
@next:
    inx
    cpx #4
    bne @pl
    ; auto start countdown once two or more have joined
    lda njoined
    cmp #2
    bcc @done
    dec auto_t
    bne :+
    jmp start_match
:   ldx auto_t              ; secs = ceil(auto_t / 60)
    dex
    txa
    ldy #1
@div:
    cmp #60
    bcc @got
    sbc #60
    iny
    bne @div
@got:
    cpy last_secs
    beq @done
    sty last_secs
    lda #<status_go
    sta ptr
    lda #>status_go
    sta ptr+1
    jsr vb_str
    ldx vbuf_len            ; patch the digit (offset 11 of 24)
    lda last_secs
    ora #'0'
    sta VBUF - 24 + 11,x
@done:
    rts

start_match:
    lda #0
    sta round_no
    sta score
    sta score+1
    sta score+2
    sta score+3
    jsr result_reset
    jmp enter_round

; ---------------------------------------------------------------- round

enter_round:
    jsr make_spawns         ; before rendering_off: seeded from the frame counter at round start
    inc round_no
    jsr rendering_off
    jsr hide_sprites
    lda #0
    jsr clear_nametable
    ; arena border, rows 4-27
    lda #$20
    sta PPUADDR
    lda #$80
    sta PPUADDR
    lda #<row_top_outer
    ldx #>row_top_outer
    jsr row_at
    lda #<row_top_inner
    ldx #>row_top_inner
    jsr row_at
    lda #(INT_Y1 - INT_Y0 + 1)
    sta tmp4
@mid:
    lda #<row_middle
    ldx #>row_middle
    jsr row_at
    dec tmp4
    bne @mid
    lda #<row_bot_inner
    ldx #>row_bot_inner
    jsr row_at
    lda #<row_bot_outer
    ldx #>row_bot_outer
    jsr row_at

    ; occupancy grid: walls everywhere, interior free
    lda #WALL
    ldx #0
@g:
    sta GRID,x
    sta GRID+$100,x
    sta GRID+$200,x
    sta GRID+$300,x
    inx
    bne @g
    lda #<(GRID + INT_Y0 * 32 + INT_X0)
    sta ptr
    lda #>(GRID + INT_Y0 * 32 + INT_X0)
    sta ptr+1
    ldx #(INT_Y1 - INT_Y0 + 1)
@grow:
    lda #0
    ldy #(INT_X1 - INT_X0)
@gcol:
    sta (ptr),y
    dey
    bpl @gcol
    lda ptr
    clc
    adc #GRID_W
    sta ptr
    bcc :+
    inc ptr+1
:   dex
    bne @grow

    lda #<attr_arena
    sta ptr
    lda #>attr_arena
    sta ptr+1
    jsr load_attrs

    ; riders for joined players only
    lda #0
    sta rank
    ldx #0
@pinit:
    lda #0
    sta p_alive,x
    sta p_acc,x
    sta p_boost,x
    sta p_cool,x
    sta p_step,x
    sta p_die,x
    lda #$FF
    sta p_want,x
    sta p_want2,x
    lda joined
    and bit_of,x
    beq @pnext
    ; spawn slot: 2 players take opposite slots (point symmetry), 3-4 take
    ; consecutive quarter turns
    lda rank
    ldy njoined
    cpy #2
    bne :+
    asl a
:   tay
    lda sp_x,y
    sta p_x,x
    lda sp_y,y
    sta p_y,x
    lda sp_d,y
    sta p_dir,x
    inc rank
    lda #1
    sta p_alive,x
    stx cur
    jsr cell_ptrs
    ldx cur
    txa
    clc
    adc #1                  ; grid id = player + 1
    ldy #0
    sta (ptr),y
    lda vaddr+1
    sta PPUADDR
    lda vaddr
    sta PPUADDR
    lda col_idx,x           ; trail tile = colour index
    sta PPUDATA
    cpx #3
    bne :+
    lda #1                  ; player 4's start block uses palette 1
    jsr block_set
:   ldx cur
@pnext:
    inx
    cpx #4
    bne @pinit

    jsr write_attrs
    jsr draw_scores_direct
    lda #ST_COUNT           ; before update_heads: the countdown chevrons need it
    sta state
    jsr update_heads
    lda #0
    sta timer
    jmp rendering_on

; Draw one row from the template at A/X (lo/hi).
row_at:
    sta ptr
    stx ptr+1
    jmp draw_row

; ptr = &GRID[p_y[cur]][p_x[cur]], vaddr = $2000 + same offset,
; tmp2/tmp3 = x/y.
cell_ptrs:
    ldx cur
    lda p_y,x
    sta tmp3
    lda p_x,x
    sta tmp2
; same, from tmp2 = x, tmp3 = y
cell_ptrs_xy:
    lda tmp3
    lsr a
    lsr a
    lsr a
    sta tmp0
    clc
    adc #>GRID
    sta ptr+1
    lda tmp0
    clc
    adc #$20
    sta vaddr+1
    lda tmp3
    asl a
    asl a
    asl a
    asl a
    asl a
    ora tmp2
    sta ptr
    sta vaddr
    rts

; Attribute position of cell tmp2/tmp3: X = byte index, tmp4 = bit shift.
attr_pos:
    lda tmp3
    and #$1C
    asl a
    sta tmp4
    lda tmp2
    lsr a
    lsr a
    ora tmp4
    tax
    lda tmp3
    and #2
    asl a
    sta tmp4
    lda tmp2
    and #2
    ora tmp4
    sta tmp4
    rts

; A = palette of the 16x16 block holding cell tmp2/tmp3 (X = attr index).
block_get:
    jsr attr_pos
    lda ATTR,x
    ldy tmp4
    beq @d
@s:
    lsr a
    dey
    bne @s
@d:
    and #3
    rts

; Set the palette (A) of the block holding cell tmp2/tmp3 in ATTR.
; Returns X = attr index (for vb_attr).
block_set:
    sta tmp5
    jsr attr_pos
    lda #3
    ldy tmp4
    beq :++
:   asl a
    asl tmp5
    dey
    bne :-
:   eor #$FF
    and ATTR,x
    ora tmp5
    sta ATTR,x
    rts

; Players 3 and 4 share colour index 3; palette 0 shows it green, palette 1
; pink. A block takes the palette of whichever of them enters it first.
; In: cur = player (2 or 3) that just moved to tmp2/tmp3.
claim_block:
    lda cur
    sec
    sbc #2
    sta tmp1                ; wanted palette
    jsr block_get
    cmp tmp1
    beq @done
    ; does the other one (id 4 for P3, id 3 for P4) already own a cell here?
    lda tmp2
    pha
    lda tmp3
    pha
    and #$FE
    sta tmp3
    lda tmp2
    and #$FE
    sta tmp2
    jsr cell_ptrs_xy
    lda cur
    eor #1
    clc
    adc #1                  ; other rider's grid id
    ldy #0
    cmp (ptr),y
    beq @taken
    iny
    cmp (ptr),y
    beq @taken
    ldy #32
    cmp (ptr),y
    beq @taken
    iny
    cmp (ptr),y
    beq @taken
    pla
    sta tmp3
    pla
    sta tmp2
    lda tmp1
    jsr block_set
    jmp vb_attr
@taken:
    pla
    sta tmp3
    pla
    sta tmp2
@done:
    rts

; HUD on row 2: [swatch][digit] per joined player.
draw_scores_direct:
    ldx #0
@s:
    lda joined
    and bit_of,x
    beq @next
    lda #$20
    sta PPUADDR
    lda hud_col,x
    clc
    adc #$40
    sta PPUADDR
    lda col_idx,x
    clc
    adc #$0F                ; swatch tiles $10-$12
    sta PPUDATA
    lda score,x
    ora #'0'
    sta PPUDATA
    lda #PIP                ; boost ready
    sta PPUDATA
@next:
    inx
    cpx #4
    bne @s
    rts

; Queue a score digit update for player X (preserves X).
vb_score:
    stx cur
    lda hud_col,x
    clc
    adc #$41
    sta vaddr
    lda #$20
    sta vaddr+1
    lda score,x
    ora #'0'
    jsr vb_put1
    ldx cur
    rts

; Queue the boost-ready pip (tile A) for player X, right of the score
; digit (preserves X).
PIP = $08
vb_pip:
    stx cur
    pha
    lda hud_col,x
    clc
    adc #$42
    sta vaddr
    lda #$20
    sta vaddr+1
    pla
    jsr vb_put1
    ldx cur
    rts

; Boost start: a short rising chirp on pulse 2 (the countdown beeps on
; pulse 1, lower).
boost_sound:
    lda #$5F                ; duty 25%, constant volume 15
    sta $4004
    lda #$8B                ; sweep up, fast
    sta $4005
    lda #$90
    sta $4006
    lda #$48                ; length index 9 (8 frames), period hi 0
    sta $4007
    rts

; Spawn layout for this round, into slots sp_x/sp_y/sp_d 0-3. Random but
; always fair: slot n is slot 0 turned n quarter turns about the arena
; centre (15.5, 15.5), every rider faces the centre, 5.5-8.5 cells out
; horizontally and less vertically (so nobody starts head-on or next to a
; wall). Seeded from the frame counter and the round number, so every peer
; computes the same layout (and rollback replays it).
make_spawns:
    lda round_no
    asl a
    asl a
    asl a
    asl a
    eor frame
    eor #$5A
    bne :+
    lda #$A5
:   sta seed
    jsr rand
    jsr rand
    and #3
    clc
    adc #5
    sta tmp0                ; a: slot 0 at x = 15 - a (5.5 + (0..3) cells left of centre)
    lda #15
    sec
    sbc tmp0
    sta sp_x
    lda tmp0
    asl a
    sta tmp1                ; 2a: number of rows within |v| <= a - 0.5
    jsr rand
@mod:
    cmp tmp1
    bcc :+
    sbc tmp1
    jmp @mod
:   clc
    adc #16
    sec
    sbc tmp0
    sta sp_y                ; y in 16-a .. 15+a
    lda #1                  ; facing right, towards the centre
    sta sp_d
    jsr rand
    and #3
    tax                     ; k extra quarter turns for variety
    beq @fill
@spin:
    ldy #0
    jsr turn_slot           ; slot 0 <- slot 0 turned
    dex
    bne @spin
@fill:
    ldy #1
@f:
    jsr turn_slot           ; slot y <- slot y-1 turned
    iny
    cpy #4
    bne @f
    rts

; sp[y] = sp[y-1] (or sp[0] when y = 0) turned a quarter turn about
; (15.5, 15.5): x' = 31 - y, y' = x, dir' = dir + 1. Preserves X and Y.
turn_slot:
    sty tmp2
    tya
    beq :+
    dey
:   lda #31
    sec
    sbc sp_y,y
    sta tmp3
    lda sp_x,y
    sta tmp4
    lda sp_d,y
    clc
    adc #1
    and #3
    ldy tmp2
    sta sp_d,y
    lda tmp3
    sta sp_x,y
    lda tmp4
    sta sp_y,y
    rts

; 8-bit Galois LFSR (x^8 + x^4 + x^3 + x^2 + 1); A = new seed.
rand:
    lda seed
    asl a
    bcc :+
    eor #$1D
:   sta seed
    rts

; Head sprites for living riders, pointing along p_dir; during the
; countdown also a faint chevron one cell ahead (sprites 4-7), so everyone
; sees where they will go. Visuals only.
update_heads:
    ldx #0
@h:
    txa
    asl a
    asl a
    tay
    lda p_alive,x
    beq @hide
    lda p_y,x
    asl a
    asl a
    asl a
    sec
    sbc #1
    sta OAM,y
    lda p_dir,x
    clc
    adc #HEAD
    sta OAM+1,y
    txa                     ; sprite palette = player
    sta OAM+2,y
    lda p_x,x
    asl a
    asl a
    asl a
    sta OAM+3,y
    jmp @next
@hide:
    lda #$FF
    sta OAM,y
@next:
    jsr ghost_sprite
    inx
    cpx #4
    bne @h
    rts

; Countdown chevron for rider X in OAM slot 4+X (hidden outside the
; countdown or for riders not in the round). Preserves X.
ghost_sprite:
    txa
    clc
    adc #4
    asl a
    asl a
    tay
    lda state
    cmp #ST_COUNT
    bne @off
    lda p_alive,x
    beq @off
    stx tmp5
    lda p_dir,x
    tax
    lda dir_dy,x
    ldx tmp5
    clc
    adc p_y,x
    asl a
    asl a
    asl a
    sec
    sbc #1
    sta OAM,y
    lda p_dir,x
    clc
    adc #GHOST
    sta OAM+1,y
    txa
    sta OAM+2,y             ; the rider's palette
    lda p_dir,x
    tax
    lda dir_dx,x
    ldx tmp5
    clc
    adc p_x,x
    asl a
    asl a
    asl a
    sta OAM+3,y
    rts
@off:
    lda #$FF
    sta OAM,y
    rts

; ---------------------------------------------------------------- countdown

COUNT_ADDR = $2000 + 2*32 + 15

st_count:
    lda timer
    beq @digit
    cmp #40
    beq @digit
    cmp #80
    beq @digit
    cmp #120
    bne @tick
    lda #<COUNT_ADDR
    sta vaddr
    lda #>COUNT_ADDR
    sta vaddr+1
    lda #' '
    jsr vb_put1
    lda #$40
    ldx #$08
    jsr beep
    lda #ST_PLAY
    sta state
    jmp update_heads        ; the chevrons go as the round starts
@digit:
    ldx #'3'
    cmp #0
    beq @d
    dex
    cmp #40
    beq @d
    dex
@d:
    lda #<COUNT_ADDR
    sta vaddr
    lda #>COUNT_ADDR
    sta vaddr+1
    txa
    jsr vb_put1
    lda #$C0
    ldx #$00
    jsr beep
@tick:
    inc timer
    rts

; ---------------------------------------------------------------- play

st_play:
    ldx #0
@input:
    lda #0
    sta p_step,x
    sta p_die,x
    lda p_alive,x
    bne :+
    jmp @inext
:   ; --- steering: newly pressed directions only. The two-slot queue
    ; covers pressing early; a direction that is merely still held never
    ; steers again (it used to, turning the rider back: up-left-up).
    lda pad_new,x
    and #$0F
    beq @boost
@dir:
    tay
    lda dir_from_bits,y
    sta tmp0
    lda p_want,x
    cmp #$FF
    bne @slot2
    lda p_dir,x
    eor tmp0
    and #1
    beq @boost              ; same axis: ignore
    lda tmp0
    sta p_want,x
    jmp @boost
@slot2:
    lda p_want2,x
    cmp #$FF
    bne @boost              ; queue full
    lda p_want,x
    eor tmp0
    and #1
    beq @boost
    lda tmp0
    sta p_want2,x
@boost:
    lda pad_new,x
    and #BTN_A
    beq @timers
    lda p_cool,x
    bne @timers
    lda #BOOST_LEN
    sta p_boost,x
    lda #BOOST_CD
    sta p_cool,x
    jsr boost_sound
    lda #' '                ; the ready pip goes out while boost recharges
    jsr vb_pip
@timers:
    lda p_cool,x
    beq :+
    dec p_cool,x
    bne :+
    lda #PIP                ; recharged: the pip comes back
    jsr vb_pip
:   ldy #SPD_NORM
    lda p_boost,x
    beq :+
    dec p_boost,x
    ldy #SPD_BOOST
:   tya
    clc
    adc p_acc,x
    cmp #STEP_AT
    bcc @nostep
    sbc #STEP_AT
    sta p_acc,x
    lda #1
    sta p_step,x
    lda p_want,x
    cmp #$FF
    beq @move
    sta p_dir,x
    lda p_want2,x
    sta p_want,x
    lda #$FF
    sta p_want2,x
@move:
    ldy p_dir,x
    lda p_x,x
    clc
    adc dir_dx,y
    sta p_nx,x
    lda p_y,x
    clc
    adc dir_dy,y
    sta p_ny,x
    jmp @inext
@nostep:
    sta p_acc,x
@inext:
    inx
    cpx #4
    beq :+
    jmp @input
:
    ; --- collisions against the grid
    ldx #0
@coll:
    lda p_step,x
    beq @cnext
    stx cur
    lda p_nx,x
    sta tmp2
    lda p_ny,x
    sta tmp3
    jsr cell_ptrs_xy
    ldx cur
    ldy #0
    lda (ptr),y
    beq @cnext
    lda #1
    sta p_die,x
@cnext:
    inx
    cpx #4
    bne @coll
    ; --- head-on: two riders entering the same cell
    ldx #0
@hi:
    lda p_step,x
    beq @hinext
    txa
    tay
@hj:
    iny
    cpy #4
    beq @hinext
    lda p_step,y
    beq @hj
    lda p_nx,x
    cmp p_nx,y
    bne @hj
    lda p_ny,x
    cmp p_ny,y
    bne @hj
    lda #1
    sta p_die,x
    sta p_die,y
    bne @hj
@hinext:
    inx
    cpx #4
    bne @hi
    ; --- apply moves / crashes
    ldx #0
@apply:
    lda p_step,x
    beq @anext
    stx cur
    lda p_die,x
    beq @go
    lda #0
    sta p_alive,x
    jsr cell_ptrs
    ldx cur
    lda col_idx,x
    clc
    adc #3                  ; crash tiles $04-$06
    jsr vb_put1
    lda #$FF
    ldx #$23
    jsr beep
    jmp @arest
@go:
    lda p_nx,x
    sta p_x,x
    lda p_ny,x
    sta p_y,x
    jsr cell_ptrs
    ldx cur
    txa
    clc
    adc #1
    ldy #0
    sta (ptr),y
    lda col_idx,x
    jsr vb_put1
    lda cur
    cmp #2
    bcc @arest
    jsr claim_block
@arest:
    ldx cur
@anext:
    inx
    cpx #4
    bne @apply

    jsr update_heads
    ; --- round over when at most one rider is left
    lda #0
    sta alive_cnt
    lda #NOBODY
    sta winner
    ldx #0
@cnt:
    lda p_alive,x
    beq :+
    inc alive_cnt
    stx winner
:   inx
    cpx #4
    bne @cnt
    lda alive_cnt
    cmp #2
    bcc round_over
    rts

round_over:
    lda #0
    sta timer
    lda alive_cnt
    bne @won
    lda #NOBODY
    sta winner
    lda #<msg_draw
    ldx #>msg_draw
    jsr show_message
    lda #ST_OVER
    sta state
    rts
@won:
    ldx winner
    inc score,x
    lda score,x             ; mirror into the result block
    sta RES_SCORE,x
    jsr vb_score
    lda score,x
    cmp #WIN_SCORE
    bcs @match
    lda #<msg_round
    ldx #>msg_round
    jsr show_message
    jsr patch_winner
    lda #ST_OVER
    sta state
    rts
@match:
    lda winner
    sta RES_WIN
    lda #1
    sta RES_OVER
    jsr hide_sprites
    lda #<msg_match
    ldx #>msg_match
    jsr show_message
    jsr patch_winner
    lda #ST_MATCH
    sta state
    lda #$60
    ldx #$48
    jmp beep

; Message band: rows 12-15, cols 8-23 switched to the text palette, blank
; lines on rows 12, 14 and 15, the text (A/X) on row 13.
show_message:
    pha
    txa
    pha
    lda #$FF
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
    lda #<msg_blank14
    sta ptr
    lda #>msg_blank14
    sta ptr+1
    jsr vb_str
    lda #<msg_blank15
    sta ptr
    lda #>msg_blank15
    sta ptr+1
    jsr vb_str
    pla
    sta ptr+1
    pla
    sta ptr
    jmp vb_str

; Replace the "#" placeholder (offset 8 of the last 16-char message) with
; the winner's number.
patch_winner:
    lda vbuf_len
    sec
    sbc #(16 - 8)
    tax
    lda winner
    clc
    adc #'1'
    sta VBUF,x
    rts

; ---------------------------------------------------------------- end of round

st_over:
    inc timer
    lda timer
    cmp #150
    bcs @next
    cmp #30
    bcc @wait
    jsr any_start
    bne @next
@wait:
    rts
@next:
    jmp enter_round

st_match:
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

; ---------------------------------------------------------------- data

.segment "RODATA"

palette:
    .byte $0F, $27, $21, $2A    ; 0 arena: P1 orange, P2 sky blue, P3 green
    .byte $0F, $27, $21, $25    ; 1 arena with P4 pink in place of green
    .byte $0F, $06, $16, $26    ; 2 border / logo: site accent
    .byte $0F, $00, $10, $30    ; 3 text
    .byte $0F, $27, $0F, $30    ; sprites: rider heads, centre = colour
    .byte $0F, $21, $0F, $30
    .byte $0F, $2A, $0F, $30
    .byte $0F, $25, $0F, $30

bit_of:     .byte $01, $02, $04, $08
col_idx:    .byte 1, 2, 3, 3            ; colour index (= trail tile) per player
outline_of: .byte $60, $64, $68         ; outline tiles by colour index 1-3
slot_col:   .byte 6, 12, 18, 24         ; join slot columns (rows 16-17)
hud_col:    .byte 5, 11, 19, 25         ; HUD swatch columns (row 2)
join_pitch: .byte $D0, $B0, $90, $70
dir_dx:     .byte $00, $01, $00, $FF
dir_dy:     .byte $FF, $00, $01, $00

; D-pad bits (Up=8 Down=4 Left=2 Right=1) -> direction; Up > Down > Left > Right.
dir_from_bits:
    .byte 0, 1, 3, 3, 2, 2, 2, 2, 0, 0, 0, 0, 0, 0, 0, 0

; Border row templates: col 0, col 1, cols 2-29, col 30, col 31.
row_top_outer:  .byte $80, $81, $81, $81, $82
row_top_inner:  .byte $83, $8C, $88, $8D, $84
row_middle:     .byte $83, $8A, $00, $8B, $84
row_bot_inner:  .byte $83, $8E, $89, $8F, $84
row_bot_outer:  .byte $85, $86, $86, $86, $87

title_strs:
    STR 12,  3, "P1-P4: PRESS START TO JOIN"
    STR 18,  6, "P1"
    STR 18, 12, "P2"
    STR 18, 18, "P3"
    STR 18, 24, "P4"
    STR 20,  4, "   WAITING FOR PLAYERS  "
    STR 22,  6, "D-PAD STEER  A BOOST"
    STR 24,  8, "FIRST TO 5 WINS"
    STR 26,  2, "COUCH PLAYS DEMO CART - MIT"
    .byte $FF

status_go:   STR 20, 4, " STARTS IN 3   START=GO "

msg_blank12: STR 12, 8, "                "
msg_blank14: STR 14, 8, "                "
msg_blank15: STR 15, 8, "                "
msg_round:   STR 13, 8, " PLAYER # SCORES"
msg_match:   STR 13, 8, " PLAYER # WINS! "
msg_draw:    STR 13, 8, "   DRAW ROUND   "
msg_again:   STR 15, 8, "  PRESS  START  "

.include "attr.s"
.include "lc_chr.s"          ; shared tiles + directional heads (tools/mkchr.py lightcycles)
