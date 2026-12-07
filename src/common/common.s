; Couch Plays demo carts - shared runtime (reset, NMI, pads, VRAM buffer).
; MIT licence, computermouth. Assemble with ca65; included by each cart.
;
; Each cart defines MIRRORING (0 = horizontal, 1 = vertical), a 32-byte
; `palette` table and a `main` entry point, then .includes this file.

PPUCTRL   = $2000
PPUMASK   = $2001
PPUSTATUS = $2002
OAMADDR   = $2003
PPUSCROLL = $2005
PPUADDR   = $2006
PPUDATA   = $2007
OAMDMA    = $4014
JOY1      = $4016
JOY2      = $4017

OAM       = $0200           ; shadow OAM, DMA'd every NMI
VBUF      = $0700           ; VRAM update buffer: [hi lo len data...]... $FF (<128 B)
ATTR      = $0780           ; shadow of the 64-byte attribute table
; Result block read by the Couch Plays web app (see RESULT-BLOCK.md). Nothing
; else may use $07F0-$07F7.
RESULT    = $07F0           ; 'C','L' magic
RES_OVER  = $07F2           ; 1 once the match winner is decided
RES_WIN   = $07F3           ; winning seat 0-3, $FF while none
RES_SCORE = $07F4           ; P1..P4 match score

BTN_A      = $80
BTN_B      = $40
BTN_SELECT = $20
BTN_START  = $10
BTN_UP     = $08
BTN_DOWN   = $04
BTN_LEFT   = $02
BTN_RIGHT  = $01

; Text block in the format the VRAM buffer and draw_str use.
.macro STR row, col, text
    .byte >($2000 + (row) * 32 + (col)), <($2000 + (row) * 32 + (col))
    .byte .strlen(text), text
.endmacro

.segment "HEADER"
    .byte "NES", $1A
    .byte 1                 ; 16KB PRG-ROM
    .byte 1                 ; 8KB CHR-ROM
    .byte MIRRORING         ; mapper 0, mirroring bit
    .byte 0, 0, 0, 0, 0, 0, 0, 0, 0

.segment "ZEROPAGE"
frame:      .res 1          ; incremented by every NMI
nmi_ready:  .res 1          ; main sets 1 when OAM/VBUF are ready for upload
ppuctrl_s:  .res 1
ppumask_s:  .res 1
vbuf_len:   .res 1
pad:        .res 4          ; current buttons, players 1-4 (A=$80 ... Right=$01)
pad_prev:   .res 4
pad_new:    .res 4          ; pressed this frame
sig1:       .res 1          ; Four Score signature bytes ($10 / $20 if present)
sig2:       .res 1
tmp0:       .res 1
tmp1:       .res 1
tmp2:       .res 1
tmp3:       .res 1
tmp4:       .res 1
tmp5:       .res 1
ptr:        .res 2
vaddr:      .res 2          ; lo, hi: target for vb_put1

.segment "CODE"

reset:
    sei
    cld
    ldx #$40
    stx $4017               ; disable APU frame IRQ
    ldx #$FF
    txs
    inx                     ; X = 0
    stx PPUCTRL
    stx PPUMASK
    stx $4010               ; no DMC IRQ
    bit PPUSTATUS
@vb1:
    bit PPUSTATUS
    bpl @vb1
    ; clear all 2KB of RAM (determinism: nothing depends on power-on state)
    lda #0
@clr:
    sta $0000,x
    sta $0100,x
    sta $0300,x
    sta $0400,x
    sta $0500,x
    sta $0600,x
    sta $0700,x
    inx
    bne @clr
    lda #$FF
@clroam:
    sta OAM,x               ; Y=$FF hides every sprite
    inx
    bne @clroam
    sta VBUF                ; empty update buffer
    sta RES_WIN             ; A = $FF: no winner yet
    lda #'C'
    sta RESULT
    lda #'L'
    sta RESULT+1
@vb2:
    bit PPUSTATUS
    bpl @vb2
    ; palette
    lda #$3F
    sta PPUADDR
    lda #$00
    sta PPUADDR
    ldx #0
@pal:
    lda palette,x
    sta PPUDATA
    inx
    cpx #32
    bne @pal
    lda #$0F
    sta $4015               ; enable pulse 1/2, triangle, noise
    lda #$80                ; NMI on, BG+sprites from pattern table 0, +1 incr
    sta ppuctrl_s
    sta PPUCTRL
    jmp main

nmi:
    pha
    txa
    pha
    tya
    pha
    inc frame
    lda nmi_ready
    beq @skip
    lda #0
    sta OAMADDR
    lda #>OAM
    sta OAMDMA
    jsr flush_vbuf
    lda #0
    sta nmi_ready
    lda ppumask_s
    sta PPUMASK
    lda ppuctrl_s
    sta PPUCTRL
    bit PPUSTATUS
    lda #0
    sta PPUSCROLL
    sta PPUSCROLL
@skip:
    pla
    tay
    pla
    tax
    pla
irq:
    rti

flush_vbuf:
    ldx #0
@next:
    lda VBUF,x
    bmi @done
    sta PPUADDR
    lda VBUF+1,x
    sta PPUADDR
    ldy VBUF+2,x
    inx
    inx
    inx
@cp:
    lda VBUF,x
    sta PPUDATA
    inx
    dey
    bne @cp
    beq @next
@done:
    lda #$FF
    sta VBUF
    lda #0
    sta vbuf_len
    rts

; Wait for the next NMI.
wait_frame:
    lda frame
@w:
    cmp frame
    beq @w
    rts

; Mark OAM/VBUF ready and wait for the NMI to upload them.
present:
    lda #1
    sta nmi_ready
    jmp wait_frame

; Turn rendering off at the next vblank so main can draw straight to VRAM.
rendering_off:
    jsr wait_frame
    lda #0
    sta ppumask_s
    sta PPUMASK
    lda #$FF
    sta VBUF
    lda #0
    sta vbuf_len
    rts

; Turn rendering back on (BG + sprites, incl. leftmost 8 px) at next NMI.
rendering_on:
    lda #$1E
    sta ppumask_s
    jmp present

; Standard controller read: strobe $4016, then 8 reads each of $4016/$4017
; (bit 0) for players 1/2, 8 more for players 3/4 and 8 for the Four Score
; signature. Without a Four Score, players 3/4 read as zero.
read_pads:
    ldx #3
@prev:
    lda pad,x
    sta pad_prev,x
    dex
    bpl @prev
    lda #1
    sta JOY1
    lda #0
    sta JOY1
    ldx #8
@p12:
    lda JOY1
    and #1
    lsr a
    rol pad+0
    lda JOY2
    and #1
    lsr a
    rol pad+1
    dex
    bne @p12
    ldx #8
@p34:
    lda JOY1
    and #1
    lsr a
    rol pad+2
    lda JOY2
    and #1
    lsr a
    rol pad+3
    dex
    bne @p34
    ldx #8
@sig:
    lda JOY1
    and #1
    lsr a
    rol sig1
    lda JOY2
    and #1
    lsr a
    rol sig2
    dex
    bne @sig
    jsr four_score_present
    bcs @have4
    lda #0
    sta pad+2
    sta pad+3
@have4:
    ldx #3
@new:
    lda pad_prev,x
    eor #$FF
    and pad,x
    sta pad_new,x
    dex
    bpl @new
    rts

; Carry set if a Four Score signature was seen on the last read.
four_score_present:
    clc
    lda sig1
    cmp #$10
    bne @no
    lda sig2
    cmp #$20
    bne @no
    sec
    rts
@no:
    clc
    rts

; Append one tile (A) at address vaddr to the VRAM buffer.
vb_put1:
    pha
    ldx vbuf_len
    lda vaddr+1
    sta VBUF,x
    lda vaddr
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

; Append the STR block at (ptr) to the VRAM buffer.
vb_str:
    ldx vbuf_len
    ldy #0
    lda (ptr),y
    sta VBUF,x
    inx
    iny
    lda (ptr),y
    sta VBUF,x
    inx
    iny
    lda (ptr),y
    sta VBUF,x
    sta tmp0
    inx
    iny
@l:
    lda (ptr),y
    sta VBUF,x
    inx
    iny
    dec tmp0
    bne @l
    lda #$FF
    sta VBUF,x
    stx vbuf_len
    rts

; Write the STR block at (ptr) straight to VRAM (rendering must be off).
draw_str:
    ldy #0
    lda (ptr),y
    sta PPUADDR
    iny
    lda (ptr),y
    sta PPUADDR
    iny
    lda (ptr),y
    sta tmp0
    iny
@l:
    lda (ptr),y
    sta PPUDATA
    iny
    dec tmp0
    bne @l
    rts

; Draw a list of STR blocks at (ptr), terminated by a $FF byte.
draw_strs:
    ldy #0
    lda (ptr),y
    cmp #$FF
    beq @done
    jsr draw_str
    ; advance ptr by Y (header + text length)
    tya
    clc
    adc ptr
    sta ptr
    bcc draw_strs
    inc ptr+1
    bne draw_strs
@done:
    rts

; Fill both nametable 0 and its attributes with tile A (rendering off).
clear_nametable:
    ldx #$20
    stx PPUADDR
    ldx #$00
    stx PPUADDR
    ldy #4
@outer:
    ldx #0
@inner:
    sta PPUDATA
    inx
    bne @inner
    dey
    bne @outer
    ; attributes (last 64 bytes) back to palette 0
    ldx #$23
    stx PPUADDR
    ldx #$C0
    stx PPUADDR
    lda #0
    ldx #64
@attr:
    sta PPUDATA
    dex
    bne @attr
    rts

; Clear the result block (keeps the magic): no game over, no winner, 0-0.
result_reset:
    lda #0
    sta RES_OVER
    sta RES_SCORE
    sta RES_SCORE+1
    sta RES_SCORE+2
    sta RES_SCORE+3
    lda #$FF
    sta RES_WIN
    rts

; Copy the 64-byte attribute table at (ptr) to ATTR (rendering off; does not
; write VRAM, call write_attrs after any edits).
load_attrs:
    ldy #63
@l:
    lda (ptr),y
    sta ATTR,y
    dey
    bpl @l
    rts

; Write ATTR to the nametable 0 attribute table (rendering off).
write_attrs:
    lda #$23
    sta PPUADDR
    lda #$C0
    sta PPUADDR
    ldx #0
@l:
    lda ATTR,x
    sta PPUDATA
    inx
    cpx #64
    bne @l
    rts

; Queue attribute byte X (0-63) from ATTR for upload.
vb_attr:
    txa
    ora #$C0
    sta vaddr
    lda #$23
    sta vaddr+1
    lda ATTR,x
    jmp vb_put1

; Queue a string of tmp1 bytes from ATTR+X to $23C0+X.
vb_attr_run:
    stx tmp0
    ldy vbuf_len
    lda #$23
    sta VBUF,y
    txa
    ora #$C0
    sta VBUF+1,y
    lda tmp1
    sta VBUF+2,y
    iny
    iny
    iny
@l:
    lda ATTR,x
    sta VBUF,y
    iny
    inx
    dec tmp1
    bne @l
    lda #$FF
    sta VBUF,y
    sty vbuf_len
    rts

; Write one 32-tile row from a 5-byte template at (ptr):
; [col 0, col 1, cols 2-29 fill, col 30, col 31]. PPUADDR must be set.
draw_row:
    ldy #0
    lda (ptr),y
    sta PPUDATA
    iny
    lda (ptr),y
    sta PPUDATA
    iny
    lda (ptr),y
    ldx #28
@f:
    sta PPUDATA
    dex
    bne @f
    iny
    lda (ptr),y
    sta PPUDATA
    iny
    lda (ptr),y
    sta PPUDATA
    rts

; Short square-wave beep: A = period low byte, X = $4003 value
; (length index in bits 7-3, period high bits in 2-0).
beep:
    pha
    lda #$9F                ; duty 50%, constant volume 15
    sta $4000
    lda #$08                ; sweep off
    sta $4001
    pla
    sta $4002
    stx $4003
    rts

.segment "VECTORS"
    .word nmi, reset, irq
