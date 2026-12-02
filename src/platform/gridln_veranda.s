; gridln_veranda.s -- the grid lines (View > Grid lines, ui/screen.h's
; scr_glines) in Veranda's 640 x 480 1 bpp bitmap, in OVL_FAR's bank
; (overlay 16) with ui/grid_rows.c, which calls it.
;
; void __fastcall__ gl_row(uint8_t y): the dots of the grid's row y's cells
; (card row y + TOPROW), after the row's cells are drawn: over the cards
; of grid_rows.c's layout (lay_n columns from card lay_x[0], lay_w[i]
; cards each, side by side):
;   - every card's bottom pixel row (7): pixels 2 and 6 ($22), the line
;     under the cells (SCREEN_G_B);
;   - pixel column 0 of each column's first card, rows 2 and 6, the line
;     between two columns (SCREEN_G_L); the same pixels of every other card
;     cleared: no glyph of the ROM's ISO font ($20-$7F, bold or not: bold
;     only adds pixels to the right) has a pixel there, so a column's old
;     line goes when the columns move without the card being drawn again.
; One dot in four pixels, in the ink: Veranda's bitmap has one ink colour
; and a paper colour per card (the colour map, DECISIONS V30), so a pale
; line is the ink spread thin. A cell's borders (border_veranda.s) are
; drawn before, with its text; the dots only add pixels where they are.
; The rows' pixel rows straight in VRAM through VERA's two data ports:
; port 0 reads, port 1 writes the same byte (increment 1); the interrupt
; puts both ports' addresses back (Veranda's irq.s). Lines off: nothing
; (gl_check has the cells drawn again whole to take the dots away).
;
; The work a row: none if no card of it was drawn (shadow_veranda.s's
; scr_drew: the shadow found it as it was) and nothing moved the dots; the
; bottom row's pass and each column's first card's two dots if some were
; (a card drawn is drawn whole: its column 0 is clear); all three passes
; (scr_glfull) when the dots are to be drawn again everywhere: the screen
; cleared (scr_reset), the lines turned on, or the columns laid out
; otherwise than at the last layout (gl_check: their first card, count
; and widths, summed as Fletcher's checksum does) -- until the next whole
; grid's redraw (grid_rows.c's far_grid) has done it.

.export _gl_row, _gl_check
.import _lay_n, _lay_x, _lay_w, _scr_glines, _scr_sbank, _scr_drew, _scr_glfull
.import _bankmem_set, pusha, pushax

VADDRL = $9F20
VADDRM = $9F21
VADDRH = $9F22
VDATA0 = $9F23
VDATA1 = $9F24
VCTRL  = $9F25

TOPROW = 3                      ; the grid's row y is card row y + 3
ROW_GRID0 = 3                   ; grid_priv.h: the first data row

.segment "OVL16BSS"
base:	.res 2                  ; the row's first cell card's pixel row 0
gad:	.res 2                  ; a column's first card's pixel row 2
gi:	.res 1                  ; the pass (its table offset)
gl_was:	.res 1                  ; scr_glines at the last gl_check
sig:	.res 2                  ; the layout's checksum at the last gl_check
sa:	.res 1                  ; (this one's)
sb:	.res 1

.segment "OVL16RO"
; each pass: the pixel row's offset (80 bytes a pixel row), then a
; column's first card's OR, the other cards' AND and OR
passes:	.word 6 * 80
	.byte $80, $7F, $00
	.word 2 * 80
	.byte $80, $7F, $00
	.word 7 * 80
	.byte $22, $FF, $22

.segment "OVERLAY16"

; void gl_check(void) (grid_rows.c's layout, before the rows are drawn):
; the dots to be drawn everywhere if the columns moved or the lines came
; on; the lines turned off since the last call: the cells' cards (the
; grid's rows from its first data row down) in the screen's shadow made
; 0, which no glyph is, so each is drawn again whole and its dots go
_gl_check:
	lda _lay_x              ; the layout's checksum: its first card, its
	sta sa                  ; count, its widths
	lda _lay_n
	sta sb
	ldy #0
@s:	cpy _lay_n
	beq @d
	lda sa
	clc
	adc _lay_w,y
	sta sa
	clc
	adc sb
	sta sb
	iny
	bra @s
@d:	lda sa
	cmp sig
	bne @new
	lda sb
	cmp sig+1
	beq @old
@new:	lda sa
	sta sig
	lda sb
	sta sig+1
	inc _scr_glfull
@old:	ldx _scr_glines
	lda gl_was
	stx gl_was
	bne @on
	txa
	beq ret                 ; off, off
	inc _scr_glfull         ; turned on: every row's dots
	rts
@on:	txa
	bne ret                 ; on, on
	lda _scr_sbank          ; turned off
	beq ret                 ; (no shadow: every card is drawn anyway)
	jsr pusha               ; bankmem_set(bank, 80 * ROW_GRID0, 0, ...)
	lda #<(80 * ROW_GRID0)
	ldx #>(80 * ROW_GRID0)
	jsr pushax
	lda #0
	jsr pusha
	lda #<(80 * (57 - ROW_GRID0))
	ldx #>(80 * (57 - ROW_GRID0))
	jmp _bankmem_set
ret:	rts

; void __fastcall__ gl_row(uint8_t y): the dots of the grid's row y's
; cells, after they are drawn
_gl_row:
	ldx _scr_glines
	beq ret
	ldx _lay_n
	beq ret
	ldx _scr_drew
	stz _scr_drew
	ldy _scr_glfull
	bne go
	cpx #0
	beq ret                 ; nothing drawn, nothing moved: as it was
go:	clc
	adc #TOPROW             ; card row Y (< 64): its pixel row 0 at Y * 640:
	tax                     ; the high byte 2 Y + Y / 2, the low (Y & 1) * 128
	lsr a
	sta base+1
	lda #0
	ror a
	adc _lay_x              ; + the first cell card (c clear: < 128)
	sta base
	txa
	asl a
	adc base+1
	sta base+1
	ldx #10                 ; the passes: row 7, then rows 2 and 6
pass:	stx gi
	lda passes+2,x          ; the masks into the loop's operands
	sta or1+1
	lda passes+3,x
	sta and2+1
	lda passes+4,x
	sta or2+1
	ldy #1                  ; port 1, then port 0: the byte, increment 1
port:	sty VCTRL
	lda passes,x
	clc
	adc base
	sta VADDRL
	lda passes+1,x
	adc base+1
	sta VADDRM
	lda #$10                ; (VRAM bank 0)
	sta VADDRH
	dey
	bpl port
	ldy #0
col:	ldx _lay_w,y            ; (at least 1)
	lda VDATA0
or1:	ora #$00
	sta VDATA1
	dex
	beq next
card:	lda VDATA0
and2:	and #$FF
or2:	ora #$00
	sta VDATA1
	dex
	bne card
next:	iny
	cpy _lay_n
	bne col
	lda _scr_glfull
	beq edges               ; drawn cards only: the columns' first cards
	lda gi
	sec
	sbc #5
	tax
	bcs pass
	rts

; each column's first card: pixel 0 of rows 2 and 6 (the other cards
; drawn have none there)
edges:	lda base
	clc
	adc #<(2 * 80)
	sta gad
	lda base+1
	adc #>(2 * 80)
	sta gad+1
	ldy #0
@e:	ldx #1                  ; port 1, then port 0: row 2, increment 320
@p:	stx VCTRL
	lda gad
	sta VADDRL
	lda gad+1
	sta VADDRM
	lda #$E0                ; (increment 320: four pixel rows)
	sta VADDRH
	dex
	bpl @p
	lda VDATA0
	ora #$80
	sta VDATA1
	lda VDATA0              ; row 6
	ora #$80
	sta VDATA1
	lda gad                 ; the next column's first card
	clc
	adc _lay_w,y
	sta gad
	bcc @n
	inc gad+1
@n:	iny
	cpy _lay_n
	bne @e
	rts
