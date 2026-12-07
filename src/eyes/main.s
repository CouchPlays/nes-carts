; 100 EYES - Couch Plays demo cart (NROM). MIT licence, computermouth.
;
; After "100 Eyes" by computermouth (raylib, github.com/computermouth/tj256-100-eyes), with
; its rules (our own code and art):
;   - 33 waves. Each wave an eye opens on three of the four sides; one random
;     side stays empty. Press the direction of an eye to slash it. Pressing
;     the empty side is a hit. A timer per wave makes an eye attack (a hit)
;     when it runs out: it starts at 2 - 2 * (round / 66) seconds (round 0-32,
;     so 120 frames on wave 1 down to 62 on wave 33) and restarts after each
;     attack and each new wave. Three hits: DEFEAT, then back to the title.
;   - Then the god, the 100th eye, with 20 health. No timer; every press hits
;     it ("ATTACK!!!" blinks). At 0: VICTORY with the total time, a health
;     bonus of -5 s per heart left, and final time = total - 5 s x hearts
;     (lower is better). MENU goes back to the title.
;   - The clock counts game frames (60 a second) from the moment wave 1
;     opens to the god's last hit, and the times show to 2 decimals
;     (centiseconds, floored). The title shows the best final time since
;     power-on (RAM only).
;
; One player, controller 1 only. Fully deterministic: RAM is cleared at
; reset, the PRNG is seeded from the frame counter at the moment Start is
; pressed, and only controller 1 drives the game. The cart reports nothing
; to the platform: it never writes the result block (RESULT-BLOCK.md).

MIRRORING = 0
.include "common.s"

ST_TITLE   = 0
ST_PLAY    = 1
ST_BOSS    = 2
ST_WIN     = 3
ST_LOSE    = 4

ROUNDS     = 33             ; waves before the god
GOD_HP     = 20
BONUS_CS   = 500            ; 5 s per heart left, in centiseconds
GAP_FIRST  = 60             ; "get ready" before wave 1 (the clock isn't running yet)
GAP_WAVE   = 8              ; between waves (presses are ignored)
GAP_BOSS   = 48             ; after wave 33, before the god
PANEL_AT   = 45             ; frames from the end of a game to its VICTORY / DEFEAT panel
MENU_AT    = 40             ; frames after the panel before MENU takes a press
RED_KILL   = 8              ; frames a slashed eye glows red before it closes
RED_ATTACK = 14             ; frames an attacking eye glows red
CLAW_T     = 16
SLASH_T    = 10
GOD_FLASH  = 6              ; frames the god's white goes dark red after a hit
HERO_X     = 120
HERO_Y     = 108
TITLE_HERO_Y = 112
CTRL_ALT   = $98            ; NMI on, BG + sprites from pattern table 1 (title, boss, panel)
CTRL_PLAY  = $88            ; NMI on, BG table 0, sprites table 1

HUD_EYES   = $01
HUD_HEARTS = $02
HUD_WAVE   = $04
HUD_TIME   = $08
HUD_GOD    = $10

.segment "ZEROPAGE"
state:      .res 1
ticks:      .res 2          ; main loop frames since reset
rng:        .res 2
alive:      .res 1          ; bit d set = an eye is open on side d (0 up, 1 right, 2 down, 3 left)
eye_pal:    .res 4          ; BG palette per eye: 1 open, 2 hidden, 3 red
eye_red:    .res 4          ; frames left of a red glow
attr_dirty: .res 1
pending:    .res 1          ; direction presses not handled yet (one per frame)
hero_dir:   .res 1
slash_t:    .res 1
slash_dir:  .res 1
claw_t:     .res 1
timer:      .res 1
wave_len:   .res 1
round_i:    .res 1          ; 0-32 = waves 1-33, 33 = the god
eyes:       .res 1          ; eyes destroyed (the god is the 100th)
hits:       .res 1
god_hp:     .res 1
god_flash:  .res 1
gap:        .res 1
flash_u:    .res 1          ; hurt flash (backdrop colour)
flash_s:    .res 1          ; new-wave flash (eye whites)
hud:        .res 1
clock_on:   .res 1
secs:       .res 2          ; clock: whole seconds (stops at 65535.98)
fr:         .res 1          ;        and frames 0-59
num:        .res 3          ; 24-bit work number
acc:        .res 3
total:      .res 3          ; total time in centiseconds
final:      .res 3          ; final time in centiseconds (signed)
best:       .res 3          ; best final time since power-on (signed), if best_ok
best_ok:    .res 1
new_best:   .res 1
neg:        .res 1
txt:        .res 8          ; a time from fmt_cs, right-aligned
dig:        .res 5          ; ASCII digits from to_dig
bar_last:   .res 1
over_t:     .res 1
blink_t:    .res 1
oam_i:      .res 1
cur:        .res 1
m_x:        .res 1          ; metasprite parameters
m_y:        .res 1
m_cols:     .res 1
m_rows:     .res 1
m_attr:     .res 1
m_tile:     .res 1
m_r:        .res 1
m_c:        .res 1
skip_bar:   .res 1

.segment "CODE"

main:
    jsr enter_title
@loop:
    inc ticks
    bne :+
    inc ticks+1
:   jsr read_pads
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
    .word st_title-1, st_play-1, st_boss-1, st_win-1, st_lose-1

; ---------------------------------------------------------------- helpers

; Copy a 1024-byte screen (960 tiles + 64 attributes) at (ptr) to nametable
; 0 and load its attributes into ATTR (rendering off).
draw_screen:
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
    lda ptr                 ; ptr is now start + 1024; attributes at start + 960
    sec
    sbc #64
    sta ptr
    lda ptr+1
    sbc #0
    sta ptr+1
    jmp load_attrs

; All 32 palette entries from `palette`, or from (ptr) (rendering off).
load_palette:
    lda #<palette
    sta ptr
    lda #>palette
    sta ptr+1
load_pal_ptr:
    lda #$3F
    sta PPUADDR
    lda #$00
    sta PPUADDR
    ldy #0
@l:
    lda (ptr),y
    sta PPUDATA
    iny
    cpy #32
    bne @l
    rts

; Random byte in A (16-bit Galois LFSR, polynomial $0039). Keeps X.
rand:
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

; Queue the last tmp1 digits of dig at vaddr.
vb_digits:
    ldx vbuf_len
    lda vaddr+1
    sta VBUF,x
    lda vaddr
    sta VBUF+1,x
    lda tmp1
    sta VBUF+2,x
    lda #5
    sec
    sbc tmp1
    tay
    inx
    inx
    inx
@l:
    lda dig,y
    sta VBUF,x
    inx
    iny
    cpy #5
    bne @l
    lda #$FF
    sta VBUF,x
    stx vbuf_len
    rts

; Queue the STR block whose address is at table+2*A (A = index).
vb_str_idx:
    asl a
    tax
    lda str_tbl,x
    sta ptr
    lda str_tbl+1,x
    sta ptr+1
    jmp vb_str

; Eye X gets BG palette A (1 open, 2 hidden, 3 red) in ATTR. Keeps X.
set_eye_pal:
    sta eye_pal,x
    stx cur
    tay
    lda pal55,y
    sta tmp4
    lda eye_attr_lo,x
    sta ptr
    lda eye_attr_hi,x
    sta ptr+1
    ldy #0
    lda (ptr),y
    sta tmp5                ; number of (index, mask) pairs
    iny
@l:
    lda (ptr),y
    tax
    iny
    lda (ptr),y
    sta tmp3
    iny
    eor #$FF
    and ATTR,x
    sta tmp2
    lda tmp4
    and tmp3
    ora tmp2
    sta ATTR,x
    dec tmp5
    bne @l
    lda #1
    sta attr_dirty
    ldx cur
    rts

; Point the PPU at vaddr (rendering off).
ppu_vaddr:
    lda vaddr+1
    sta PPUADDR
    lda vaddr
    sta PPUADDR
    rts

; Write txt (8 characters), then the character in A, at vaddr (rendering off).
ppu_txt:
    pha
    jsr ppu_vaddr
    ldx #0
@l:
    lda txt,x
    sta PPUDATA
    inx
    cpx #8
    bne @l
    pla
    sta PPUDATA
    rts

; Write the last tmp1 digits of dig at vaddr (rendering off).
ppu_dig:
    jsr ppu_vaddr
    lda #5
    sec
    sbc tmp1
    tay
@l:
    lda dig,y
    sta PPUDATA
    iny
    cpy #5
    bne @l
    rts

; num /= 10 (24-bit), remainder in A. Keeps X and Y.
div10:
    lda #24
    sta tmp0
    lda #0
@l:
    asl num
    rol num+1
    rol num+2
    rol a
    cmp #10
    bcc :+
    sbc #10
    inc num
:   dec tmp0
    bne @l
    rts

; num = -num (24-bit)
neg_num:
    sec
    lda #0
    sbc num
    sta num
    lda #0
    sbc num+1
    sta num+1
    lda #0
    sbc num+2
    sta num+2
    rts

; num <<= 1 (24-bit)
shl_num:
    asl num
    rol num+1
    rol num+2
    rts

; Centiseconds in num (signed 24-bit) -> txt, right-aligned: "   83.45", "  -12.07",
; "    0.05". Destroys num.
fmt_cs:
    lda #0
    sta neg
    sta tmp1                ; digits written
    lda num+2
    bpl :+
    inc neg
    jsr neg_num
:   ldy #7
@dig:
    jsr div10
    ora #'0'
    sta txt,y
    dey
    inc tmp1
    lda tmp1
    cmp #2
    bne :+
    lda #'.'
    sta txt,y
    dey
:   lda tmp1
    cmp #3                  ; at least "0.00"
    bcc @dig
    lda num
    ora num+1
    ora num+2
    bne @dig
    lda neg
    beq @pad
    lda #'-'
    sta txt,y
    dey
@pad:
    tya
    bmi @done
    lda #' '
    sta txt,y
    dey
    jmp @pad
@done:
    rts

; num -= BONUS_CS for each heart left.
sub_bonus:
    lda #3
    sec
    sbc hits
    tax
    beq @r
@l:
    sec
    lda num
    sbc #<BONUS_CS
    sta num
    lda num+1
    sbc #>BONUS_CS
    sta num+1
    lda num+2
    sbc #0
    sta num+2
    dex
    bne @l
@r:
    rts

; One frame on the clock (while it runs).
tick_clock:
    lda clock_on
    beq @r
    inc fr
    lda fr
    cmp #60
    bcc @r
    lda secs
    and secs+1
    cmp #$FF
    bne @inc
    lda #59                 ; 65535.98 s: the clock stops there
    sta fr
    rts
@inc:
    lda #0
    sta fr
    inc secs
    bne :+
    inc secs+1
:   lda hud
    ora #HUD_TIME
    sta hud
@r:
    rts

; total = secs * 100 + cs_tbl[fr]; final = total - 5 s per heart; best.
score:
    lda secs
    sta num
    lda secs+1
    sta num+1
    lda #0
    sta num+2
    jsr shl_num
    jsr shl_num             ; x4
    ldx #2
:   lda num,x
    sta acc,x
    dex
    bpl :-
    jsr shl_num
    jsr shl_num
    jsr shl_num             ; x32
    clc
    ldx #0
    php
:   plp
    lda acc,x
    adc num,x
    sta acc,x
    php
    inx
    cpx #3
    bne :-
    plp
    jsr shl_num             ; x64; + acc (x36) = x100
    ldx fr
    lda cs_tbl,x
    clc
    adc acc
    sta acc
    lda acc+1
    adc #0
    sta acc+1
    lda acc+2
    adc #0
    sta acc+2
    clc
    lda num
    adc acc
    sta num
    sta total
    lda num+1
    adc acc+1
    sta num+1
    sta total+1
    lda num+2
    adc acc+2
    sta num+2
    sta total+2
    jsr sub_bonus
    ldx #2
:   lda num,x
    sta final,x
    dex
    bpl :-
    lda #0
    sta new_best
    lda best_ok
    beq @new
    sec                     ; final - best < 0: a new best (no overflow in range)
    lda final
    sbc best
    lda final+1
    sbc best+1
    lda final+2
    sbc best+2
    bpl @old
@new:
    ldx #2
:   lda final,x
    sta best,x
    dex
    bpl :-
    lda #1
    sta best_ok
    sta new_best
@old:
    rts

; Take one press from pending (lowest direction first) -> X, hero turns and slashes.
take_press:
    ldx #0
@find:
    lda dir_bit,x
    and pending
    bne @got
    inx
    cpx #4
    bne @find
@got:
    lda dir_bit,x
    eor #$FF
    and pending
    sta pending
    stx hero_dir
    stx slash_dir
    lda #SLASH_T
    sta slash_t
    jsr sfx_slash
    ldx hero_dir
    rts

collect_presses:
    lda pad_new
    and #(BTN_UP | BTN_DOWN | BTN_LEFT | BTN_RIGHT)
    ora pending
    sta pending
    rts

; ---------------------------------------------------------------- sound

sfx_slash:                  ; noise "shff"
    lda #$04
    sta $400C
    lda #$03
    sta $400E
    lda #$10
    sta $400F
    rts

sfx_kill:                   ; pulse 2, pitch sweeping up: "zwip"
    lda #$84
    sta $4004
    lda #$8A
    sta $4005
    lda #$80
    sta $4006
    lda #$11
    sta $4007
    rts

sfx_hurt:                   ; pulse 1 falling buzz + low noise
    lda #$46
    sta $4000
    lda #$84
    sta $4001
    lda #$00
    sta $4002
    lda #$22
    sta $4003
    lda #$06
    sta $400C
    lda #$0A
    sta $400E
    lda #$20
    sta $400F
    rts

sfx_spawn:                  ; short triangle blip
    lda #$0C
    sta $4008
    lda #$60
    sta $400A
    lda #$08
    sta $400B
    rts

sfx_over:                   ; low triangle + falling pulse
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
    rts

sfx_god:                    ; the god appears: long low triangle + slow falling pulse
    lda #$FF
    sta $4008
    lda #$80
    sta $400A
    lda #$F9
    sta $400B
    lda #$8F
    sta $4000
    lda #$85
    sta $4001
    lda #$00
    sta $4002
    lda #$F2
    sta $4003
    rts

sfx_win:                    ; rising pulse + triangle
    lda #$8F
    sta $4000
    lda #$BB
    sta $4001
    lda #$A0
    sta $4002
    lda #$F1
    sta $4003
    lda #$40
    sta $4008
    lda #$A8
    sta $400A
    lda #$C9
    sta $400B
    rts

; ---------------------------------------------------------------- title

enter_title:
    jsr rendering_off
    lda #CTRL_ALT
    sta ppuctrl_s
    sta PPUCTRL
    lda #<title_nt
    sta ptr
    lda #>title_nt
    sta ptr+1
    jsr draw_screen
    jsr load_palette
    lda #<title_best        ; best since power-on, or --.--
    sta vaddr
    lda #>title_best
    sta vaddr+1
    lda best_ok
    beq @none
    ldx #2
:   lda best,x
    sta num,x
    dex
    bpl :-
    jsr fmt_cs
    lda #'S'
    jsr ppu_txt
    jmp @st
@none:
    lda #<s_nobest
    sta ptr
    lda #>s_nobest
    sta ptr+1
    jsr draw_str
@st:
    lda #ST_TITLE
    sta state
    lda #0
    sta hero_dir            ; facing up, at the god
    sta slash_t
    sta claw_t
    sta flash_u
    sta flash_s
    sta god_flash
    sta pending
    sta clock_on
    sta hud
    jmp rendering_on

title_best = $2000 + 18*32 + 13

st_title:
    lda ticks               ; blink PRESS START
    and #$1F
    bne @noblink
    lda ticks
    and #$20
    beq :+
    lda #S_PRESS_OFF
    bne :++
:   lda #S_PRESS
:   jsr vb_str_idx
@noblink:
    lda pad_new
    and #BTN_START
    beq @done
    jmp start_game
@done:
    rts

; ---------------------------------------------------------------- waves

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
    lda #CTRL_PLAY
    sta ppuctrl_s
    sta PPUCTRL
    lda #<play_nt
    sta ptr
    lda #>play_nt
    sta ptr+1
    jsr draw_screen
    jsr load_palette
    ldx #3
@hide:
    lda #2
    jsr set_eye_pal
    lda #0
    sta eye_red,x
    dex
    bpl @hide
    jsr write_attrs
    lda #0
    sta attr_dirty
    sta alive
    sta hits
    sta eyes
    sta round_i
    sta pending
    sta slash_t
    sta claw_t
    sta flash_u
    sta flash_s
    sta god_flash
    sta new_best
    sta timer
    sta clock_on
    sta secs
    sta secs+1
    sta fr
    lda #2
    sta hero_dir
    lda wave_tbl
    sta wave_len
    lda #GAP_FIRST
    sta gap
    lda #$FF
    sta bar_last
    lda #(HUD_EYES | HUD_HEARTS | HUD_WAVE | HUD_TIME)
    sta hud
    lda #ST_PLAY
    sta state
    jmp rendering_on

; Eye red glows run out: back to open (still alive) or hidden.
tick_reds:
    ldx #3
@l:
    lda eye_red,x
    beq @next
    dec eye_red,x
    bne @next
    lda alive
    and bitx,x
    beq :+
    lda #1
    bne :++
:   lda #2
:   jsr set_eye_pal
@next:
    dex
    bpl @l
    rts

st_play:
    jsr tick_clock
    jsr collect_presses
    jsr tick_reds
    lda gap
    beq @live
    ; between waves: presses are dropped, then the next wave (or the god) comes
    lda #0
    sta pending
    dec gap
    bne @tail
    lda round_i
    cmp #ROUNDS
    bcc :+
    jmp enter_boss
:   jsr spawn_wave
    jmp @tail
@live:
    lda pending
    beq @timer
    jsr take_press
    lda alive
    and bitx,x
    beq @miss
    ; an eye: slash it
    lda alive
    eor bitx,x
    sta alive
    lda #3
    jsr set_eye_pal
    lda #RED_KILL
    sta eye_red,x
    inc eyes
    lda hud
    ora #HUD_EYES
    sta hud
    jsr sfx_kill
    lda alive
    bne @tail
    inc round_i             ; wave cleared
    lda #GAP_WAVE
    ldx round_i
    cpx #ROUNDS
    bcc :+
    lda #GAP_BOSS
:   sta gap
    bne @tail
@miss:
    jsr hurt                ; the empty side (the timer waits this frame)
    jmp @tail
@timer:
    dec timer
    bne @tail
    lda wave_len            ; time's up: an eye attacks, the timer restarts
    sta timer
    jsr hurt
@tail:
    jmp frame_tail

; A hit: the claw, the red flash, an eye glows; the third one ends the game.
hurt:
    inc hits
    lda hud
    ora #HUD_HEARTS
    sta hud
    lda #CLAW_T
    sta claw_t
    lda #8
    sta flash_u
    jsr sfx_hurt
    lda alive
    beq @noatk
@pick:
    jsr rand
    and #3
    tax
    lda bitx,x
    and alive
    beq @pick
    lda #3
    jsr set_eye_pal
    lda #RED_ATTACK
    sta eye_red,x
@noatk:
    lda hits
    cmp #3
    bcc @r
    jmp game_over
@r:
    rts

spawn_wave:
    lda #1
    sta clock_on            ; the clock starts when wave 1 opens
    ldx round_i
    lda wave_tbl,x
    sta wave_len
    jsr rand                ; the empty side
    and #3
    sta tmp0
    ldx #3
@eye:
    lda #1
    cpx tmp0
    bne :+
    lda #2
:   jsr set_eye_pal
    lda #0
    sta eye_red,x
    dex
    bpl @eye
    ldx tmp0
    lda bitx,x
    eor #$0F
    sta alive
    lda wave_len
    sta timer
    lda #6
    sta flash_s
    lda hud
    ora #HUD_WAVE
    sta hud
    jmp sfx_spawn

game_over:
    lda #ST_LOSE
    sta state
    lda #0
    sta clock_on
    sta over_t
    sta slash_t
    sta pending
    ldx #3
@red:
    lda #3
    jsr set_eye_pal
    lda #0
    sta eye_red,x
    dex
    bpl @red
    jmp sfx_over

; ---------------------------------------------------------------- the god

enter_boss:
    jsr rendering_off
    lda #CTRL_ALT
    sta ppuctrl_s
    sta PPUCTRL
    lda #<boss_nt
    sta ptr
    lda #>boss_nt
    sta ptr+1
    jsr draw_screen
    jsr load_palette
    lda #GOD_HP
    sta god_hp
    lda #0
    sta pending
    sta alive
    sta attr_dirty
    sta slash_t
    sta claw_t
    sta flash_u
    sta flash_s
    sta god_flash
    sta hero_dir            ; facing up, at the god
    lda #59                 ; "ATTACK!!!" shows on the first frame
    sta blink_t
    lda #(HUD_EYES | HUD_HEARTS | HUD_TIME | HUD_GOD)
    sta hud
    lda #ST_BOSS
    sta state
    jsr sfx_god
    jmp rendering_on

st_boss:
    jsr tick_clock
    jsr collect_presses
    ; "ATTACK!!!" blinks: shown for 30 frames, hidden for 30
    inc blink_t
    lda blink_t
    cmp #60
    bcc :+
    lda #0
    sta blink_t
:   lda blink_t
    beq @on
    cmp #30
    bne @press
    lda #S_ATK_OFF
    bne :+
@on:
    lda #S_ATK
:   jsr vb_str_idx
@press:
    lda pending
    beq @tail
    jsr take_press          ; every press hits the god
    jsr sfx_kill
    dec god_hp
    lda hud
    ora #HUD_GOD
    sta hud
    lda #GOD_FLASH
    sta god_flash
    lda #$06                ; its white goes dark red for a moment
    ldx #$06
    jsr vb_pal
    lda god_hp
    bne @tail
    jmp victory
@tail:
    jmp frame_tail

victory:
    lda #0
    sta clock_on
    sta god_flash
    sta over_t
    sta pending
    inc eyes                ; the 100th
    lda hud
    ora #HUD_EYES
    sta hud
    jsr score
    lda #ST_WIN
    sta state
    lda #S_ATK_OFF
    jsr vb_str_idx
    lda #$0F                ; the god goes dark
    ldx #$05
    jsr vb_pal
    jsr sfx_win
    jmp frame_tail

; ---------------------------------------------------------------- VICTORY / DEFEAT

st_win:
    jsr count_over
    cmp #PANEL_AT
    bcs :+
    jmp frame_tail
:   beq :+
    jmp menu_poll
:
    ; the panel
    jsr panel_on
    lda #<win_palette
    sta ptr
    lda #>win_palette
    sta ptr+1
    jsr load_pal_ptr
    lda #<win_strs
    sta ptr
    lda #>win_strs
    sta ptr+1
    jsr draw_strs
    ldx #2
:   lda total,x
    sta num,x
    dex
    bpl :-
    lda #<(panel_line + 12*32)
    sta vaddr
    lda #>(panel_line + 12*32)
    sta vaddr+1
    jsr fmt_cs
    lda #'S'
    jsr ppu_txt
    lda #0                  ; health bonus: -5 s per heart
    sta num
    sta num+1
    sta num+2
    jsr sub_bonus
    lda #<(panel_line + 14*32)
    sta vaddr
    lda #>(panel_line + 14*32)
    sta vaddr+1
    jsr fmt_cs
    lda #'S'
    jsr ppu_txt
    ldx #2
:   lda final,x
    sta num,x
    dex
    bpl :-
    lda #<(panel_line + 16*32)
    sta vaddr
    lda #>(panel_line + 16*32)
    sta vaddr+1
    jsr fmt_cs
    lda #'S'
    jsr ppu_txt
    lda new_best
    beq @best
    lda #<s_newbest
    sta ptr
    lda #>s_newbest
    sta ptr+1
    jsr draw_str
    jmp rendering_on
@best:
    lda #<s_bestlbl
    sta ptr
    lda #>s_bestlbl
    sta ptr+1
    jsr draw_str
    ldx #2
:   lda best,x
    sta num,x
    dex
    bpl :-
    lda #<(panel_line + 18*32)
    sta vaddr
    lda #>(panel_line + 18*32)
    sta vaddr+1
    jsr fmt_cs
    lda #'S'
    jsr ppu_txt
    jmp rendering_on

panel_line = $2000 + 17         ; + row*32: where the times go (8 characters + S)

st_lose:
    jsr count_over
    cmp #PANEL_AT
    bcs :+
    jmp frame_tail
:   beq :+
    jmp menu_poll
:
    jsr panel_on
    lda #<lose_palette
    sta ptr
    lda #>lose_palette
    sta ptr+1
    jsr load_pal_ptr
    lda #<lose_strs
    sta ptr
    lda #>lose_strs
    sta ptr+1
    jsr draw_strs
    lda eyes
    sta tmp2
    lda #0
    sta tmp3
    jsr to_dig
    lda #<lose_eyes
    sta vaddr
    lda #>lose_eyes
    sta vaddr+1
    lda #3
    sta tmp1
    jsr ppu_dig
    ldx round_i
    inx
    stx tmp2
    lda #0
    sta tmp3
    jsr to_dig
    lda #<lose_wave
    sta vaddr
    lda #>lose_wave
    sta vaddr+1
    lda #2
    sta tmp1
    jsr ppu_dig
    jmp rendering_on

lose_eyes = $2000 + 12*32 + 22
lose_wave = $2000 + 14*32 + 19

; over_t + 1 (stops at 255) -> A
count_over:
    lda over_t
    cmp #$FF
    beq :+
    inc over_t
:   lda over_t
    rts

; Rendering off, the panel screen; the caller adds palette and text.
panel_on:
    jsr rendering_off
    lda #CTRL_ALT
    sta ppuctrl_s
    sta PPUCTRL
    lda #<panel_nt
    sta ptr
    lda #>panel_nt
    sta ptr+1
    jsr draw_screen
    lda #0
    sta hud
    sta flash_u
    sta flash_s
    sta attr_dirty
    sta slash_t
    sta claw_t
    sta god_flash
    rts

; After the panel: MENU appears, then Start or A goes back to the title.
menu_poll:
    lda over_t
    cmp #(PANEL_AT + MENU_AT)
    bcc @r
    bne @poll
    lda #S_MENU
    jmp vb_str_idx
@poll:
    lda pad_new
    and #(BTN_START | BTN_A)
    beq @r
    jmp enter_title
@r:
    rts

; Per-frame VRAM work for play, the god and the moments before a panel:
; palette flashes, attributes, HUD numbers, the timer bar; effect timers.
frame_tail:
    lda #0
    sta skip_bar
    lda flash_u
    beq @fs
    dec flash_u
    ldx flash_u
    lda #$16
    cpx #7
    beq @uni
    lda #$06
    cpx #3
    beq @uni
    lda #$04
    cpx #0
    bne @fs
@uni:
    ldx #$00
    jsr vb_pal
@fs:
    lda flash_s
    beq @gf
    dec flash_s
    ldx flash_s
    lda #$38
    cpx #5
    beq @eyepal
    lda #$30
    cpx #0
    bne @gf
@eyepal:
    ldx #$06
    jsr vb_pal
@gf:
    lda god_flash
    beq @attr
    dec god_flash
    bne @attr
    lda #$30
    ldx #$06
    jsr vb_pal
@attr:
    lda attr_dirty
    beq @hud
    lda #0
    sta attr_dirty
    ldx #0
    lda #64
    sta tmp1
    jsr vb_attr_run
    lda #1
    sta skip_bar
@hud:
    lda hud
    and #HUD_EYES
    beq @h2
    lda eyes
    sta tmp2
    lda #0
    sta tmp3
    jsr to_dig
    lda #<hud_eyes
    sta vaddr
    lda #>hud_eyes
    sta vaddr+1
    lda #3
    sta tmp1
    jsr vb_digits
@h2:
    lda hud
    and #HUD_TIME
    beq @h3
    lda secs
    sta tmp2
    lda secs+1
    sta tmp3
    jsr to_dig
    lda #<hud_time
    sta vaddr
    lda #>hud_time
    sta vaddr+1
    lda #4
    sta tmp1
    jsr vb_digits
@h3:
    lda hud
    and #HUD_WAVE
    beq @h4
    ldx round_i
    inx
    stx tmp2
    lda #0
    sta tmp3
    jsr to_dig
    lda #<hud_wave
    sta vaddr
    lda #>hud_wave
    sta vaddr+1
    lda #2
    sta tmp1
    jsr vb_digits
@h4:
    lda hud
    and #HUD_HEARTS
    beq @h5
    jsr vb_hearts
@h5:
    lda hud
    and #HUD_GOD
    beq @h6
    jsr vb_pips
@h6:
    lda #0
    sta hud
    lda state
    cmp #ST_PLAY
    bne @timers
    lda skip_bar
    bne @timers
    jsr vb_bar
@timers:
    lda slash_t
    beq :+
    dec slash_t
:   lda claw_t
    beq :+
    dec claw_t
:   rts

hud_eyes = $2000 + 3*32 + 1
hud_time = $2000 + 26*32 + 1
hud_wave = $2000 + 26*32 + 26
hud_hearts = $2000 + 4*32 + 26
bar_addr = $2000 + 20*32 + 12
pip_addr = $2000 + 20*32 + 11

; God health: 10 tiles of 2 pips at row 20.
vb_pips:
    ldx vbuf_len
    lda #>pip_addr
    sta VBUF,x
    lda #<pip_addr
    sta VBUF+1,x
    lda #10
    sta VBUF+2,x
    lda god_hp
    sta tmp0
    ldy #10
@t:
    lda tmp0
    cmp #2
    bcc :+
    lda #2
:   sta tmp1
    clc
    adc #PIP0
    sta VBUF+3,x
    lda tmp0
    sec
    sbc tmp1
    sta tmp0
    inx
    dey
    bne @t
    lda #$FF
    sta VBUF+3,x
    inx
    inx
    inx
    stx vbuf_len
    rts

; Queue palette byte A at $3F00+X.
vb_pal:
    pha
    stx tmp0
    ldx vbuf_len
    lda #$3F
    sta VBUF,x
    lda tmp0
    sta VBUF+1,x
    lda #1
    sta VBUF+2,x
    pla
    sta VBUF+3,x
    lda #$FF
    sta VBUF+4,x
    txa
    clc
    adc #4
    sta vbuf_len
    rts

; Hearts at row 4, cols 26/28/30: full for each hit left.
vb_hearts:
    ldx vbuf_len
    lda #>hud_hearts
    sta VBUF,x
    lda #<hud_hearts
    sta VBUF+1,x
    lda #5
    sta VBUF+2,x
    lda #0
    sta VBUF+4,x
    sta VBUF+6,x
    lda #3
    sec
    sbc hits                ; hearts left
    sta tmp0
    ldy #0
@h:
    lda #HEART_EMPTY
    cpy tmp0
    bcs :+
    lda #HEART_FULL
:   sta VBUF+3,x
    inx
    inx
    iny
    cpy #3
    bne @h
    dex                     ; x = start + 5: the terminator goes at start + 8
    lda #$FF
    sta VBUF+3,x
    inx
    inx
    inx
    stx vbuf_len
    rts

; Timer bar: 8 tiles at row 20, filled timer/wave_len of 64 px.
vb_bar:
    lda gap
    beq :+
    lda #0
    beq @have
:   lda timer
    sta tmp2
    lda #0
    sta tmp3
    ldx #6
@shl:
    asl tmp2
    rol tmp3
    dex
    bne @shl
    lda #0                  ; tmp3:tmp2 / wave_len -> tmp2
    ldx #16
@div:
    asl tmp2
    rol tmp3
    rol a
    bcs @sub
    cmp wave_len
    bcc @ns
@sub:
    sbc wave_len
    inc tmp2
@ns:
    dex
    bne @div
    lda tmp2
@have:
    cmp bar_last
    beq @done
    sta bar_last
    sta tmp0
    ldx vbuf_len
    lda #>bar_addr
    sta VBUF,x
    lda #<bar_addr
    sta VBUF+1,x
    lda #8
    sta VBUF+2,x
    ldy #8
@t:
    lda tmp0
    cmp #8
    bcc :+
    lda #8
:   sta tmp1
    clc
    adc #BAR0
    sta VBUF+3,x
    lda tmp0
    sec
    sbc tmp1
    sta tmp0
    inx
    dey
    bne @t
    lda #$FF
    sta VBUF+3,x
    inx
    inx
    inx
    stx vbuf_len
@done:
    rts

; ---------------------------------------------------------------- sprites

update_sprites:
    lda #0
    sta oam_i
    lda state
    cmp #ST_TITLE
    bne :+
    lda #TITLE_HERO_Y
    jsr draw_hero
    jmp @rest
:   cmp #ST_BOSS
    beq @boss
    cmp #ST_WIN
    bne :+
    lda over_t              ; the hero stays until the panel
    cmp #PANEL_AT
    bcs @rest
    lda #HERO_Y
    jsr draw_hero
    jmp @rest
:   cmp #ST_PLAY
    bne @rest
    lda claw_t              ; blink while hurt
    and #2
    bne :+
    lda #HERO_Y
    jsr draw_hero
:   lda slash_t
    beq :+
    jsr draw_slash
:   lda claw_t
    beq @rest
    lda #HERO_X
    sta m_x
    lda #HERO_Y + 4
    sta m_y
    lda #2
    sta m_cols
    sta m_rows
    lda #3
    sta m_attr
    lda #SPR_CLAW
    sta m_tile
    jsr meta
    jmp @rest
@boss:
    lda #HERO_Y
    jsr draw_hero
    lda slash_t
    beq @rest
    jsr draw_slash
@rest:
    ldx oam_i
    lda #$FF
@h:
    sta OAM,x
    inx
    bne @h
    rts

; Hero (2x3) at HERO_X, A = y, facing hero_dir.
draw_hero:
    sta m_y
    lda #HERO_X
    sta m_x
    lda #2
    sta m_cols
    lda #1
    sta m_rows
    ldx hero_dir
    lda hero_flip,x
    sta m_attr              ; head: sprite palette 0
    lda hero_tile,x
    sta m_tile
    jsr meta
    lda m_y
    clc
    adc #8
    sta m_y
    lda #2
    sta m_rows
    lda m_attr
    ora #1                  ; body: sprite palette 1
    sta m_attr
    lda m_tile
    clc
    adc #2
    sta m_tile
    jmp meta

draw_slash:
    ldx slash_dir
    lda slash_x,x
    sta m_x
    lda slash_y,x
    sta m_y
    lda slash_cols,x
    sta m_cols
    lda slash_rows,x
    sta m_rows
    lda slash_attr,x
    sta m_attr
    lda slash_tile,x
    sta m_tile
    jmp meta

; Metasprite: m_cols x m_rows tiles from m_tile (row-major) at m_x, m_y,
; attributes m_attr (flips mirror the tile layout too).
meta:
    lda #0
    sta m_r
@row:
    lda #0
    sta m_c
@col:
    ; tile = m_tile + rr * m_cols + cc
    lda m_r
    bit m_attr
    bpl :+
    lda m_rows
    sec
    sbc #1
    sec
    sbc m_r
:   tay
    lda #0
@mul:
    cpy #0
    beq @mx
    clc
    adc m_cols
    dey
    bne @mul
@mx:
    sta tmp0
    lda m_c
    bit m_attr
    bvc :+
    lda m_cols
    sec
    sbc #1
    sec
    sbc m_c
:   clc
    adc tmp0
    adc m_tile
    ldx oam_i
    sta OAM+1,x
    lda m_r                 ; y = m_y + 8r - 1
    asl a
    asl a
    asl a
    clc
    adc m_y
    sec
    sbc #1
    sta OAM,x
    lda m_attr
    sta OAM+2,x
    lda m_c
    asl a
    asl a
    asl a
    clc
    adc m_x
    sta OAM+3,x
    txa
    clc
    adc #4
    sta oam_i
    inc m_c
    lda m_c
    cmp m_cols
    bne @col
    inc m_r
    lda m_r
    cmp m_rows
    bne @row
    rts

; ---------------------------------------------------------------- data

.segment "RODATA"

palette:
    .byte $04, $03, $0F, $30    ; 0 field + text
    .byte $04, $16, $30, $03    ; 1 eye open: red, white (field purple)
    .byte $04, $04, $04, $03    ; 2 eye hidden: only the field shows
    .byte $04, $06, $16, $03    ; 3 eye red: attacking or slashed
    .byte $04, $1C, $0F, $30    ; sprites 0: hero head (teal, black, white)
    .byte $04, $17, $00, $30    ;         1: hero body (brown, grey, white)
    .byte $04, $30, $10, $00    ;         2: slash
    .byte $04, $16, $06, $30    ;         3: claw

; The panel colours each text line through its attribute row (mkeyes.py
; PANEL_PALS): 1 the title and FINAL TIME, 2 the first line, 3 the second.
win_palette:
    .byte $04, $03, $0F, $30
    .byte $04, $03, $0F, $2A    ; green
    .byte $04, $03, $0F, $28    ; yellow
    .byte $04, $03, $0F, $21    ; sky blue
    .byte $04, $1C, $0F, $30, $04, $17, $00, $30, $04, $30, $10, $00, $04, $16, $06, $30
lose_palette:
    .byte $04, $03, $0F, $30
    .byte $04, $03, $0F, $16    ; red
    .byte $04, $03, $0F, $28
    .byte $04, $03, $0F, $21
    .byte $04, $1C, $0F, $30, $04, $17, $00, $30, $04, $30, $10, $00, $04, $16, $06, $30

; Attack timer per round (0-32): 2 - 2 * (round / 66) seconds, in frames,
; rounded up: 120, 119, 117, ... 64, 62.
wave_tbl:
.repeat ROUNDS, I
    .byte 120 - (I * 20) / 11
.endrepeat

; Frames 0-59 -> hundredths of a second, floored.
cs_tbl:
.repeat 60, I
    .byte (I * 5) / 3
.endrepeat

pow_lo:     .byte <10000, <1000, <100, <10
pow_hi:     .byte >10000, >1000, >100, >10
pal55:      .byte $00, $55, $AA, $FF
dir_bit:    .byte BTN_UP, BTN_RIGHT, BTN_DOWN, BTN_LEFT
bitx:       .byte $01, $02, $04, $08
hero_tile:  .byte SPR_HERO + 6, SPR_HERO + 12, SPR_HERO + 0, SPR_HERO + 12
hero_flip:  .byte $00, $00, $00, $40
;                  up              right           down            left
slash_x:    .byte 112,             138,            112,            102
slash_y:    .byte 88,              104,            132,            104
slash_cols: .byte 4,               2,              4,              2
slash_rows: .byte 2,               4,              2,              4
slash_attr: .byte $02,             $02,            $82,            $42
slash_tile: .byte SPR_SLASH_H,     SPR_SLASH_V,    SPR_SLASH_H,    SPR_SLASH_V

S_PRESS     = 0
S_PRESS_OFF = 1
S_ATK       = 2
S_ATK_OFF   = 3
S_MENU      = 4

str_tbl:
    .word s_press, s_press_off, s_atk, s_atk_off, s_menu

s_press:     STR 25, 10, "PRESS START"
s_press_off: STR 25, 10, "           "
s_atk:       STR 23, 11, "ATTACK!!!"
s_atk_off:   STR 23, 11, "         "
s_menu:      STR 21, 12, "- MENU -"
s_nobest:    STR 18, 13, "   --.-- "
s_newbest:   STR 18, 11, "NEW BEST!"
s_bestlbl:   STR 18,  5, "BEST"

win_strs:
    STR  8, 12, "VICTORY"
    STR 12,  5, "TOTAL TIME"
    STR 14,  5, "HEALTH BONUS"
    STR 16,  5, "FINAL TIME"
    .byte $FF
lose_strs:
    STR  8, 13, "DEFEAT"
    STR 12,  5, "EYES DESTROYED"
    STR 14,  5, "WAVE REACHED"
    STR 14, 22, "OF 33"
    .byte $FF

.include "gfx.s"
.include "chr.s"
