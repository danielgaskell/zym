; Copyright 2026 Daniel E. Gaskell
;
; Permission is hereby granted, free of charge, to any person obtaining a copy of
; this software and associated documentation files (the "Software"), to deal in
; the Software without restriction, including without limitation the rights to
; use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies
; of the Software, and to permit persons to whom the Software is furnished to do
; so, subject to the following conditions:
; 
; The above copyright notice and this permission notice shall be included in all
; copies or substantial portions of the Software.
; 
; THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
; IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS
; FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR
; COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER
; IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN
; CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.

.z80
.abs
org 1024

; ==============================================================================
; CONSTANTS
; ==============================================================================

CACHECOUNT		equ 16				; 4KB of cache -> 16 cache blocks
BUFFER			equ 0x2000			; 256-byte buffer
OPTABLES		equ 0x2100			; (both bytes) operand tables
OPLOW			equ 0x21			; (high byte) operand table low bytes
GLOBALS			equ 0x23			; (high byte) offline globals
GLOBALSFULL		equ 0x2300			; (both bytes) offline globals
STACK			equ 0x2500			; 2KB of stack
STACKEND		equ 0x2D			; (high byte) end of stack
BASE			equ 0x2D			; (high byte) start of Z-machine memory
BASEFULL        equ 0x2D00			; (both bytes) start of Z-machine memory
CACHEBASE		equ 0xED			; (high byte) start of cache
MSGBUF			equ 0xFE00			; transfer message buffer (start of stack area)

; return codes
RPRINT			equ 1
RSAVE			equ 2
RRESTORE		equ 3
RRESTART		equ 4
RQUIT			equ 5
RIRESTORE		equ 6
RSTATUS			equ 7
RREAD			equ 8
RHLIGHT			equ 9
RCOLOR          equ 10
RSTREAM			equ 11
RINPUT			equ 12
RSPLIT			equ 13
RCLEAR			equ 14
RSCREEN			equ 15
RERASE			equ 16
RCURSET			equ 17
RSCORE			equ 18
ROVERFLOW		equ 19
RISAVE			equ 20
RBUFOUT			equ 21
RTCOLOR			equ 22

; ==============================================================================
; ENTRY HOOKS (start at 0x0400)
; ==============================================================================
                nop                 ; to avoid WinApe bug???
				ld (entrystack),sp
_opparse:		call opparse		; destination modified by reenterable opcodes
				jp nc,_opparse
				jp #0xFF00
_patch:			jp patch

; ==============================================================================
; MACHINE DATA
; ==============================================================================
scorenotify:	.byte 1				; bit 0 = notify on score change, bit 1 = assert piracy
bankraw:		.byte 0				; Z-machine memory bank
bank:			.byte 0				; Z-machine memory bank << 4
fd:				.byte 0				; story file handle
procid:			.byte 0             ; game thread process ID
bankaddrs:		.ds 128				; banked 16K blocks: 2 bytes address + 2 byte bank (2nd unused)
cacheaddr:		.word 0,0			; address being considered for caching (24-bit but readable as long)
cachepages:		.ds CACHECOUNT*3	; cached pages: 2 high bytes of Z-address + 1 byte age - MUST NOT CROSS PAGE BOUNDARY!
cacheend:
temp:           .word 0             ; scratch
; --- savegame values begin here ---
pc:				.word 0,0			; PC Z-address (24-bit but readable as long)
stackp:			.word STACK			; stack pointer (note: grows up, not down! makes locals easier)
frame:          .word STACK         ; frame pointer
cursorx:        .byte 0             ; cursor X
cursory:        .byte 0             ; cursor Y
rndseed:		.word 441			; random number seed
stream1:		.byte 1				; stream 1 on
stream3i:		.word 0				; stream 3 address index
stream3start:	.ds 17*2			; stream 3 buffer starts
stream3end:		.ds 17*2			; stream 3 buffer ends
oldscore:		.word 0				; old score - for notification
; --- savegame values end here ---
lastread:		.byte 0,0			; last read from a cached page (shortcut): 1 byte Z-page, 1 byte cached page
entrystack:		.word 0				; SP on entry to this bank (for early returns)

; ==============================================================================
; INSTRUCTION PARSING
; ==============================================================================

opcount:		.word 0				; operand count (readable as word)
operands:		.ds 16				; array of parsed operand values (2 bytes per value) - MUST NOT CROSS PAGE BOUNDARY!

; === READ AND PARSE INSTRUCTION ===
opparse:
	call pcbyte
	ld l,a			;4 = 37
	ld h,OPLOW		;7
	ld e,(hl)		;7
	inc h			;4
	ld d,(hl)		;7
	ex de,hl		;4
	jp (hl)			;4

; === EXT PARSING ===
opext:
	call pcbyte
	cp 16
	jp nc,nopvar	; treat EXT > 15 as NOP (not relevant/implemented)
	ld b,0			;7
	rlca			;4
	ld c,a			;4
	ld hl,opexttable;10
	add hl,bc		;11
	ld e,(hl)		;7
	inc hl			;10
	ld d,(hl)		;7
	ex de,hl		;4
	jp (hl)			;4
opexttable:
	.word saveext		; EXT:0 = SAVE
	.word restoreext	; EXT:1 = RESTORE
	.word shiftext		; EXT:2 = SHIFT
	.word ashiftext		; EXT:3 = ASHIFT
	.word fontext		; EXT:4 = FONT
	.word i6fclass		; EXT:5 = DISPLAY (v6) [used for I6 first_class acceleration]
	.word i6occl		; EXT:6 = PICINF (v6)  [used for I6 OC__Cl acceleration]
	.word i6spaces		; EXT:7 = DCLEAR (v6)  [used for I6 spaces acceleration]
	.word i6ucomp		; EXT:8 = MARGIN (v6)  [used for I6 Unsigned__Compare]
	.word isaveext		; EXT:9 = ISAVE
	.word irestoreext	; EXT:10 = IRESTORE
	.word printuext		; EXT:11 = PRINTU
	.word checkuext		; EXT:12 = CHECKU
	.word tcolorext     ; EXT:13 = set_true_colour
	.word i6rapr        ; EXT:14 [used for I6 RA__Pr acceleration]
	.word i6zregion     ; EXT:15 [used for I6 Z__Region acceleration]

; NOPs
nop0:
	xor a
	ret
nop2:
	call pcbyte
	call pcbyte
	xor a
	ret
nopvar:
	call parseops
	xor a
	ret
	
; ==============================================================================
; PARSING/FLOW FUNCTIONS
; ==============================================================================

; Given A = 1OP opcode, parse the operand into HL.
; (This is the compact fallback case for opcodes that are not worth unrolling.)
; Destroys AF, BC, DE, HL.
op1hl:
	and 0x30
	jp z,op1hll
	cp 0x10
	jp z,op1hls
op1hlv:
	call pcbyte
	call varaddrpop
	ld e,(hl)
	inc hl
	ld d,(hl)
	ex de,hl
	ret
op1hll:
	call pcbyte
	ld d,a
	call pcbyte
	ld e,a
	ex de,hl
	ret
op1hls:
	call pcbyte
	ld h,0
	ld l,a
	ret

; Given A = 2OP opcode, parse operand 1 into HL and operand 2 into BC.
; (This is the compact fallback case for opcodes that are not worth unrolling.)
; Destroys AF, BC, DE, HL.
op2hlbc:
	and 0x60
	jr z,op2hlbcss
	cp 0x40
	jp z,op2hlbcvs
	cp 0x20
	jp z,op2hlbcsv
op2hlbcvv:
	call getvar
	push bc
	call getvar
	pop hl
	ret
op2hlbcsv:
	call pcbyte
	ld h,0
	ld l,a
	push hl
	call getvar
	pop hl
	ret
op2hlbcss:
	call pcbyte
	ld h,0
	ld l,a
	push hl
	call pcbyte
	pop hl
	ld b,0
	ld c,a
	ret
op2hlbcvs:
	call getvar
	push bc
	call pcbyte
	ld b,0
	ld c,a
	pop hl
	ret
	
; Given A = VAR form of a 2OP opcode, parse operand 1 into HL and operand 2 into BC.
; (This is the compact fallback case for opcodes that are not worth unrolling.)
; Destroys AF, BC, DE, HL.
varhlbc:
	call parseops
	ld hl,(operands)
	ld bc,(operands+2)
	ret

; Parses variable operands -> operands[], opcount.
; On exit C = opcount, DE = address in operands[] after last operand.
; Destroys AF, BC, DE, HL
parseops:
	call pcbyte
	ld de,operands
	ld c,0				; C = operand count
parseops2:				; alternate entry point where A = type byte, DE = operand write, C = existing operand count
	cpl					; operate on NOT version of type byte so 11 (00) is loaded on shift
	ld b,a
parseopsloop:
	ld a,b
	sla b
	sla b
	and 0xC0
	jr z,parseopsdone	; 11 (00) = finished
	jp m,parseopsconst	; high bit set (constant)
	; fall through
parseopsv:				; 10 (01) = variable
	call pcbyte
	call varaddrpop
	inc c				; doing this before LDI keeps the decrement from ever wrapping into B
	inc c
	inc c
	ldi
	ldi
	jp parseopsloop
parseopsconst:
	jp pe,parseopsl
	; fall through
parseopss:				; 01 (10) = small constant
	call pcbyte
	ld (de),a
	inc e
	xor a
	ld (de),a
	inc e
	inc c
	jp parseopsloop
parseopsl:
	call pcbyte			; 00 (11) = long constant
	inc e
	ld (de),a
	call pcbyte
	dec e
	ld (de),a
	inc e
	inc e
	inc c
	jp parseopsloop
parseopsdone:
	ld (opcount),bc
	ret

; Implements the Z-machine branch logic, given A = condition (zero/nonzero).
; The most common opcodes are mostly branch instructions, so optimize well!
; Destroys AF, BC, DE, HL.
branch:
	add a,255		; standardize A = FF or A = 00, matching carry
	sbc a,a
	ld b,a
branch2:			; alternate entry point where condition = B = FF or 00
	call pcbyte
	ld c,a
	xor b
	jp m,branchno
	ld a,c
	bit 6,a
	jr z,branchyes2
branchyes1:
	and 0x3F
	cp 2
	jr c,branchret	; rtrue or rfalse
	sub 2
	ld d,0
	ld e,a
	jp branchadd
branchret:
	or a
	jp z,rfalse		; 0 = RFALSE
	jp rtrue		; 1 = RTRUE
branchyes2:
	and 0x3F
	cp 0x20			; negative?
	jr c,branchsignskip
	or 0xC0			; if yes, sign-extend to 8 bits
branchsignskip:
	ld d,a
	call pcbyte
	ld e,a
	ld a,d
	or a
	jr nz,branchoffset
	ld a,e
	cp 2
	jr c,branchret
branchoffset:
	dec de
	dec de
branchadd:
	ld hl,(pc)
	ld b,h
	add hl,de
	ld (pc),hl
	ld a,(pc+2)
	ld c,a
	adc a,0
	bit 7,d
	jr z,branchnodec
	dec a
branchnodec:
	ld (pc+2),a
	xor c
	jr nz,branchupdate
	ld a,h
	xor b
	jr nz,branchupdate
branchdone:
	xor a
	ret
branchupdate:
	call pcupdate
	xor a
	ret
branchno:
	bit 6,c
	jp nz,branchdone
	call pcbyte		; throw away 2nd byte
	jp branchdone

; Return HL from a routine.
return:
	push hl
	ld hl,(frame)
	dec hl			; throw away opcount
	dec hl			; pop PC
	ld de,pc+2
	ldd
	ldd
	ldd
	ld de,frame+1	; pop frame
	ldd
	ldd
	ld a,(hl)
	ld (stackp),hl
	pop bc
	rrca
	jp nc,pcupdate	; if not storing, we're done
	call pcupdate	; otherwise, store BC
	jp store
	
; Given a variable number in A, return Z80 memory address of variable -> HL
; Destroys AF, HL
varaddr:
	or a
	jp z,varaddrstack
varaddr2:
	cp 16
	jp c,varaddrlocal
varaddrglobal:
	sla a
	ld l,a
	ld h,GLOBALS
	ret nc
	inc h
	ret
varaddrstack:
	; top of stack
	ld hl,(stackp)
	dec hl
	dec hl
	ret
varaddrlocal:
	ld hl,(frame)
	dec a
	add a,a
	add a,l
	ld l,a
	ret nc
	inc h
	ret
	
; Alternate entry point for varaddr: if variable is stack, pop it.
varaddrpop:
	or a
	jp z,varaddrpopstack
	cp 16
	jp c,varaddrlocal
	jp varaddrglobal
varaddrpopstack:
	; top of stack
	ld hl,(stackp)
	dec hl
	dec hl
	ld (stackp),hl
	ret ; NC here
	
; Gets *pc++ as a variable -> BC.
; Destroys AF, BC, HL.
getvar:
	call pcbyte
getvar2:			; alternate entry where A = variable
	call varaddrpop
	ld c,(hl)
	inc hl
	ld b,(hl)
	ret
	
; ==============================================================================
; DATA MANAGEMENT
; ==============================================================================

; Pops the top value off of Z-stack and returns as DE.
; Destroys AF, DE, HL. On exit, HL = stackp.
popstack:
	ld hl,(stackp)
	dec hl
	ld d,(hl)
	dec hl
	ld e,(hl)
	ld (stackp),hl
	ret
	
; Pushes BC to Z-stack.
; Destroys AF, HL. On exit, HL = stackp.
pushstack:
	ld hl,(stackp)
	ld (hl),c
	inc hl
	ld (hl),b
	inc hl
	ld (stackp),hl
	ld a,h
	cp STACKEND
	ret c
	jp overflow

; Pops PC from Z-stack (little-endian).
; Destroys BC, DE, HL. On exit, DE = stackp.
poppc:
	ld hl,(stackp)
	dec hl
	ld de,pc+2
	ldd
	ldd
	ldd
	inc hl
	ld (stackp),hl
	jp pcupdate
	
; Pushes PC to Z-stack (little-endian).
; Destroys BC, DE, HL. On exit, DE = stackp.
pushpc:
	ld de,(stackp)
	ld hl,pc
	ldi
	ldi
	ldi
	ld (stackp),de
	ld a,d
	cp STACKEND
	ret c
	jp overflow
	
; Stores BC to location specified by *pc++.
; Destroys AF, BC, DE, HL.
storehl:			; alternate entry point for storing HL
	ld b,h
	ld c,l
store:
	call pcbyte
store2:				; alternate entry point where A = variable
	or a
	jp z,storestack	; variable 0 = push to top of stack
	call varaddr2
	ld (hl),c
	inc hl
	ld (hl),b
	xor a
	ret
storestack:
	call pushstack
	xor a
	ret

; shortcuts to save space
store0:
	ld bc,0
	jp store
store1:
	ld bc,1
	jp store
storede:
	ld b,d
	ld c,e
	jp store
storea:
	ld b,0
	ld c,a
	jp store
	
branch1:
	ld b,0xFF
	jp branch2
branch0:
	ld b,0
	jp branch2

; ==============================================================================
; UTILITY FUNCTIONS
; ==============================================================================

; Unpacks the packed address in HL -> A,H,L.
; Destroys AF, HL.
; Patched to insert a RET after the shifts required by the Z-machine version.
unpack:
	xor a
	sla l
	rl h
	rla
	sla l
	rl h
	rla
	sla l
	rl h
	rla
	ret
	
; Copy B bytes of data from HL (Z-address) to DE (Z80-address), with proper
; treatment of banked memory.
; Destroys AF, BC. On exit, HL = byte after read and DE = byte after write.
copyfrom:
	ld a,h
	cp 191
	jp nc,copyfrom1
copyfrom0:				; low memory, fast LDIR
	ld a,BASE
	add a,h
	ld h,a
	ld c,b
	ld b,0
	ldir
	ld a,h				; (so HL = Z-address on exit)
	sub BASE
	ld h,a
	ret
copyfrom1:				; potentially includes banked memory, manual copy.
	push hl
	call getbyte
	pop hl
	ld (de),a
	inc hl
	inc de
	djnz copyfrom1
	ret
	
; Render HL as a signed decimal number to the buffer at DE.
; On exit, DE = the byte after the number (not zero-terminated).
; Destroys AF, B, DE, HL.
printn:
    bit 7,h				; check sign
    jr z,printn0
	; add - prefix
	ld a,45
	ld (de),a
    inc de
	; negate HL
	xor a
	sub l
	ld l,a
	ld a,0
	sbc a,h
	ld h,a
	; convert to digits
printn0:
	ld b,0
printn1:
	call div10
	push af
	inc b
	ld a,h
	or l
	jr nz,printn1
printn2:
	pop af
	or 48
	ld (de),a
	inc de
	djnz printn2
	ret
	
; HL/10 -> HL, remainder in A.
; Destroys HL, A.
div10:
	push bc
	ld bc,#0x0D0A
	xor a
	add hl,hl
	rla
	add hl,hl
	rla
	add hl,hl
	rla
div10a:
	add hl,hl
	rla
	cp c
	jr c,div10b
	sub c
	inc l
div10b:
	djnz div10a
	pop bc
	ret

; Performs DE = HL/BC (signed). Remainder is returned in HL.
; Destroys AF, BC, DE, HL.
divhlbc:
	ld a,h
	xor b
	push af
	xor b
	jp p,div1
	xor a			;negate HL
	sub l
	ld l,a
	sbc a,a
	sub h
	ld h,a
div1:
    bit 7,b
    jr z,div2
    xor a
    sub c
    ld c,a
    sbc a,a
    sub b
    ld b,a
div2:
    ld a,16
    ld de,0
    ex de,hl
    jp div5
div3:
	add hl,bc
div4:
	dec a
	jr z,div6
div5:
	sla e
	rl d
	adc hl,hl
	sbc hl,bc
	jr c,div3
	inc e
	jp div4
div6:
	pop af
	ret p
	xor a
	sub e
	ld e,a
	sbc a,a
	sub d
	ld d,a
	ret
	
; throw a stack overflow
overflow:
	ld sp,(entrystack)
	ld l,ROVERFLOW
	jp 0xFF00
	
; ==============================================================================
; INSTRUCTIONS
; ==============================================================================

; 0OP:0 = RTRUE
rtrue:
	ld hl,1
	jp return

; 0OP:1 = RFALSE
rfalse:
	ld hl,0
	jp return

; 0OP:2 = PRINTI
printi:
	ld hl,opparse
	ld (_opparse+1),hl
	ld de,BUFFER
	call zscii
	jp nc,print			;interrupted?
	ld hl,printi
	ld (_opparse+1),hl
	jp print

; 0OP:3 = PRINTR
printr:
	ld hl,opparse
	ld (_opparse+1),hl
	ld de,BUFFER
	call zscii
	jp c,printrint		;interrupted?
	ld a,13
	ld (de),a
	inc de
	xor a
	ld (de),a
	call rtrue
	jp print
printrint:
	ld hl,printr
	ld (_opparse+1),hl
	jp print

; 0OP:5 = SAVE
save:
	ld hl,save1
	ld (_opparse+1),hl
	ld hl,pc			;copy offline game state to BUFFER
	ld de,BUFFER
	ld bc,lastread-pc
	ldir
	ld l,RSAVE
	scf
	ret
save1:
	ld hl,opparse
	ld (_opparse+1),hl
savepatch:
	ld b,d				;patched to ld a,e: jp branch in v3
	ld c,e
	jp store

; 0OP:6 = RESTORE
restore:
	ld hl,restore1
	ld (_opparse+1),hl
	ld l,RRESTORE
	scf
	ret
restore1:
	ld hl,opparse
	ld (_opparse+1),hl
	ld bc,0
	xor a
	rl e
	jp z,restorepatch	;restore failed
	; restore succeeded, clean up state
	ld hl,BUFFER		;copy offline game state from BUFFER
	ld de,pc
	ld bc,lastread-pc
	ldir
	ld hl,cacheaddr		;erase cacheaddr
	ld (hl),0
	ld de,cacheaddr+1
	ld bc,cacheend-cacheaddr-1
	ldir
	ld hl,0				;erase lastread
	ld (lastread),hl
	ld hl,(pc)			;update pc
	call pcupdate
	ld bc,2
	ld a,1
	; fall through
restorepatch:
	jp store			;patched to jp branch in v3

; 0OP:7 = RESTART
restart:
	ld l,RRESTART
	scf
	ret

; 0OP:8 = RSTACK
rstack:
	call popstack
	ex de,hl
	jp return
	
; 0OP:9 = CATCH (v5+)
catch:
	ld bc,(frame)
	jp store

; 0OP:9 = FSTACK (v3-4)
fstack:
	call popstack
	xor a
	ret

; 0OP:10 = QUIT
quit:
	ld l,RQUIT
	scf
	ret

; 0OP:11 = CRLF
crlf:
	ld a,13
	ld (BUFFER),a
	xor a
	ld (BUFFER+1),a
	jp print

; 0OP:15 = ORIGINAL?
originalq:
	ld a,(scorenotify)
	and 2
	xor 2
	jp branch

; 1OP:0 = ZERO?
; This is the most common opcode in later I6 and early I7 games - the ZERO? V
; form (0xA0) is 10% of all opcodes run in Savoir-Faire and Bronze.
zeroqs:
	call pcbyte
	sub 1			;logical NOT
	sbc a,a
	ld b,a
	jp branch2
zeroql:
	call pcbyte
	ld b,a
	call pcbyte
	or b
	sub 1			;logical NOT
	sbc a,a
	ld b,a
	jp branch2
zeroqv:
	call pcbyte
	call varaddrpop
	ld a,(hl)
	inc hl
	or (hl)
	sub 1			;logical NOT
	sbc a,a
	ld b,a
	jp branch2

; 1OP:1 = NEXT?
nextqs:
nextql:
nextqv:
	call op1hl
	ex de,hl
	call sibling
	push bc
	call store
	pop bc
	ld a,b
	or c
	jp branch

; 1OP:2 = FIRST?
firstqs:
firstql:
firstqv:
	call op1hl
	ex de,hl
	call child
	push bc
	call store
	pop bc
	ld a,b
	or c
	jp branch

; 1OP:3 = LOC
locs:
locl:
locv:
	call op1hl
	ex de,hl
	call parent
	jp store
	
; 1OP:4 = PTSIZE (v4+ version)
; (overwritten with ptsize3 in v3)
ptsizes:
ptsizel:
ptsizev:
	call op1hl
	ld a,h
	or l
	jp z,store0
	dec hl
	push hl
	call getbyte
	pop hl
	bit 7,a
	jp z,ptsize1		;2-byte size = high bit set
	dec hl
ptsize1:
	ld c,a
	call proplen
	jp store
	
; 1OP:5 = INC
; The INC S form (0x95) is the third most common opcode in I6 games
; (about 8% of all opcodes run).
incl:
incv:
	call op1hl
	ld a,l
	call varaddr
	jp incstore
incs:
	call pcbyte
	call varaddr
incstore:
	ld e,(hl)
	inc hl
	ld d,(hl)
	inc de
	ld (hl),d
	dec hl
	ld (hl),e
	xor a
	ret

; 1OP:6 = DEC
decl:
decv:
	call op1hl
	ld a,l
	call varaddr
	jp decstore
decs:
	call pcbyte
	call varaddr
decstore:
	ld e,(hl)
	inc hl
	ld d,(hl)
	dec de
	ld (hl),d
	dec hl
	ld (hl),e
	xor a
	ret
	
; 1OP:7 = PRINTB
printbs:
printbl:
printbv:
	call op1hl
	push hl
	call pushpc
	pop hl
	ld (pc),hl
	xor a
	ld (pc+2),a
	call pcupdate
printbstart:
	ld hl,opparse
	ld (_opparse+1),hl
	ld de,BUFFER
	call zscii
	jr c,printbint			;interrupted?
	call poppc
	jp print
printbint:
	ld hl,printbstart
	ld (_opparse+1),hl
	jp print

; 1OP:9 = REMOVE
removes:
removel:
removev:
	call op1hl
	push hl
	ex de,hl
	call detach
	pop de
	push de
	ld bc,0
	call setsibling
	pop de
	ld bc,0
	call setparent
	xor a
	ret

; 1OP:10 = PRINTD
printds:
printdl:
printdv:
	call op1hl
	push hl
	call pushpc
	pop de
	call objaddr
	call propaddr
	ld hl,1
	add hl,bc
	ld (pc),hl
	xor a
	ld (pc+2),a
	call pcupdate
printdstart:
	ld hl,opparse
	ld (_opparse+1),hl
	ld de,BUFFER
	call zscii
	jr c,printdint			;interrupted?
	call poppc
	jp print
printdint:
	ld hl,printdstart
	ld (_opparse+1),hl
	jp print

; 1OP:11 = RETURN
returns:
returnl:
returnv:
	call op1hl
	jp return

; 1OP:12 = JUMP
; This is consistently the second most common opcode across I6 and I7 games,
; with the JUMP L form (0x8C) being about 8% of all opcodes run.
jumps:
	call pcbyte
	ld d,0
	ld e,a
	jp jump
jumpv:
	call op1hlv
	ex de,hl
	jp jump
jumpl:
	call pcbyte
	ld d,a
	call pcbyte
	ld e,a
jump:
	dec de
	dec de
	ld a,(pc+2)
	ld c,a
	ld hl,(pc)
	ld b,h
	add hl,de
	adc a,0
	bit 7,d
	jr z,jump2
	dec a
jump2:
	ld (pc+2),a
	ld (pc),hl
	xor c					;only call pcupdate if page has changed
	ld c,a
	ld a,h
	xor b
	or c
	call nz,pcupdate
	xor a
	ret

; 1OP:13 = PRINT
prints:
printl:
printv:
	call op1hl
	push hl
	call pushpc
	pop hl
	call unpack
	ld (pc),hl
	ld (pc+2),a
	call pcupdate
printstart:
	ld hl,opparse
	ld (_opparse+1),hl
	ld de,BUFFER
	call zscii
	jr c,printint			;interrupted?
	call poppc
	jp print
printint:
	ld hl,printstart
	ld (_opparse+1),hl
	jp print

; 1OP:14 = VALUE
values:
valuel:
valuev:
	call op1hl
	ld a,l
	call varaddr
	ld c,(hl)
	inc hl
	ld b,(hl)
	jp store

; 2OP:1 = EQUAL?
; This is the most common opcode in earlier I6 games - the 2OP EQUAL? V,S form
; alone (0x41) makes up 20% of all opcodes executed in Curses, followed by the
; VAR form (4.6%). In later I6 (Savoir-Faire) 0x41 is still 6%.
equalqvs:
	call getvar
	call pcbyte
	xor c
	or b
	sub 1			; logical NOT
	sbc a,a
	ld b,a
	jp branch2
equalqss:
	call op2hlbcss
	jp equalqtest
equalqsv:
	call op2hlbcsv
	jp equalqtest
equalqvv:
	call op2hlbcvv
equalqtest:
	xor a
	sbc hl,bc
	jp nz,branch	; fails because A = 0 here
	ld b,0xFF
	jp branch2		; success
equalqvar:
	call parseops
	dec c
	jp z,branch0	; 1 operands, never branches
	ld de,(operands)
	dec c
	jr z,opequalq1	; 2 operands
	dec c
	jr z,opequalq2	; 3 operands
	; fall through: 4 operands
	ld a,(operands+6)
	cp e
	jr nz,opequalq2
	ld a,(operands+7)
	cp d
	jp z,branch1
opequalq2:
	ld a,(operands+4)
	cp e
	jr nz,opequalq1
	ld a,(operands+5)
	cp d
	jp z,branch1
opequalq1:
	ld a,(operands+2)
	cp e
	jr nz,branch0
	ld a,(operands+3)
	cp d
	jp z,branch1
	ld b,0
	jp branch2

; 2OP:2 = LESS?
lessqvar:
	call varhlbc
	jp lesstest
lessqss:
	call op2hlbcss
	jp lesstest
lessqsv:
	call op2hlbcsv
	jp lesstest
lessqvs:
	call op2hlbcvs
	jp lesstest
lessqvv:
	call op2hlbcvv
lesstest:
	xor a
	sbc hl,bc
	jp z,branch
	jp pe,lessover
	jp p,branch
lesstrue:
	inc a
	jp branch
lessover:
	jp m,branch
	jp lesstrue

; 2OP:3 = GRTR?
grtrqvar:
	call varhlbc
	jp grtrtest
grtrqss:
	call op2hlbcss
	jp grtrtest
grtrqsv:
	call op2hlbcsv
	jp grtrtest
grtrqvs:
	call op2hlbcvs
	jp grtrtest
grtrqvv:
	call op2hlbcvv
grtrtest:
	xor a
	sbc hl,bc
	jp z,branch
	jp pe,grtrover
	jp m,branch
grtrtrue:
	inc a
	jp branch
grtrover:
	jp m,grtrtrue
	jp branch

; 2OP:4 = DLESS?
dlessqvar:
	call varhlbc
	jp dlessq
dlessqss:
dlessqsv:
dlessqvs:
dlessqvv:
	call op2hlbc
dlessq:
	push bc
	ld a,l
	call varaddr
	ld e,(hl)
	inc hl
	ld d,(hl)
	dec de
	ld (hl),d
	dec hl
	ld (hl),e
	ex de,hl
	pop bc
	jp lesstest
	
; 2OP:5 = IGRTR?
igrtrqvar:
	call varhlbc
	jp igrtrq
igrtrqss:
igrtrqsv:
igrtrqvs:
igrtrqvv:
	call op2hlbc
igrtrq:
	push bc
	ld a,l
	call varaddr
	ld e,(hl)
	inc hl
	ld d,(hl)
	inc de
	ld (hl),d
	dec hl
	ld (hl),e
	ex de,hl
	pop bc
	jp grtrtest
	
; 2OP:6 = IN?
inqvar:
	call varhlbc
	jp inq
inqss:
inqsv:
inqvv:
	call op2hlbc
	jp inq
inqvs:				; most common case
	call op2hlbcvs
inq:
	ex de,hl
	push bc
	call parent
	pop hl
	or a
	sbc hl,bc
	ld a,h
	or l
	sub 1
	sbc a,a
	ld b,a
	jp branch2

; 2OP:7 = BTST
btstvar:
	call varhlbc
	jp btst
btstss:
btstsv:
btstvs:
btstvv:
	call op2hlbc
btst:
	ld a,h
	and b
	cp b
	jp nz,branch0
	ld a,l
	and c
	cp c
	jp nz,branch0
	ld b,0xFF
	jp branch2

; 2OP:8 = BOR
borvar:
	call varhlbc
	jp bor
borss:
borsv:
borvs:
borvv:
	call op2hlbc
bor:
	ld a,h
	or b
	ld b,a
	ld a,l
	or c
	ld c,a
	jp store

; 2OP:9 = BAND
bandvar:
	call varhlbc
	jp band
bandss:
bandsv:
bandvs:
bandvv:
	call op2hlbc
band:
	ld a,h
	and b
	ld b,a
	ld a,l
	and c
	ld c,a
	jp store

; 2OP:10 = FSET?
attrmask: .byte 128, 64, 32, 16, 8, 4, 2, 1
fsetqvar:
	call varhlbc
	jp fsetq
fsetqss:
fsetqsv:
fsetqvs:
fsetqvv:
	call op2hlbc
fsetq:
	ex de,hl
	call testattr
	jp branch

; 2OP:11 = FSET
fsetvar:
	call varhlbc
	jp fset
fsetss:
fsetsv:
fsetvs:
fsetvv:
	call op2hlbc
fset:
	ex de,hl
	call objaddr
	ld a,c
fset2:				; alternate entry point where HL and A are preset
    rlca
	rlca
	rlca
	and 0x38
	xor 0x38
    add a,0xC7
    ld (fset3+1),a
	ld a,c
    srl a
    srl a
    srl a
    ld e,a
	ld d,0
    add hl,de
	push hl
	call getbyte
fset3:
    set 0,a
	ld c,a
	pop hl
	call putbyte
	xor a
	ret

; 2OP:12 = FCLEAR
fclearvar:
	call varhlbc
	jp fclear
fclearss:
fclearsv:
fclearvs:
fclearvv:
	call op2hlbc
fclear:
	ld a,c
    rlca
	rlca
	rlca
	and 0x38
	xor 0x38
    add a,0x87
    ld (fclear2+1),a
	ex de,hl
	call objaddr
	ld a,c
    srl a
    srl a
    srl a
    ld e,a
	ld d,0
    add hl,de
	push hl
	call getbyte
fclear2:
    res 0,a
	ld c,a
	pop hl
	call putbyte
	xor a
	ret

; 2OP:13 = SET
setsv:				; most common case (3-6% of all opcodes executed)
	call pcbyte
	ld e,a
	call getvar
	ld a,e
	call varaddr
	ld (hl),c
	inc hl
	ld (hl),b
	xor a
	ret
setss:				; second most common case (1-2% of all opcodes executed)
	call pcbyte
	ld e,a
	call pcbyte
	ld d,a
	ld a,e
	call varaddr
	ld (hl),d
	inc hl
	xor a
	ld (hl),a
	ret
setvar:
	call varhlbc
	jp setop
setvs:
	call op2hlbcvs
	jp setop
setvv:
	call op2hlbcvv
setop:
	ld a,l
seta:				; alternate entry point where A = variable, BC = value
	call varaddr
	ld (hl),c
	inc hl
	ld (hl),b
	xor a
	ret

; 2OP:14 = MOVE
movevar:
	call varhlbc
	jp move
movess:
movesv:
movevs:
movevv:
	call op2hlbc
move:
	ld (operands),hl
	ld (operands+2),bc
	ex de,hl
	call detach
	ld de,(operands+2)
	call child
	ld de,(operands)
	call setsibling
	ld de,(operands+2)
	ld bc,(operands)
	call setchild
	ld de,(operands)
	ld bc,(operands+2)
	call setparent
	xor a
	ret

; 2OP:15 = GET
getopvar:
	call varhlbc
	jp getop
getss:
getsv:
getvv:
	call op2hlbc
	jp getop
getvs:				; most common case in I6 games
	call op2hlbcvs
getop:
	add hl,bc
	add hl,bc
	call getword
	jp store
	
; 2OP:16 = GETB
getbvar:
	call varhlbc
	jp getb
getbss:
getbsv:
getbvs:
getbvv:
	call op2hlbc
getb:
	add hl,bc
	call getbyte
	jp storea

; 2OP:17 = GETP
getpvar:
	call varhlbc
	jp getp
opgetp:
getpss:
getpsv:
getpvs:
getpvv:
	call op2hlbc
getp:
	ld (operands+2),bc
	ld a,h
	or l
	jr z,store0		;object 0 = store 0 (VZEFH)
	ld a,c
	ex de,hl
	call propfind
	or a
	jp z,getp2
	call proplen
	dec c
	jp z,getp1
	call getword
	jp store
getp1:
	call getbyte
	jp storea
getp2:				;not found, get default from table
	ld a,(BASEFULL+10)
	ld h,a
	ld a,(BASEFULL+11)
	ld l,a
	ld bc,(operands+2)
	dec bc
	add hl,bc
	add hl,bc
	call getword
	jp store

; 2OP:18 = GETPT
; A common "heavy" opcode (the V,S form is about 5% of all opcodes run in I6)
getptvar:
	call varhlbc
	jp getpt
getptss:
getptsv:
getptvs:
getptvv:
	call op2hlbc
getpt:
	ld a,h
	or l
	jr z,store0		;object 0 = store 0 (VZEFH)
	ld a,c
	ex de,hl
	call propfind
	or a
	jp z,store0		;not found, return 0
	call proplen
	jp storehl

; 2OP:19 = NEXTP
nextpvar:
	call varhlbc
	jp nextp
nextpss:
nextpsv:
nextpvs:
nextpvv:
	call op2hlbc
nextp:
	ld a,h
	or l
	jr z,store0			;object 0 = store 0 (VZEFH)
	ex de,hl
	ld a,c
	or a
	jp z,nextp2			;0 = want first prop
	call propfind
	or a
	jp z,nextp1			;not found = return 0
	call proplen		;else skip to next prop
	add hl,bc
	call getbyte
nextppatch:
	and 0x3F			;patched to 0x1F for v3
nextp1:
	jp storea
nextp2:
	call propfind
	jp storea

; 2OP:20 = ADD
addvar:
	call varhlbc
	add hl,bc
	jp storehl
addss:
addsv:
addvs:
addvv:
	call op2hlbc
	add hl,bc
	jp storehl

; 2OP:21 = SUB
subvar:
	call varhlbc
	or a
	sbc hl,bc
	jp storehl
subss:
subsv:
subvs:
subvv:
	call op2hlbc
	or a
	sbc hl,bc
	jp storehl

; 2OP:22 = MUL
mulvar:
	call varhlbc
	jp mul
mulss:
mulsv:
mulvs:
mulvv:
	call op2hlbc
mul:
	ld a,b
	or a
	jr nz,mulreg
	ld a,2
	cp c
	jr z,mulshl
mulreg:
	ex de,hl
	ld hl,0
	ld a,16
mulloop:
	add hl,hl
	rl e
	rl d
	jp nc,mulno
	add hl,bc
	jp nc,mulno
	inc de
mulno:
	dec a
	jp nz,mulloop
	jp storehl
mulshl:				; HL * 2 - common trivial case
	sla h
	rl l
	jp storehl
	
; 2OP:23 = DIV
; A common "heavy" opcode (the V,S form can be 2-4% of all opcodes in later
; I6/I7, mostly the trivial operation V/2)
divvar:
	call varhlbc
	call divhlbc
	jp storede
divss:
divsv:
divvs:
divvv:
	call op2hlbc
	ld a,b
	or a
	jr nz,divreg
	ld a,2
	cp c
	jr z,divshr
divreg:
	call divhlbc
	jp storede
divshr:				; HL / 2 - incredibly common
	bit 7,h
	jr nz,divreg	; negative numerator - edge case, fall back to regular
	sra h
	rr l
	jp storehl

; 2OP:24 = MOD
modvar:
	call varhlbc
	jp mod
modss:
modsv:
modvs:
modvv:
	call op2hlbc
mod:
	push hl
	call divhlbc
	pop bc
	; if LHS < 0, negate HL
	bit 7,b 
	jr z,mod2
	xor a
	sub l
	ld l,a
	ld a,0
	sbc a,h
	ld h,a	
mod2:
    jp storehl

; 2OP:27 = COLOR
colorvar:
	call varhlbc
	jp color
colorss:
colorsv:
colorvs:
colorvv:
	call op2hlbc
color:
	ex de,hl
	push bc
	pop ix
	ld l,RCOLOR
	scf
	ret

; 2OP:28 = THROW
throwvar:
	call varhlbc
	ld (frame),bc
	jp return
throwss:
throwsv:
throwvs:
throwvv:
	call op2hlbc
	ld (frame),bc
	jp return

; VAR:1 = PUT
putvar:
	call parseops
	ld hl,(operands)
	ld de,(operands+2)
	add hl,de
	add hl,de
	ld bc,(operands+4)
	call putword
	xor a
	ret

; VAR:2 = PUTB
putbvar:
	call parseops
	ld hl,(operands)
	ld de,(operands+2)
	add hl,de
	ld a,(operands+4)
	ld c,a
	call putbyte
	xor a
	ret
	
; VAR:3 = PUTP
putpvar:
	call parseops
	ld de,(operands)
	ld a,d
	or e
	jr z,putpvar2		;object 0 = do nothing (VZEFH)
	ld a,(operands+2)
	call propfind
	call proplen
	dec c
	jp z,putpvar1		;single-byte property
	ld bc,(operands+4)
	call putword
	xor a
	ret
putpvar1:
	ld bc,(operands+4)
	call putbyte
putpvar2:
	xor a
	ret

; VAR:4 = READ
readvar:
	call parseops
	ld a,(BASEFULL)
	cp 3
	jp nz,readvar2
	ld a,(scorenotify)
	and 1
	jp z,readvar1
	ld a,17
	call getglobal
	ld hl,(oldscore)
	or a
	sbc hl,bc
	jp z,readvar1
	ld (oldscore),bc
	ld d,h
	ld e,l
	ld hl,readvar1
	ld (_opparse+1),hl
	ld l,RSCORE
	scf
	ret
readvar1:
	ld hl,readvar2
	ld (_opparse+1),hl
	jp uslentry
readvar2:
	ld hl,readvar3
	ld (_opparse+1),hl
	ld de,(operands)
	ld ix,(operands+2)
	ld l,RREAD
	scf
	ret
readvar3:
	ld hl,opparse
	ld (_opparse+1),hl
	ld hl,0
	ld (operands+4),hl	;operand 3 = default dictionary
	ld (operands+6),hl	;operand 4 = no flag
	; invalidate any cached pages that may overlap textbuf
	ld d,0
	ld a,(operands+1)
	ld e,a
	call invalidate
	ld a,(operands+1)
	inc a
	ld e,a
	call invalidate
	; tokenize
	ld a,(opcount)
	dec a
	jr z,readvarpatch	;do not lex if no parsebuf was supplied
	ld hl,(operands+2)
	ld a,h
	or l
	jr z,readvarpatch	;ditto
	call lex
	xor a
readvarpatch:
	ld bc,13			;patched to RET in v3-4
	jp store

; VAR:5 = PRINTC
printcvar:
	call parseops
	ld a,(operands)
	cp 155
	jp nc,printcvarext
	; ASCII char
printcvarascii:
	ld (BUFFER),a
	xor a
	ld (BUFFER+1),a
	jp print
printcvarext:
	; special character
	ld de,BUFFER
	call zsciicode2ext
	jp print
	
; VAR:6 = PRINTN
printnvar:
	call parseops
	ld hl,(operands)
	ld de,BUFFER
	call printn
	xor a
	ld (de),a
	jp print
	ret

; VAR:7 = RANDOM
; Uses a 7-9-8 16-bit XORshift with a period of 65535.
randomvar:
	call parseops
	ld bc,(operands)
	ld a,b
	or c
	jr z,randomvarsize
	bit 7,b
	jp z,randomvarprng
randomvarseed:
	; negative, set the seed
	ld (rndseed),bc
	jp store0
randomvarprng:
	; get and store a random number
	ld hl,(rndseed)
	ld a,h
	rra
	ld a,l
	rra
	xor h
	ld h,a
	ld a,l
	rra
	ld a,h
	rra
	xor l
	ld l,a
	xor h
	ld h,a
	ld (rndseed),hl
	call divhlbc		; HL % BC -> HL
	ld b,h
	ld c,l
	inc bc				; shift range to 1-HL
	jp store
randomvarsize:
	; zero, randomize using the idle counter
	ld hl,#0x8109
	rst #0x28
	set 1,e				; ensure DE != 0
	ld (rndseed),de
	jp store0

; VAR:8 = PUSH
pushvar:
	call parseops
	ld bc,(operands)
	call pushstack
	xor a
	ret

; VAR:9 = POP
popvar:
	call parseops
	call popstack
	ld a,(operands)
	call varaddr
	ld (hl),e
	inc hl
	ld (hl),d
	xor a
	ret

; VAR:10 = SPLIT
splitvar:
	call parseops
	ld de,(operands)
	ld l,RSPLIT
	scf
	ret

; VAR:11 = SCREEN
screenvar:
	call parseops
	ld de,(operands)
	ld l,RSCREEN
	scf
	ret

; VAR:13 = CLEAR
clearvar:
	call parseops
	ld de,(operands)
	ld l,RCLEAR
	scf
	ret

; VAR:14 = ERASE
erasevar:
	call parseops
	ld hl,(operands)
	ld de,1
	or a
	sbc hl,de
	jp z,erasevar1
	xor a
	ret
erasevar1:
	ld l,RERASE
	scf
	ret

; VAR:15 = CURSET
cursetvar:
	call parseops
	ld de,(operands)
	ld ix,(operands+2)
	ld l,RCURSET
	scf
	ret

; VAR:16 = CURGET
curgetvar:
	call parseops
	ld hl,(operands)
	ld bc,(cursory)
	ld b,0
	inc c
	call putword
	ld hl,(operands)
	inc hl
	inc hl
	ld bc,(cursorx)
	ld b,0
	inc c
	call putword
	xor a
	ret

; VAR:17 = HLIGHT
hlightvar:
	call parseops
	ld a,(operands)
	ld h,a
	ld l,RHLIGHT
	scf
	ret

; VAR:18 = BUFOUT
bufoutvar:
	call parseops
	ld de,(operands)
	ld l,RBUFOUT
	scf
	ret

; VAR:19 = DIROUT
diroutvar:
	call parseops
	ld a,(operands)
	cp 3					;  3: stream 3 on
	jp z,diroutvar3on
	cp 253					; -3: stream 3 off
	jp z,diroutvar3off
	cp 1					;  1: output on
	jp z,diroutvar1on
	cp 255					; -1: output off
	jp z,diroutvar1off
	ld de,(operands)		; something else: let the front-end handle it
	ld l,RSTREAM
	scf
	ret
diroutvar3on:
	ld bc,(stream3i)
	inc bc
	inc bc
	ld (stream3i),bc
	ld de,(operands+2)		; initial table size = 0
	ld hl,stream3start		; save buffer start
	add hl,bc
	ld (hl),e
	inc hl
	ld (hl),d
	inc de
	inc de
	ld hl,stream3end		; save buffer end
	add hl,bc
	ld (hl),e
	inc hl
	ld (hl),d
	ld hl,(operands+2)		; write initial table length
	ld bc,0
	call putword
	xor a
	ret
diroutvar3off:
	ld a,(stream3i)
	or a
	ret z
	dec a
	dec a
	ld (stream3i),a
	ret
diroutvar1on:
	ld hl,stream1
	ld (hl),1
	xor a
	ret
diroutvar1off:
	ld hl,stream1
	xor a
	ld (hl),a
	ret

; VAR:22 = INPUT
inputvar:
	ld hl,inputvar1
	ld (_opparse+1),hl
	call parseops
	ld l,RINPUT
	scf
	ret
inputvar1:
	ld hl,opparse
	ld (_opparse+1),hl
	ld bc,(BUFFER)
	jp store

; VAR:23 = INTBL?
formlen: .word 2
intblqvar:
    call parseops
    ld bc,(operands+4)
    ld a,b
    or c
    jp z,intblfail			; length = 0 -> fail
    ld a,(opcount)
    cp 4
    ld a,0x82				; default form
    jr c,intblgotform
    ld a,(operands+6)
intblgotform:
    rlca
    srl a
    ld (formlen),a
    ld hl,(operands+2)
    jr nc,intblbyte
intblwordlp:
    push bc
    push hl
    call getword
    ld hl,(operands)
    or a
    sbc hl,bc
    jr z,intblfound
    pop hl
    ld de,(formlen)
    add hl,de
    pop bc
    dec bc
    ld a,b
    or c
    jr nz,intblwordlp
    jr intblfail
intblbyte:
	; weird edge case: bytes are compared against a
	; 16-bit operand, so if the high byte is nonzero,
	; comparison cannot succeed - fail now
    ld de,(operands)
    ld a,d
    or a
    jr nz,intblfail
	ld a,(formlen)
	dec a
	jr nz,intblbytelp		; formlen > 1: fall back to full search
	push hl
	add hl,bc
	ld a,h
	cp 192
	pop hl
	jr nc,intblbytelp		; search end > waterline: fall back to full search
	; fast CPIR search
	ld a,h
	add a,BASE
	ld h,a
	ld a,e
	cpir
	jr nz,intblfail
	dec hl
	ld a,h
	sub BASE
	ld b,a
	ld c,l
	jr intblfound2
intblbytelp:
	; slow getbyte search
    push bc
    push hl
    call getbyte
    cp e
    jr z,intblfound
    pop hl
    ld bc,(formlen)
    add hl,bc
    pop bc
    dec bc
    ld a,b
    or c
    jr nz,intblbytelp
    ; fall through
intblfail:
    ld bc,0
    call store
    ld b,0
    jp branch2
intblfound:
    pop bc
    pop de
intblfound2:
    call store
    ld b,0xFF
    jp branch2

; VAR:24 = BCOM
bcoms:
bcoml:
bcomv:
	call op1hl
	ld a,h
	cpl
	ld b,a
	ld a,l
	cpl
	ld c,a
	jp store
bcomvar:
	call parseops
	ld a,(operands)
	cpl
	ld c,a
	ld a,(operands+1)
	cpl
	ld b,a
	jp store

; VAR:27 = LEX
lexvar:
	call parseops
	jp lex

; VAR:28 = ZWSTR
zwstrvar:
	call parseops
	ld hl,(operands)
	ld de,(operands+4)
	add hl,de
	ld de,BUFFER
	ld a,(operands+2)
	ld b,a
zwstrvarloop1:			; copy to BUFFER
	push hl
	call getbyte
	pop hl
	ld (de),a
	inc de
	inc hl
	djnz zwstrvarloop1
	xor a				; zero-terminate
	ld (de),a
	call encode			; encode to BUFFER+64
	ld hl,(operands+6)
	ld de,BUFFER+64
zwstrvarpatch:
	ld b,6				; patched to 4 in v3
zwstrvarloop2:			; copy to destination
	ld a,(de)
	ld c,a
	push bc
	push hl
	call putbyte
	pop hl
	pop bc
	inc de
	inc hl
	djnz zwstrvarloop2
	xor a
	ret

; VAR:29 = COPYT
; FIXME optimize with LDIR if below waterline
copytvar:
	call parseops
	ld de,(operands)		; first
	ld hl,(operands+2)		; second
	ld bc,(operands+4)		; size
	ld a,b
	or c
	ret z					; size = 0: done
	ld a,h
	or l
	jr z,copytvarzero		; second = 0: fill first with zeros
	bit 7,b
	jr z,copytvarpos		; negative size: force forward copy
	xor a					; negate BC
	sub c
	ld c,a
	sbc a,a
	sub b
	ld b,a
	jr copytvarf
copytvarpos:				; positive size: is second > first?
	or a
	sbc hl,de
	ld hl,(operands+2)
	jr c,copytvarf			; yes: copy forward
	add hl,bc				; no: advance both to end and copy backward
	dec hl
	ex de,hl
	add hl,bc
	dec hl
	ex de,hl
	; fall through
copytvarb:					; copy backward
	call copytbyte
	dec hl
	dec de
	dec bc
	ld a,b
	or c
	jr nz,copytvarb
	ret						; CF cleared by OR C
copytvarf:					; copy forward
	call copytbyte
	inc hl
	inc de
	dec bc
	ld a,b
	or c
	jr nz,copytvarf
	ret						; CF cleared by OR C
copytvarzero:
	ex de,hl
copytvarzeroloop:
	push bc
	push hl
	ld c,0
	call putbyte
	pop hl
	pop bc
	inc hl
	dec bc
	ld a,b
	or c
	jr nz,copytvarzeroloop
	ret						; CF cleared by OR C

copytbyte:
	push bc
	push hl
	ld h,d
	ld l,e
	call getbyte
	pop hl
	push hl
	ld c,a
	call putbyte
	pop hl
	pop bc
	ret

; VAR:30 = PRINTT
; FIXME cursor set/get
printtvar:
	call parseops
	ld hl,printtvar2
	ld (_opparse+1),hl
	ld a,(operands+2)		; width = 0 -> fail
	or a
	jr z,printtvardone
	ld a,(opcount)			; height defaults to 1
	ld hl,1
	cp 2
	jp nc,printtvar1
	ld (operands+4),hl
printtvar1:					; skip defaults to 0
	dec hl
	cp 3
	jp nc,printtvar2
	ld (operands+6),hl
printtvar2:					; print one line at a time
	ld hl,(operands+4)		; decrement height
	ld a,h
	or l
	jr z,printtvardone
	dec hl
	ld (operands+4),hl
	push hl
	ld hl,(operands)		; save src
	push hl
	ld de,(operands+2)		; src += width + skip
	add hl,de
	ld bc,(operands+6)
	add hl,bc
	ld (operands),hl
	pop hl					; HL = source
	ld b,e
	ld de,BUFFER			; DE = dest
	call copyfrom
	pop bc
	ld a,b
	or c
	jr z,printtvar3			; no CRLF on final line (some games do care, e.g. MST3K)
	ld a,13
	ld (de),a
	inc de
printtvar3:
	xor a
	ld (de),a
	jp print
printtvardone:
	ld hl,opparse
	ld (_opparse+1),hl
	xor a
	ret

; VAR:31 = ASSIGNED?
assignedqvar:
	call parseops
	ld hl,(frame)
	dec hl
	ld b,(hl)
	ld a,(operands)
	cp b
	sbc a,a			;A = CF
	jp branch

; EXT:0 = SAVE
; FIXME auxilliary files?
saveext:
	call parseops
	jp save

; EXT:1 = RESTORE
; FIXME auxilliary files?
restoreext:
	call parseops
	jp restore

; EXT:2 = SHIFT
shiftext:
	call parseops
	ld de,(operands)
	ld bc,(operands+2)
	ld a,b
	or c
	jp z,storede	; zero shift = store unmodified
	bit 7,b
	jr nz,shiftextp
shiftextn:
	; shift right
	ld b,c		; normal C -> B
shiftextnloop:
	sla e
	rl d
	djnz shiftextnloop
	jp storede
shiftextp:
	; shift left
	ld hl,0		; negate BC, C -> B
	sbc hl,bc
	ld b,l
shiftextploop:
	srl d
	rr e
	djnz shiftextploop
	jp storede

; EXT:3 = ASHIFT
ashiftext:
	call parseops
	ld de,(operands)
	ld bc,(operands+2)
	ld a,b
	or c
	jp z,storede	; zero shift = store unmodified
	bit 7,b
	jr nz,ashiftextp
ashiftextn:
	; shift right
	ld b,c		; normal C -> B
ashiftextnloop:
	sla e
	rl d
	djnz ashiftextnloop
	jp storede
ashiftextp:
	; shift left
	ld hl,0		; negate BC, C -> B
	sbc hl,bc
	ld b,l
ashiftextploop:
	sra d		; arithmetic, so propagates sign
	rr e
	djnz ashiftextploop
	jp storede

; EXT:4 = FONT
fontext:
	call parseops
	jp store0

; EXT:9 = ISAVE
isaveext:
	call parseops
	ld hl,save1
	ld (_opparse+1),hl
	ld hl,pc			;copy offline game state to BUFFER
	ld de,BUFFER
	ld bc,lastread-pc
	ldir
	ld l,RISAVE
	scf
	ret

; EXT:10 = IRESTORE
irestoreext:
	call parseops
	ld hl,restore1
	ld (_opparse+1),hl
	ld l,RIRESTORE
	scf
	ret

; EXT:11 = PRINTU
printuext:
	call parseops
	ld a,'?'
	ld (BUFFER),a
	xor a
	ld (BUFFER+1),a
	jp print

; EXT:12 = CHECKU
checkuext:
	call parseops
	jp store0
	
; EXT:13 = set_true_colour
tcolorext:
	call parseops
	ld de,(operands)
	ld ix,(operands+2)
	ld l,RTCOLOR
	scf
	ret
	
; ==============================================================================
; GENERIC INSTRUCTIONS
; ==============================================================================

; print BUFFER to screen or stream 3
; Destroys AF, BC, DE, HL, IX.
; FIXME: stream 3 can be optimized with LDIR below the waterline
print:
	ld a,(stream3i)
	or a
	jp nz,printstream
	ld a,(stream1)
	or a
	ret z
	ld l,RPRINT
	scf
	ret
printstream:			; stream, get end position
	ld hl,stream3end
	ld de,(stream3i)
	add hl,de
	ld e,(hl)
	inc hl
	ld d,(hl)
	ex de,hl
	ld de,BUFFER
	ld bc,0
printloop:				; copy BUFFER -> stream3end
	ld a,(de)
	or a
	jr z,printdone
	push bc
	push hl
	ld c,a
	call putbyte
	pop hl
	pop bc
	inc hl
	inc de
	inc bc
	jp printloop
printdone:				; done, save new end position
	ld ix,stream3end
	ld de,(stream3i)
	add ix,de
	ld (ix+0),l
	ld (ix+1),h
	ld hl,stream3start	; increment length word
	ld de,(stream3i)
	add hl,de
	ld e,(hl)
	inc hl
	ld d,(hl)
	ex de,hl
	push hl
	push bc
	call getword
	ld h,b
	ld l,c
	pop bc
	add hl,bc
	ld b,h
	ld c,l
	pop hl
	call putword
	xor a
	ret
	
; Special forms of CALL opcodes
call1s:
call1l:
call1v:
	call op1hl
	ld (operands),hl
	ld a,1
	ld (opcount),a
	jp callvar3	
call2ss:
call2sv:
call2vs:
call2vv:
	call op2hlbc
	ld (operands),hl
	ld (operands+2),bc
	ld a,2
	ld (opcount),a
	jp callvar3
	
; Special forms of ICALL opcodes
icall1s:
icall1l:
icall1v:
	call op1hl
	ld (operands),hl
	ld a,1
	ld (opcount),a
	jp icallvar3	
icall2ss:
icall2sv:
icall2vs:
icall2vv:
	call op2hlbc
	ld (operands),hl
	ld (operands+2),bc
	ld a,2
	ld (opcount),a
	jp icallvar3

; IXCALL
ixcallvar:
	call pcbyte
	ld b,a
	call pcbyte
	push af
	ld a,b
	ld c,0
	ld de,operands
	call parseops2
	pop af
	call parseops2
	jp icallvar2
	
; ICALL, ICALL1, ICALL2
icallvar:
icall2var:
	call parseops
icallvar2:
	ld hl,(operands)
icallvar3:
	ld a,h
	or l
	ret z			;address 0 = do nothing
	ld de,(stackp)
	xor a
	ld (de),a		;push 0 = discard result
	inc de
	jp opcallfinish

; XCALL
xcallvar:
	call pcbyte
	ld b,a
	call pcbyte
	push af
	ld a,b
	ld c,0
	ld de,operands
	call parseops2
	pop af
	call parseops2
	jp callvar2

; CALL, CALL1, CALL2
callvar:
call2var:
	call parseops
callvar2:
	ld hl,(operands)
callvar3:
	ld a,h
	or l
	jr z,store0		;address 0 = store FALSE
	ld de,(stackp)
	ld a,1
	ld (de),a		;push 1 = store result
	inc de
	; fall through to opcallfinish

; On entry, DE = (stackp).
opcallfinish:
	ld hl,frame		;push previous frame
	ldi
	ldi
	ld hl,pc		;push PC
	ldi
	ldi
	ldi
	ld a,(opcount)	;push opcount (for ASSIGNED?)
	ld (de),a
	inc de
	ld (frame),de	;set new frame
	ld (stackp),de
	ld hl,(operands)
	call unpack
	ld (pc),hl
	ld (pc+2),a
	call pcupdate
	call pcbyte
	sla a
	jp z,calldone2	;no local variables
	; load locals with 00 or defaults
	push de
parampatch:
	call paramfill5
	; load locals with operands
	pop de
	ld hl,operands+2
	ld bc,(opcount)
	dec c
	jr z,calldone2
	sla c
	ldir
calldone2:
	xor a
	ret

; v5+ parameter load: on entry, DE = stack pointer and A = local variables*2.
; Adds zero space for that many variables to stack.
; Destroys BC, HL, DE. On exit, DE = (stackp).
paramfill5:
	ld b,0
	ld c,a
	ld hl,GLOBALSFULL	;start of the globals table is 32 bytes of zeroes
	ldir
	ld (stackp),de
	ld a,d
	cp STACKEND
	ret c
	jp overflow
	
; v3-4 parameter load: on entry, DE = stack pointer and A = local variables*2.
; Reads that many bytes from PC and loads to stack (converting endianness).
; (This is slightly inefficient, but Z3 games are fast anyway.)
; Destroys BC, HL, DE. On exit, DE = (stackp).
paramfill3:
	rrca
	ld b,a
paramfill3loop:
	call pcbyte
	ld c,a
	call pcbyte
	ld (de),a
	inc de
	ld a,c
	ld (de),a
	inc de
	djnz paramfill3loop
	ld (stackp),de
	ld a,d
	cp STACKEND
	ret c
	jp overflow
	
; ==============================================================================
; OBJECT MANIPULATION
; ==============================================================================

; Given DE = object ID, returns HL = z-address of matching object table entry.
; Destroys AF, DE, HL.
objaddr:
	ld h,d				;4
	ld l,e				;4
	add hl,hl			;11 - HL * 2
	add hl,de			;11 - HL * 3
	add hl,hl			;11 - HL * 6
	add hl,de			;11 - HL * 7
	add hl,hl			;11 - HL * 14
objaddrpatch:
	ld de,0				;10 - patched on boot to table address + 112
	add hl,de			;11
	ret

; Given HL = z-address of object table entry, returns BC = z-address of property table.
; Destroys AF, BC, DE, HL.
propaddr:
	ld de,12	;patched to 7 in v3
	add hl,de
	jp getword

; Given DE = object ID, returns BC = parent.
; Destroys AF, BC, DE, HL.
parent:
	call objaddr
parentpatch:	;(also works as alternate entry point where HL is already set)
	ld de,6		;patched to 4 in v3
	add hl,de
parentpatch2:
	jp getword  ;patched to CALL GETBYTE in v3
	ld b,0
	ld c,a
	ret

; Given DE = object ID, returns BC = sibling.
; Destroys AF, BC, DE, HL.
sibling:
	call objaddr
siblingpatch:
	ld de,8		;patched to 5 in v3
	add hl,de
siblingpatch2:
	jp getword  ;patched to CALL GETBYTE in v3
	ld b,0
	ld c,a
	ret

; Given DE = object ID, returns BC = child.
; Destroys AF, BC, DE, HL.
child:
	call objaddr
childpatch:
	ld de,10	;patched to 6 in v3
	add hl,de
childpatch2:
	jp getword  ;patched to CALL GETBYTE in v3
	ld b,0
	ld c,a
	ret

; Set the parent of object ID DE to BC.
; Destroys AF, BC, DE, HL.
setparent:
	ld a,d
	or e
	ret z
	call objaddr
setparentpch1:
	ld de,6		;patched to 4 in v3
	add hl,de
setparentpch2:
	jp putword	;patched to putbyte in v3
	
; Set the sibling of object ID DE to BC.
; Destroys AF, BC, DE, HL.
setsibling:
	ld a,d
	or e
	ret z
	call objaddr
setsiblingpch1:
	ld de,8		;patched to 5 in v3
	add hl,de
setsiblingpch2:
	jp putword	;patched to putbyte in v3
	
; Set the child of object ID DE to BC.
; Destroys AF, BC, DE, HL.
setchild:
	ld a,d
	or e
	ret z
	call objaddr
setchildpch1:
	ld de,10	;patched to 6 in v3
	add hl,de
setchildpch2:
	jp putword	;patched to putbyte in v3
	
; Given DE = object, A = property, set HL = z-address of property block, A = property number,
; C = unmodified first byte of property block. If HL = 0, returns the first property with
; the same A, C. If the property is not found, returns A = 0.
; Destroys AF, BC, DE, HL.
propfind:
	push af
	call objaddr
	call propaddr
	ld h,b
	ld l,c
	; skip name
	push hl
	call getbyte
	pop hl
	ld b,0
	ld c,a
	add hl,bc
	add hl,bc
	inc hl
	pop af
	or a
	jp z,propfindzero	;short-circuit: we just want the first prop
	push af
propfindloop:
	push hl
	call getbyte
	pop hl
	ld c,a
propfindpch1:
	and 0x3F			;patched to 0x1F for v3
	ld b,a
	pop af
	ret z				;fail! A = 0
	cp b
	ret z				;success! A = prop
	jp nc,propfindfail	;short-circuit: found prop has ID less than request, requested prop must not exist
	push af
	call proplen
	add hl,bc
	jp propfindloop
propfindzero:
	call getbyte
	ld c,a
propfindpch2:
	and 0x3F			;patched to 0x1F for v3
	ret
propfindfail:
	xor a
	ret

; Given HL = z-address of a property block and C = first byte of the block,
; increments HL past the header and returns BC = length of the payload.
; Destroys AF, BC.
proplen:				;overwritten in-place with proplenv3 in v3
	inc hl
	bit 7,c
	jp z,proplen2
	push hl				;two length bytes
	call getbyte
	pop hl
	inc hl
	and 0x3F
	jp nz,proplen1		;size 0 -> 64
	ld a,64
proplen1:
	ld b,0
	ld c,a
	ret
proplen2:				;one length byte, size 1 or 2
	bit 6,c				;8
	jp z,proplen3		;10
	ld bc,2				;10
	ret
proplen3:
	ld bc,1				;10
	ret

; Detach the object ID DE from its parent/siblings. (The parent/sibling
; record of DE itself is not modified here.)
tempparent:  .word 0
tempsibling: .word 0
detach:
	ld (temp),de
	call parent
	ld (tempparent),bc
	ld a,b
	or c
	ret z				;already has no parent, done
	ld d,b
	ld e,c
	call child
	ld hl,(temp)
	or a
	sbc hl,bc
	jp z,detach2
detach1:				;parent has children, remove from siblings
	ld (tempsibling),bc
	ld d,b
	ld e,c
	call sibling
	ld a,b
	or c
	ret z
	ld hl,(temp)
	sbc hl,bc
	jp nz,detach1
	ld de,(temp)		;in sibling chain, bypass and finish
	call sibling
	ld de,(tempsibling)
	jp setsibling
detach2:				;parent's direct child, new child = sibling
	ld de,(temp)
	call sibling
	ld de,(tempparent)
	jp setchild

; Tests object DE, attribute C - if reset, returns A = 0, else A > 0
; Destroys AF, BC, DE, HL
testattr:
	call objaddr
testattr2:				;alternate entry where HL = start of attributes
	ld a,c
    srl a
    srl a
    srl a
    ld e,a
	ld d,0
    add hl,de
	call getbyte
	push af
	ld a,c
	and 7
	ld e,a
	ld d,0
	ld hl,attrmask
	add hl,de
	ld b,(hl)
	pop af
	and b
	ret

; ==============================================================================
; MEMORY MANAGEMENT
; ==============================================================================

; A = *(HL+base), with caching of banked memory
; Destroys AF, HL
getbyte:
	ld a,h
	cp 192
	jr nc,getbytehigh
getbytelow:
	; below 48K, access directly
	add a,BASE
	ld h,a
	ld a,(hl)
	ret
getbytehigh:
	; above 48K, banked cache
	ld a,(lastread)
	cp h
	jr nz,getbytecheck
	; already cached as last read, access directly
	ld a,(lastread+1)
	ld h,a
	ld a,(hl)
	ret
getbytecheck:
	; not last read, look for cached page
	push bc
	push de
	ex de,hl
	call findcache
	jr nz,getbytecache
	; already cached, access directly
	ld (lastread),de	; update lastread
	ld (lastread+1),a
	ld d,a
	ld a,(de)
	pop de
	pop bc
	ret
getbytecache:
	; not already cached, cache it first
	ld a,d
	ld (lastread),a		; update lastread
	xor a
	ld (cacheaddr),de
	ld (cacheaddr+2),a
	call cachepage
	ld hl,(cacheaddr)
	ld a,h
	ld (lastread+1),a	; finish updating lastread
	ld a,(hl)
	pop de
	pop bc
	ret

; BC = *(HL+base), big-endian, with caching of banked memory
; Destroys AF, BC, HL
getword:
	ld a,h
	cp 191
	jr nc,getwordhigh
getwordlow:
	; below 48K, access directly
	add a,BASE
	ld h,a
	ld b,(hl)
	inc hl
	ld c,(hl)
	ret
getwordhigh:
	; potentially above waterline, use getbyte
	push de
	push hl
	call getbyte
	pop hl
	inc hl
	push af
	call getbyte
	ld c,a
	pop af
	ld b,a
	pop de
	ret

; *(HL+base) = C, with caching of banked memory
; Destroys AF, BC, HL
putbyte:
	ld a,h
	cp 192
	jr nc,putbytehigh
putbytelow:
	; below 48K, access directly
	add a,BASE
	ld h,a
	ld (hl),c
	ret
putbytehigh:
	; above 48K, banked cache (inefficient, but this is a relatively rare state)
	push de
	ex de,hl			; faster than PUSH HL since findcache preserves DE
	push bc
	call findcache
	pop bc
	ex de,hl
	jr nz,putbytecache
	; already cached, access directly + in banked memory
	ld h,a
	ld (hl),c
	; (fall through)
putbytecache:
	; write in banked memory
	ld de,0x4000		; -0xC000
	add hl,de
	ld de,(bankaddrs+12)
	add hl,de
	ld a,(bankaddrs+14)	; block 4 bank -> A
	ld b,c
	rst #0x20
	.word #0x812D		; Banking_WriteByte
	pop de
	ret
	
; *(HL+base) = BC, big-endian, with caching of banked memory
; Destroys AF, BC, HL
putword:
	ld a,h
	cp 191
	jr nc,putwordhigh
	add a,BASE
putwordlow:
	; below 48K, access directly
	ld h,a
	ld (hl),b
	inc hl
	ld (hl),c
	ret
putwordhigh:
	; potentially above waterline, use putbyte
	push hl
	push bc
	ld c,b
	call putbyte
	pop bc
	pop hl
	inc hl
	call putbyte
	ret

; A = *pc++, with caching of banked memory
; Destroys AF, HL
pcbyte:
	ld hl,(pc)			;16
	ld h,0				;7 - self-modifying
	ld a,(hl)			;7
	; increment pc and check for page boundary
	ld hl,pc			;10
	inc (hl)			;11
	ret nz				;11 - fastest path: 62 cycles
	inc hl				;6
	inc (hl)			;11
	jp nz,pcincdone		;10
	inc hl				;6
	inc (hl)			;11
pcincdone:
	push af				;11
	call pcupdate		;17
	pop af				;11
	ret					;10

; PC has crossed a page boundary, update high byte of pcbyte
; Destroys AF, HL
pcupdate:
	ld a,(pc+2)
	or a
	jr nz,pcupdatehigh
	ld a,(pc+1)
	cp 192
	jr nc,pcupdatehigh
pcupdatelow:
	; below 48K, direct access
	ld a,(pc+1)
	add a,BASE
	ld (pcbyte+4),a
	ret
pcupdatehigh:
	; above 48K, banked cache
	push bc
	push de
	ld de,(pc+1)
	call findcache
	jr nz,pcupdatecache
pcupdatefound:
	; page already cached, update pcbyte to point to it
	ld (pcbyte+4),a
	pop de
	pop bc
	ret
pcupdatecache:
	; page not already cached, cache it
	ld de,(pc)
	ld a,(pc+2)
	ld (cacheaddr),de
	ld (cacheaddr+2),a
	call cachepage
	; update pcbyte
	ld a,(cacheaddr+1)
	ld (pcbyte+4),a
	pop de
	pop bc
	ret
	
; Get global variable A -> BC.
; A is *not* pre-subtracted for 16, i.e., global 0 = 16.
; Destroys AF, BC, HL.
getglobal:
	sla a
	ld l,a
	ld a,GLOBALS
	adc a,0
	ld h,a
	ld c,(hl)
	inc hl
	ld b,(hl)
	ret

; Find the oldest cached page and overwrite it with the cache needed for the
; address in cacheaddr. Updates cacheaddr+1 to match the newly cached page (so
; cacheaddr[0,1] becomes a pointer to the data requested).
; Destroys AF, BC, DE, HL
cachepage:
    ; preload PC into CPs to save some cycles
    ld a,(pc+2)
    ld (cppc_h+1), a
    ld a,(pc+1)
    ld (cppc_l+1), a
    ld bc,CACHECOUNT*256
    ld de,0
    ld hl,cachepages+1
cachepageloop:
    inc l               ; point to age
    inc (hl)            ; increment age
    ld a,(hl)
    cp c                ; check against oldest age
    jr c,cachepageskip
    dec l               ; point to high byte
    ld a,(hl)
cppc_h:
    cp 0                ; cp (pc+2) 
    jr nz,cachepagehlegal
    dec l               ; point to low byte
    ld a,(hl)
cppc_l:
    cp 0                ; cp (pc+1)
    jp nz,cachepagellegal
    ; skip PC
    inc l
    inc l
    jp cachepageskip
cachepagellegal:
    inc l
cachepagehlegal:
    inc l
    ld c,(hl)
    inc (hl)            ; current highest victim age +1 - reduces cache misses by ~1%
    ld e,d
cachepageskip:
    inc l               
    inc l               ; advances HL to next entry's high byte
    inc d
    djnz cachepageloop
    push de             ; save best page index (E)
    ; register page in cachepages (HL = cachepages + E*3)
    ld hl,cachepages
    ld a,e
    add a,a
    add a,e
    add a,l
    ld l,a
    ld de,(cacheaddr+1)
    ld (hl),e
    inc l
    ld (hl),d
    inc l
    ld (hl),1
    xor a
    ld (lastread), a
    ; cache the page - index in bankaddrs is (addr/256) >> 4 & 0xFC
    ld a,e
    and 0x3F
    ld c,a              ; C = bank offset
    ld a,e              ; E->A for faster shifting
    srl d
    rra
    srl d
    rra
    srl d
    rra
    srl d
    rra
    and 0xFC
    ld e,a
    ld hl,bankaddrs
    add hl,de
    ld e,(hl)			; DE = source address, from bankaddrs
    inc hl
    ld d,(hl)
    inc hl
    ld a,d				; DE == 0 -> load from disk
    or e
    jp z,cachepagefile
    ld a,c				; add offset (addr & 0x3F00)
    add a,d
    ld d,a
    ld a,(bank)			; A = source and destination banks
    or (hl)
    pop bc				; HL = destination address, in cache
    ld b,a              ; back up A
    ld a,CACHEBASE
    add a,c
    ld (cacheaddr+1),a 	; (update cacheaddr en route)
    ld h,a
    ld l,0
    ld a,b              ; restore A
    ld bc,256			; BC = length
    ex de,hl
	;rst #0x30       	; WASTE TIME - avoids interrupt bug on WinApe (FIXME REMOVE)
	;nop
	rst #0x20
	.word #0x8130		; Banking_Copy
	nop
    ret

cachepagefile:
	; read from disk
	ld hl,(cacheaddr)
	ld l,0
	ld a,(cacheaddr+2)
	call fileseek
	pop bc				; HL = destination address, in cache
	ld a,CACHEBASE
	add a,c
	ld (cacheaddr+1),a	; (update cacheaddr en route)
	ld h,a
	ld l,0
	jp fileread

; Check whether DE = two high bytes of Z-address is cached.
; - If found: Returns Z, HL = age byte address, and A = high byte of cache's address
; - If not found: Returns NZ.
; Destroys AF, BC, HL, preserves DE
findcache:
	ld hl,cachepages
	ld b,CACHECOUNT
	ld c,CACHEBASE
findcacheloop:
	ld a,(hl)
	inc l
	cp e
	jr nz,findcachenext
	ld a,(hl)
	cp d
	jr z,findcachefound
findcachenext:
	inc l
	inc l
	inc c
	djnz findcacheloop
	ret				; NZ set by INC C above
findcachefound:
	inc l
	xor a			; sets Z
	ld (hl),a 		; reset age
	ld a,c
	ret
	
; Invalidate the cached page DE, if present.
; Destroys AF, BC, HL.
invalidate:
	xor a
	ld (lastread),a
	call findcache
	ret nz
	xor a
	dec hl
	ld (hl),a
	dec hl
	ld (hl),a
	ret

; ==============================================================================
; ZSCII ENCODING/DECODING
; ==============================================================================

alphabet:	.word alphabet0
alphabet0:
    .byte ' ',0,0,0,0,0
	.byte 'a','b','c','d','e','f','g','h','i','j','k','l','m'
	.byte 'n','o','p','q','r','s','t','u','v','w','x','y','z'
alphabet1:
    .byte ' ',0,0,0,0,0
	.byte 'A','B','C','D','E','F','G','H','I','J','K','L','M'
	.byte 'N','O','P','Q','R','S','T','U','V','W','X','Y','Z'
alphabet2:
    .byte ' ',0,0,0,0,0
	.byte 255, 13,'0','1','2','3','4','5','6','7','8','9','.'
	.byte ',','!','?','_','#', 39, 34,'/', 92,'-',':','(',')'
    
diacritics:
    .byte 'a','e', 'o','e', 'u','e', 'A','e', 'O','e', 'U','e', 's','s', '>','>', '<','<'
    .byte 'e',0,   'i',0,   'y',0,   'E',0,   'U',0,   'a',0,   'e',0,   'i',0,   'o',0,   'u',0,   'y',0
    .byte 'A',0,   'E',0,   'I',0,   'O',0,   'U',0,   'Y',0,   'a',0,   'e',0,   'i',0,   'o',0,   'u',0
    .byte 'A',0,   'E',0,   'I',0,   'O',0,   'U',0,   'a',0,   'e',0,   'i',0,   'o',0,   'u',0,   'A',0
    .byte 'E',0,   'I',0,   'O',0,   'U',0,   'a',0,   'A',0,   'o',0,   'O',0,   'a',0,   'n',0,   'o',0
    .byte 'A',0,   'N',0,   'O',0,   'a','e', 'A','E', 'c',0,   'C',0,   't','h', 't','h', 'T','h', 'T','h'
	.byte 'L',0,   'o','e', 'O','E', '!',0,   '?',0

textstatus: .byte 0
zsciistate:	.byte 0        	; 0=normal, 1-3=abbrev, 4=code part 1, 5=code part 2
buildchar:  .byte 0

; Contiguous memory block allows a fast 5-byte ldir backup for abbreviations
zcharbuf:   .ds 3          	; buffers the 3 extracted z-chars
zcharleft:  .byte 0        	; z-chars left in current word
zchardone:  .byte 0        	; is current word end of string? (1 = done)
abackup:    .ds 5          	; state backup for abbreviation mode

; Unpacks the ZSCII text at PC to the buffer at DE, which is presumed to fall
; in the range (BUFFER, BUFFER+255). On exit, DE = zero-terminator, PC = byte
; after ZSCII; CF means early termination due to running out of space in BUFFER,
; which the caller should handle and call zscii again to resume.
; Destroys AF, BC, DE, HL.
zscii:
    xor a
    ld hl,textstatus
    or (hl)
    jr nz,zsciiloop			; NZ = interrupted, resume without clearing
zsciinew:
    inc (hl)
    call zsciiclear
zsciiloop:
    ld a,e
    cp 253
    jr nc,zsciipause		; out of space, interrupt
    call zsciichar			; handle a z-char
    jp zsciiloop
zsciidone:
	pop hl					; throw away return address
    ld a,(textstatus)		; done with textstatus = 2: end abbreviation
    cp 2
    jr z, zsciiabbrevdone
    xor a					; done completely, zero-terminate
    ld (de),a
    ld (textstatus),a
    ret

zsciichar:
    ld a,(zcharleft)
    or a
    jr nz,zsciicharnext
	; need a new 2-byte read
    ld a,(zchardone)
    dec a
    jp z,zsciidone
    call pcbyte
    ld b,a
    call pcbyte
    ld c,a
    ld a,b					; extract end bit
    rlca
    and 1
    ld (zchardone),a
    ld a,b					; extract char 1
    rrca
    rrca
    and 0x1F
    ld (zcharbuf+2),a
    ld a,c					; extract char 2
    rlca
    rlca
    rlca
    and 0x07
    ld h,a
    ld a,b
    rlca
    rlca
    rlca
    and 0x18
    or h
    ld (zcharbuf+1),a
    ld a,c					; extract char 3
    and 0x1F
    ld (zcharbuf+0),a
    ld a,3
    ld (zcharleft),a
zsciicharnext:
    ld hl,zcharleft
    dec (hl)
    ld a,(hl)
    ld hl,zcharbuf
    ld c,a
    ld b,0
    add hl,bc
    ld a,(hl)
	; fall through
	
zsciiout:
	; handle the z-char
    ld hl,zsciistate
    ld c,(hl)
    inc c
    dec c					; Z = nonzero state (without trashing A)
    jr nz,zsciihandle
    or a
    jr z,zsciilookup		; char 0: space (normal lookup)
    cp 6
    jr c,zsciispecial		; char 1-5: command
zsciilookup:
    ld hl,(alphabet)		; char >6: normal alphabet lookup
    ld c,a
    ld b,0
    add hl,bc
    ld a,(hl)
    ld hl,alphabet0
    ld (alphabet),hl
    inc a					; lookup was 255: starts 10-bit code
    jr z, zsciicode
    dec a
    ld (de),a
    inc e
    ret
zsciispecial:
    cp 4					; char 4-5: set alphabet
    jr nc,zsciialpha
    ld (zsciistate),a		; char 1,2,3: wait for abbreviation z-char
    ret
zsciialpha:
    ld hl,alphabet1
    jr z,zsciisetalpha		; reuse previous cp to determine alphabet
    ld hl,alphabet2
zsciisetalpha:
    ld (alphabet),hl
    ret
zsciicode:
    ld a,4
    ld (zsciistate),a
    ret

zsciihandle:
	; handle a preexisting nonzero state
    ld b,a					; B = current char
    ld a,c					; C = existing state
    ld (hl),0				; reset state
    cp 4
    jr c,zsciiabbrev		; state 1-3: abbreviation
    ld a,b
    jr z,zsciicode1         ; state 4: build code 1
zsciicode2:					; state 5: build code 2
    ld c,a
    ld a,(buildchar)
    rrca
    rrca
    rrca
    and 0xE0
    or c
    cp 155
    jr nc,zsciicode2ext
zsciicode2ascii:			; normal ASCII or function key
    ld (de),a
    inc e
    ret
zsciicode1:
    ld (buildchar),a
    ld a,5
    ld (zsciistate),a
    ret
	
zsciiabbrev:
	; start an abbreviation
    push de
    ld hl,textstatus
    inc (hl)    
    ld de,(BASEFULL+24)		; HL = abbreviation table
    ld h,e
	ld l,d
    dec a					; A = state, B = index
    rrca
    rrca					; A = 0, 64, 128
    add a,b
    add a,b
	ld d,0
    ld e,a
    add hl,de				; HL = abbreviation pointer
    push hl
    ld hl,zcharbuf			; back up prior state
    ld de,abackup
    ld bc,5
    ldir
    call pushpc
    pop hl
    call getword			; PC = abbreviation
    sla c
    rl b
    ld (pc),bc
    xor a
    ld (pc+2),a    
    call pcupdate
    pop de
    call zsciiclear
	jp zsciiloop

zsciiabbrevdone:
	; finish an abbreviation
    dec a
    ld (textstatus),a
    push de
    call zsciiclear			; reset and restore
    ld hl,abackup
    ld de,zcharbuf
    ld bc,5
    ldir
    call poppc
    pop de
    jp zsciiloop

zsciiclear:
	; reset stream state
    xor a
    ld (zsciistate),a
    ld (zcharleft),a
    ld (zchardone),a
    ld hl,alphabet0
    ld (alphabet),hl
    ret

zsciicode2ext:
	; output diacritics (also used by PRINTC)
    ld hl,(stream3i)
    rlc l
    jr nz,zsciicode2ascii	; no diacritics in Stream 3
    ld h,0
    ld l,a
    add hl,hl
    ld bc,diacritics-310
    add hl,bc
    ld a,(hl)
    ld (de),a
    inc hl
    inc e
    ld a,(hl)
    or a
    ret z
    ld (de),a
    inc e
    ret

zsciipause:
	; interrupted: zero-terminate and return CF
    xor a
    ld (de),a
    scf
    ret

; Encodes the ASCII word at BUFFER+0 to a ZSCII dictionary word at BUFFER+64.
; Uses BUFFER+192 as a temporary array.
; Destroys AF, BC, DE, HL, IX.
encode:
	ld a,3				; patched to 2 in v3
    push af
    ld ix,BUFFER
    ld de,BUFFER+192	; temporary buffer for unpacked chars
encodecharloop:
    ld a,(ix+0)
    inc ix
    or a
    jr z,encodepad
    ld hl,alphabet0
    ld bc,96            ; search alphabets
    cpir
    jr nz,encodehigh
    ; match found - remainder C is an inverted index
    ld a,c
    cp 64               ; C >= 64 means A0 (no shift)
    jr nc,encodenoshift
    cp 32               ; C >= 32 means A1 (shift 4)
    ld a,4
    jr nc,encodeshift
    inc a               ; C < 32 means A2 (shift 5)
encodeshift:
    call encodeemit
    jr z,encodepack
encodenoshift:
    ld a,95
    sub c               ; convert C back to forward index (0 to 95)
    and 31              ; extract bottom 5 bits for the Z-char
encodenoshemit:
    call encodeemit
    jr nz, encodecharloop
    jr encodepack
encodehigh:
    ld a,5              ; shift to A2
    call encodeemit
    jr z,encodepack
    ld a,6              ; emit ZSCII escape code
    call encodeemit
    jr z,encodepack
    ld a,c
    rlca
    rlca
    rlca
    and 7               ; extract top 5 bits of the 10-bit value
    call encodeemit
    jr z,encodepack
    ld a,c
    and 31              ; extract bottom 5 bits
    jr encodenoshemit
encodepad:
    ld a,5              ; pad word with 5
    call encodeemit
    jr nz,encodepad
	; else fall through
encodepack:				; pack z-chars into BUFFER+64
    pop af              ; restore word_count (2 or 3)
	.byte 0xDD
    ld l,a
    ld hl,BUFFER+192
    ld de,BUFFER+64
encodepackloop:
    ld a,(hl)
    inc hl
    add a,a
    add a,a
    ld c,a
    ld a,(hl)
    rrca
    rrca
    rrca
    ld b,a
    and 3
    or c
    ld (de),a
    inc de
    ld a,b
    and 0xE0
    inc hl
    or (hl)
    inc hl
    ld (de),a
    inc de
	.byte 0xDD
    dec l
    jr nz,encodepackloop
    ex de,hl			; set high byte of end
    dec hl
    dec hl
    set 7,(hl)
    ret
encodeemit:				; store z-char to DE
    ld (de),a
    inc de
    ld a,e
encodepatch1:
    cp 0xD2				; BUFFER+210, so Z flag sets when 9 chars are written - patched to 0xCF on v3
    ret

; ==============================================================================
; FILESYSTEM ROUTINES
; ==============================================================================

; Sends the message in MSGBUF to the system manager and waits for the matching
; response MSGBUF[0]+128. On exit, MSGBUF contains the response.
; Destroys AF, BC, DE, HL.
funcresp: .byte 0
filefunc:
	push ix
	push iy
	ld a,(MSGBUF)
	ld (funcresp),a
funcsend:
	ld iy,MSGBUF
	ld a,(procid)
	.byte 0xDD
	ld l,a
	ld a,3
	.byte 0xDD
	ld h,a
	;rst #0x30      		; WASTE TIME - avoids interrupt bug on WinApe (FIXME REMOVE)
	;nop	
	rst #0x10				;send message
	nop
	.byte 0xDD
	ld a,l
	cp 1
	jr z,funcloop			;failed = idle and try again
	rst #0x30
	nop
	jp funcsend
funcloop:
	rst #0x30
	nop
	ld iy,MSGBUF
	ld a,(procid)
	.byte 0xDD
	ld l,a
	ld a,3
	.byte 0xDD
	ld h,a
	rst #0x18				;wait for answer
	nop
	.byte 0xDD
	dec l
	jr nz,funcloop
	ld a,(MSGBUF)
	sub 128
	ld e,a
	ld a,(funcresp)
	cp e
	jr nz,funcloop
	pop iy
	pop ix
	ret

; Seeks the open file to AHL.
; Destroys AF, BC, DE, HL.
fileseek:
	ld (MSGBUF+10),hl		;MSGBUF[10] = 0AHL
	ld (MSGBUF+12),a
	xor a
	ld (MSGBUF+13),a
	ld hl,MSGBUF
	ld (hl),26				;MSGBUF[0] = 26
	inc hl
	ld (hl),22				;MSGBUF[1] = 22
	inc hl
	inc hl
	ld a,(fd)
	ld (hl),a				;MSGBUF[3] = fd
	inc hl
	xor a
	ld (hl),a				;MSGBUF[4] = SEEK_SET
	jp filefunc

; Reads 256 bytes from the open file to HL.
; Destroys AF, BC, DE, HL.
fileread:
	ld (MSGBUF+8),hl		;MSGBUF[8] = HL
	ld hl,MSGBUF
	ld (hl),26				;MSGBUF[0] = 26
	inc hl
	ld (hl),20				;MSGBUF[1] = 20
	inc hl
	inc hl
	ld a,(fd)
	ld (hl),a				;MSGBUF[3] = fd
	inc hl
	ld hl,0x0100
	ld (MSGBUF+4),hl		;MSGBUF[4] = 256
	ld a,(bankraw)
	ld (MSGBUF+6),a			;MSGBUF[6] = bank
	jp filefunc

; ==============================================================================
; LEXER
; ==============================================================================

lexiptr:  .word 0			; input pointer
lexipos:  .byte 0           ; input counter
lexoptr:  .word 0			; output pointer
lexdict:  .word 0			; actual dictionary start
leximax:  .byte 0           ; max characters to input
lexomax:  .byte 0           ; max words to output
lexcount: .byte 0			; word count
lexstart: .byte 0           ; current word start
lexwlen:  .byte 0           ; current word length
lexelen:  .word 0           ; dictionary entry length
lexdlen:  .word 0           ; dictionary entry count

lex:
	; set up variables
	xor a
	ld (lexcount),a
	ld hl,(operands)
	inc hl
	call getbyte
	or a					; if no input, done (works for both v3, where input is zero-terminated, and v5, where this is the length)
	jp z,lexdone
lexpatch1:
	ld (leximax),a			; patched to CALL LEXLEN in v3
	ld hl,(operands)
	inc hl
lexpatch2:
	inc hl					; patched to NOP in v3
	ld (lexiptr),hl
	ld hl,(operands+2)
	call getbyte
	ld (lexomax),a
	ld hl,(operands+2)
	inc hl
	inc hl
	ld (lexoptr),hl
	ld hl,(operands+4)
	ld a,h
	or l
	jp nz,lexcopysep
	ld a,(BASEFULL+8)		; dict = 0 means load default
	ld h,a
	ld a,(BASEFULL+9)
	ld l,a
	ld (operands+4),hl
	
	; copy separators table offline for speed
lexcopysep:
	ld (lexdict),hl
	call getbyte
	inc a
	ld b,a
	ld de,BUFFER+128
	ld hl,(lexdict)
	call copyfrom

	; copy word/dictionary length and save actual start
	push hl
	call getbyte
	pop hl
	ld d,0
	ld e,a
	ld (lexelen),de
	inc hl
	push hl
	call getword
	pop hl
	inc hl
	inc hl
	ld (lexdlen),bc
	ld (lexdict),hl
	
	; process words
lexloop:
	ld a,(leximax)
	or a
	jp z,lexdone			; out of input characters
	ld a,(lexomax)
	or a
	jp z,lexdone			; out of output space
	call lexword
	ld a,(BUFFER)
	or a
	jp z,lexloop			; zero word = skip (happens with multiple separators in a row)
	ld hl,lexcount			; valid word = increment output and parse
	inc (hl)
	ld hl,lexomax
	dec (hl)
	call lexfind
	jp lexloop

	; done, write number of parsed words
lexdone:
	ld a,(lexcount)
	ld c,a
	ld hl,(operands+2)
	inc hl
	call putbyte
	xor a
	ret
	
	; get length of buffer before zero-terminator (v3 only) -> (leximax)
	; Destroys AF, BC, DE, HL
lexlen:
	ld hl,(operands)
	inc hl
	ld bc,0
lexlen1:
	push hl
	call getbyte
	pop hl
	inc hl
	or a
	inc bc
	jp nz,lexlen1
	ld a,c
	ld (leximax),a
	ret

; Get the next word from text-buffer, incrementing lexiptr and setting lexstart
; and lexwlen.
; Destroys AF, BC, DE, HL.
lexword:
	ld hl,(lexiptr)	
	ld de,(operands)
	xor a
	ld (lexwlen),a
	sbc hl,de
	ld a,l
	ld (lexstart),a
	ld de,BUFFER
lexwordloop:
	ld hl,(lexiptr)
	inc hl
	ld (lexiptr),hl
	dec hl
	call getbyte
	or a					; 0 = non-writing separator
	jr z,lexworddone
	cp 32					; space = non-writing separator
	jr z,lexworddone
	ld hl,BUFFER+128		; check for writing separator
	ld b,(hl)
lexwordseploop:
	inc hl
	ld c,(hl)
	cp c
	jr z,lexwordissep
	djnz lexwordseploop
	ld (de),a				; not a separator, write it out
	inc de
	ld hl,lexwlen
	inc (hl)
	ld hl,leximax
	dec (hl)
	jr z,lexworddone2		; out of characters
	jp lexwordloop
lexwordissep:
	or a					; is this the first character in the word?
	ld hl,BUFFER
	sbc hl,de
	jr z,lexwordisjustsep
	ld hl,(lexiptr)			; no: rewind and finish
	dec hl
	ld (lexiptr),hl
	jp lexworddone2
lexwordisjustsep:			; yes: write and finish
	ld (de),a
	inc de
	ld hl,lexwlen
	inc (hl)
	; fall through
lexworddone:
	ld hl,leximax
	dec (hl)
lexworddone2:				; done, zero-terminate
	xor a
	ld (de),a
	ret

; Encodes the ASCII word in BUFFER to ZSCII and finds it in the current
; dictionary. Output is written to (lexoptr) and pointers are incremented.
; Destroys AF, BC, DE, HL.
lexsearch:		.word 0		; dictionary search pointer
lexsearchlen: 	.word 0		; dictionary search words remaining
lexfind:
	call encode
	ld hl,(lexdlen)
	ld a,h					; does the dictionary actually have words?
	or l 
	jp z,lexfindfail
	bit 7,h					; is the dictionary ordered (positive) or unordered (negative)?
	jp z,lexfindord			; if positive, parse as ordered
	; else fall through
	
; unordered search - slow direct search algorithm
lexfindunord:
	xor a					; negate HL
	sub l
	ld l,a
	sbc a,a
	sub h
	ld h,a
	ld (lexsearchlen),hl
	ld hl,(lexdict)
	ld (lexsearch),hl
lexfinduloop:
	call lexcomp
	jp nz,lexfindunext
	; found it, write and return
	ld bc,(lexsearch)
	jp lexfindwrite
lexfindunext:
	; not that one, increment and continue
	ld hl,(lexsearchlen)
	dec hl
	ld a,h
	or l
	jr z,lexfindfail
	ld (lexsearchlen),hl
	ld hl,(lexsearch)
	ld de,(lexelen)
	add hl,de
	ld (lexsearch),hl
	jp lexfinduloop
	
; ordered search - faster binary chop algorithm
lexfindlow:    .word 0  	; lower bound index
lexfindhigh:   .word 0      ; upper bound index
lexfindord:
    ; initialize bounds: high = len - 1, low = 0
	dec hl
    ld (lexfindhigh),hl
    ld hl,0
    ld (lexfindlow),hl
lexfindoloop:
    ; bounds check: high - low; if low > high fail
    ld hl,(lexfindhigh)
    ld de,(lexfindlow)
    or a
    sbc hl,de               ; HL = high - low
    jp c,lexfindfail        ; low > high -> fail
    srl h					; hl = midpoint = (high - low) / 2 + low
    rr l
    add hl,de
    push hl
    ex de,hl				; hl *= lexelen
    ld hl,0
    ld a,(lexelen)
    ld b,a
lexfindomul:
    add hl,de
    djnz lexfindomul
    ld de,(lexdict)			; get dictionary address
    add hl,de
    ld (lexsearch),hl
    call lexcomp            ; compare
    pop hl
    jr z,lexfindoyes
    jr c,lexfindogrtr       ; dict > buffer -> move down (else fall through)
    inc hl                  ; hl is mid, so make it mid + 1
    ld (lexfindlow),hl
    jp lexfindoloop
lexfindogrtr:
    ld a,h
    or l
    jp z,lexfindfail        ; mid = 0, target is lower than first entry (fail)
    dec hl                  ; hl is mid, so make it mid - 1
    ld (lexfindhigh),hl
    jp lexfindoloop
lexfindoyes:				; success, load matched address
    ld bc,(lexsearch)
    jp lexfindwrite
	
; comparison routine: compare BUFFER+64 with (lexsearch).
;   Z = match
;   NZ = no match:
;     C = dict > buffer
;     NC = dict < buffer
; Destroys AF, BC, DE, HL.
lexcomp:
	ld hl,(lexsearch)
	push hl
	call getbyte
	pop hl
	ld b,a
	ld a,(BUFFER+64)
	cp b
	ret nz
	inc hl
	push hl
	call getbyte
	pop hl
	ld b,a
	ld a,(BUFFER+65)
	cp b
	ret nz
	inc hl
	push hl
	call getbyte
	pop hl
	ld b,a
	ld a,(BUFFER+66)
	cp b
	ret nz
	inc hl
	push hl
	call getbyte
	pop hl
	ld b,a
	ld a,(BUFFER+67)
	cp b
lexcompatch:
	ret nz						; patched to ret on v3
	inc hl
	push hl
	call getbyte
	pop hl
	ld b,a
	ld a,(BUFFER+68)
	cp b
	ret nz
	inc hl
	push hl
	call getbyte
	pop hl
	ld b,a
	ld a,(BUFFER+69)
	cp b
	ret

; final outcome	
lexfindfail:
	; failed, write 0 if applicable
	ld a,(operands+6)			; check "write on zero" flag
	or a
	jp nz,lexfindfail2
	ld bc,0
	; fall through
lexfindwrite:
	ld hl,(lexoptr)
	call putword
	ld hl,(lexoptr)
	inc hl
	inc hl
	ld a,(lexwlen)
	ld b,a
	ld a,(lexstart)
	ld c,a
	call putword
	ld hl,(lexoptr)
	ld de,4
	add hl,de
	ld (lexoptr),hl
	ret
lexfindfail2:					; not writing on zero, so just skip ahead
	ld de,4
	add hl,de
	ld (lexoptr),hl
	ret

; ==============================================================================
; I6 ACCELERATION
; ==============================================================================

; The start of this section is overwritten by USL in v3.
uslentry:

; OC__Cl - the original consumes 20-50% (!) of all cycles in many I6 games.
i6occl:
	call parseops
	ld de,(operands+2)	; DE = obj
	ld bc,(operands+4)	; BC = cla
	ld a,d
	or e
	jr z,i6occlreg		; obj == 0
	bit 7,d
	jr nz,i6occlreg		; obj > 32767, skip to region (otherwise following logic fails)
	ld hl,(BASEFULL+56)	; HL = -(largest_object - 254)
	add hl,de
	bit 7,h
	jr z,i6occlreg		; obj > largest_object - 255:
	; regular object?
	ld a,b
	or a
	jr nz,i6occltest 	; cla > 255: property test
	ld a,c
	cp 5
	jr c,i6occlmeta	    ; cla < 5: metaclass
	; fall through
	
i6occltest:
	; test property 2
	ld a,2
	call propfind
	or a
	jp z,store0			; no property 2: store 0
	call proplen
	ld de,(operands+4)	; DE = cla
i6occlloop:
	push hl
	call getbyte
	pop hl
	cp d
	jr nz,i6occlskip
	inc hl
	push hl
	call getbyte
	pop hl
	cp e
	jp z,store1			; found match, return True
	dec hl
i6occlskip:
	inc hl
	inc hl
	dec bc
	dec bc
	ld a,b
	or c
	jp nz,i6occlloop
	jp store0			; no match, return False
	
i6occlmeta:
	; test metaclass (switch statement, less common)
	cp 3
	jp nc,store0		; cla == 3 or 4: store False
	ld hl,0xFFFB		; -5
	add hl,de
	jr nc,i6occlswitch1
	push bc
	call parent
	dec bc
	ld a,b
	or c
	pop bc
	jr nz,i6occlswitch2
i6occlswitch1:			; matched case
	dec c
	jp z,store1			; cla == 1: store True
	jp store0			; cla == 2: store False
i6occlswitch2:			; unmatched case
	dec c
	jp z,store0			; cla == 1: store False
	jp store1			; cla == 2: store True
	
i6occlreg:
	; test region
	ld a,b
	or a
	jp nz,store0		; cla != 3 && cla != 4: store False
	ld a,c
	cp 3
	jp z,i6occlreg2
	cp 4
	jp nz,store0
i6occlreg2:
	ld hl,(operands+2)	; HL = obj
	push bc
	call zregion
	pop bc
	dec c				; (already know it's <256)
	ld a,l
	cp c
	jp z,store1			; obj == cla-1: store True
	jp store0			; else: store False
	
; I6 RA__Pr - the original consumes 5-20% of all cycles in many I6 games.
i6rapr:
	call parseops
	ld de,(operands+2)
	ld a,d				; obj == 0: store False
	or e
	jp z,store0
	ld hl,(operands+4)
	ld a,h				; prop == 0: store False
	or l
	jp z,store0
	ld a,l				; needed for propfind later
	ld bc,64			; prop < 64: store propfind
	sbc hl,bc			; NC here from OR E
	jp nc,i6raprfind
	call propfind
	or a
	jp z,store0
	call proplen
	jp store
i6raprfind:
	; search individual properties table
	ld a,3
	call propfind
	or a				; no property 3: store False
	jp z,store0
	call proplen
	call getword		; BC->HL = property table
	push bc
	ld de,(operands+4)	; DE = prop
	ld a,0xFB			; obj == self: mask top bit
	call getglobal
	ld hl,(operands+2)
	or a
	sbc hl,bc
	ld hl,0x0000		; obj != self: i6raprloopbit = NOP NOP
	jr nz,i6raprself
	ld hl,0xB8CB		; obj == self: i6raprloopbit = RES 7,B
	res 7,d				; (ensure DE doesn't have top bit)
i6raprself:
	ld (i6raprloopbit),hl
	pop hl
i6raprloop:
	push hl
	call getword
	ld a,b
	or c
	jp z,i6raprfail
i6raprloopbit:
	res 7,b				; self-modifying
	ld h,d
	ld l,e
	sbc hl,bc			; still NC from OR C
	jp nz,i6raprnext
i6raprfound:			; found: store address
	pop bc
	inc bc
	inc bc
	inc bc
	jp store
i6raprnext:				; next: skip length + 3
	pop hl
	inc hl
	inc hl
	ld b,h
	ld c,l
	call getbyte
	ld h,b
	ld l,c
	inc hl
	add a,l				; HL += A
	ld l,a
    adc a,h
    sub l
	ld h,a
	jp i6raprloop
i6raprfail:				; not found: store False
	pop hl
	jp store0

; I6 spaces inline loop
i6spaces:
	ld a,255
	call getglobal
	ld b,c
	ld hl,BUFFER
i6spacesloop:
	ld (hl),' '
	inc hl
	djnz i6spacesloop
	ld (hl),0
	jp print

; I6 Unsigned__Compare
i6ucomp:
	call parseops
	ld hl,(operands+2)
	ld de,(operands+4)
	or a
	sbc hl,de
	jp z,store0
	jp nc,store1
	ld bc,0xFFFF
	jp store
	
; I6 prop_len pattern with zero protection
i6ptsizess:
i6ptsizesv:
i6ptsizevs:
i6ptsizevv:
	call op2hlbc
	ld a,h
	or l
	jp z,store0
	ex de,hl
	ld a,c
	call propfind
	or a
	jp z,store0
	call proplen
	jp store

; I6 Z__Region
i6zregion:
	call parseops
	ld hl,(operands+2)
	call zregion
	jp store

; Z__Region logic: HL -> BC
; Destroys AF, BC, HL
zregion:
	ld a,h				; HL = 0: 0
	or l
	ld bc,0
	ret z
	bit 7,h
	jr nz,zregion2		; HL > 32767, skip object check (otherwise following logic fails)
	push hl
	ld bc,(BASEFULL+56)	; BC = -(largest_object - 254)
	add hl,bc
	bit 7,h
	pop hl
	ld bc,1
	ret nz				; HL <= max object: 1
zregion2:
	push hl
	ld bc,(BASEFULL+40) ; BC = first_string
	or a
	sbc hl,bc
	pop hl
	ld bc,3
	ret nc				; HL >= strings: 3
	ld bc,(BASEFULL+42) ; BC = first_routine
	or a
	sbc hl,bc
	ld bc,2
	ret nc				; HL >= routines: 2
	ld bc,0
	ret					; else: 0

; Get the first class of an object. (Mainly specific to Mulldoon Legacy, but
; almost single-handedly makes that game playable.)
i6fclass:
	call parseops
	ld de,(operands+2)
	ld a,2
	call propfind
	or a
	jp z,store1
	call proplen
	ld d,c
i6fclassloop:
	push hl
	call getword
	pop hl
	ld a,b
	or c
	jp z,i6fclassnext
	push hl
	push bc
	push bc
	pop de
	call parent
	or a
	ld hl,1
	sbc hl,bc
	pop bc
	pop hl
	jp z,store
i6fclassnext:
	inc hl
	inc hl
	dec d
	jr nz,i6fclassloop
	jp store1

; I6 objectloop (x in y) acceleration
i6objin:
	call pcbyte			; IYL = local variable
	.byte 0xFD
	ld l,a
	call getvar2		; DE/IX = starting object
	push bc
	pop ix
	ld d,b
	ld e,c
	call getvar			; BC = get tested parent
	call objaddr		; HL = search address
	ld de,6
	add hl,de
	ld d,b				; DE = tested parent
	ld e,c
i6objinloop:
	push hl
	call getword
	pop hl
	ld a,c				; (shorter to test E=C first, since often B=D=0)
	cp e
	jr nz,i6objinnext
	ld a,b
	cp d
	jr z,i6objinyes
i6objinnext:
	inc ix				; do not increment on success, since I6 loop does that
	ld bc,14
	add hl,bc
	ld bc,(BASEFULL+58)	; BC = highest object address
	ld a,l
	sub c
	ld a,h
	sbc a,b
	jp c,i6objinloop
i6objinno:
	xor a
	.byte 0x11			; slight insanity: skip the next instruction by turning it into LD DE,#013E
i6objinyes:
	ld a,1				; (opcode 3E 01)
	push af
	.byte 0xFD			; save IX -> variable
	ld a,l
	push ix
	pop bc
	call store2
	pop af
	jp branch
	
; ==============================================================================
; Z-MACHINE VERSION SUPPORT
; ==============================================================================

; Update flags and patch the terp for the correct Z-version, then JP 0xFF00.
; This routine is at the end because it can safely be overwritten by the buffer/
; operand tables, but the start of patch must not be after BUFFER!
patch:
	jp patchgen
patchops:
	; copy optable to OPLOW/OPHIGH (at start so we can overwrite end of patch)
	ld b,0
	ld hl,optable
	ld de,OPTABLES
patchopsloop1:
	ld a,(hl)
	inc hl
	inc hl
	ld (de),a
	inc de
	djnz patchopsloop1
	ld b,0
	ld hl,optable+1
patchopsloop2:
	ld a,(hl)
	inc hl
	inc hl
	ld (de),a
	inc de
	djnz patchopsloop2
	jp #0xFF00				;done, return

patchgen:
	; general settings
	ld a,(bankraw)			; (bank) = (bankraw << 4)
	rlca
	rlca
	rlca
	rlca
	ld (bank),a
	
	; set random seed from the idle counter
	ld hl,#0x8109
	rst #0x28
	set 1,e					; ensure DE != 0
	ld (rndseed),de

	; patch the object table offset directly into objaddr/objaddr3
	ld a,(BASEFULL+10)
	ld h,a
	ld a,(BASEFULL+11)
	ld l,a
	ld de,112
	push hl
	add hl,de
	ld (objaddrpatch+1),hl
	pop hl
	ld de,53
	add hl,de
	ld (objaddr3patch+1),hl

	; general flags
	ld hl,BASEFULL+31
	ld (hl),65				; terp version A
	ld hl,BASEFULL+38
	ld (hl),1				; font width in units
	ld hl,BASEFULL+39
	ld (hl),1				; font height in units
	ld hl,0x0101
	ld (BASEFULL+50),hl		; claim support for Standard 1.1
	
	; handle custom alphabets
	ld a,(BASEFULL+52)
	ld h,a
	ld a,(BASEFULL+53)
	ld l,a
	or h
	jp z,patchnoalpha
	; has one: overwrite alphabet tables
	ld b,26
	ld de,alphabet0+6
	call copyfrom
	ld b,26
	ld de,alphabet1+6
	call copyfrom
	ld b,24
	inc hl
	inc hl
	ld de,alphabet2+8
	call copyfrom
patchnoalpha:

	; update PC (in case starting routine is over the waterline)
	call pcupdate

	; patch unpack
	ld a,(BASEFULL)
	cp 8
	jp z,patchops			; default is v8
	cp 4
	jp z,patch4
	cp 5
	jp z,patch5
	; fall through for v3

patch3:
	; v3-specific flags
	ld a,(BASEFULL+1)
	and 0xEF
	or 0x60
	ld (BASEFULL+1),a
	bit 1,a					;time game: force scorenotify off
	jp z,patch3p
	res 0,a
	ld (scorenotify),a
patch3p:

	; patch terp
	ld hl,paramfill3		;call paramfill5 -> call paramfill3
	ld (parampatch+1),hl
	ld hl,bcoml				;icall1 -> bcom
	ld (bcompatchl),hl
	ld hl,bcoms
	ld (bcompatchs),hl
	ld hl,bcomv
	ld (bcompatchv),hl
	ld hl,fstack			;catch -> fstack
	ld (catchpatch),hl
	ld hl,encode+1			;encode 3 words -> 2 words
	ld (hl),2
	ld hl,encodepatch1+1
	ld (hl),0xCF
	ld hl,readvarpatch		;read -> not a store
	ld (hl),0xC9
	ld hl,savepatch			;save -> branch rather than store
	ld (hl),0x7B			;ld a,e
	inc hl					;jp branch
	ld (hl),0xC3
	ld hl,branch
	ld (savepatch+2),hl
	ld (restorepatch+1),hl	;restore -> branch rather than store
	ld hl,lexpatch1			;set leximax -> call lexlen
	ld (hl),0xCD
	ld hl,lexlen
	ld (lexpatch1+1),hl
	ld hl,lexpatch2			;read buffer increment -> nop
	ld (hl),0
	ld hl,lexcompatch		;last two bytes of word comparison -> ret
	ld (hl),0xC9
	ld hl,unpack+6			;unpack = x2
	ld (hl),0xC9
	ld hl,propfindpch1+1	;property length
	ld (hl),0x1F
	ld hl,propfindpch2+1
	ld (hl),0x1F
	ld hl,nextppatch+1
	ld (hl),0x1F
	ld hl,zwstrvarpatch+1	;word length
	ld (hl),4
	ld hl,parentpatch+1		;object length
	ld (hl),4
	ld hl,siblingpatch+1
	ld (hl),5
	ld hl,childpatch+1
	ld (hl),6
	ld hl,propaddr+1		;property table length
	ld (hl),7
	ld hl,setparentpch1+1
	ld (hl),4
	ld hl,setsiblingpch1+1
	ld (hl),5
	ld hl,setchildpch1+1
	ld (hl),6
	ld hl,parentpatch2		;jp getword -> call getbyte
	ld (hl),0xCD
	ld hl,siblingpatch2
	ld (hl),0xCD
	ld hl,childpatch2
	ld (hl),0xCD
	ld hl,getbyte			
	ld (parentpatch2+1),hl
	ld (siblingpatch2+1),hl
	ld (childpatch2+1),hl
	ld hl,putbyte			;jp putword -> jp putbyte
	ld (setparentpch2+1),hl
	ld (setsiblingpch2+1),hl
	ld (setchildpch2+1),hl
	ld de,proplen			;overwrite proplen with v3 version
	ld hl,proplenv3
	ld bc,proplenv3end-proplenv3
	ldir
	ld de,ptsizes			;overwrite ptsize with v3 version
	ld hl,ptsize3
	ld bc,ptsize3end-ptsize3
	ldir
	ld de,objaddr			;overwrite objaddr with v3 version
	ld hl,objaddr3
	ld bc,objaddr3end-objaddr3
	ldir
	ld de,uslentry			;overwrite I6 accelerations with USL
	ld hl,usl
	ld bc,uslend-usl
	ldir
	ld hl,uslentry
	ld (uslpatch),hl
	jp patchops

patch4:
	ld hl,paramfill3		;call paramfill5 -> call paramfill3
	ld (parampatch+1),hl
	ld hl,bcoml				;icall1 -> bcom
	ld (bcompatchl),hl
	ld hl,bcoms
	ld (bcompatchs),hl
	ld hl,bcomv
	ld (bcompatchv),hl
	ld hl,fstack			;catch -> fstack
	ld (catchpatch),hl
	; fall through

patch5:
	; flags
	ld a,(BASEFULL+1)
	and 0x7D
	or 0x3D
	ld (BASEFULL+1),a
	ld a,(BASEFULL+17)
	and 0xD7
	ld (BASEFULL+17),a
	xor a
	ld (BASEFULL+16),a
	
	; patches
	ld hl,unpack+11
	ld (hl),0xC9			;unpack = x4
	jp patchops
	
; v3 version of proplen
; (patched to overwrite proplen, so must be shorter)
proplenv3:
	inc hl
	ld b,0
	ld a,c
	rlca
	rlca
	rlca
	and 7
	inc a
	ld c,a
	ret
proplenv3end:

; 1OP:4 = PTSIZE (v3 version)
; (overwrites ptsize on patch, so must be shorter)
ptsize3:
	call op1hl		; 3 bytes = 19
	ld a,h			; 1 byte
	or l			; 1 byte
	jp z,store0		; 3 bytes
	dec hl			; 1 byte
	call getbyte	; 3 bytes
	ld c,a			; 1 byte
	call proplen	; 3 bytes
	jp store		; 3 bytes
ptsize3end:

; v3 version of objaddr
; (patched to overwrite objaddr, so it must be shorter)
objaddr3:
	ld h,d				;4
	ld l,e				;4
	add hl,hl			;11 - HL * 2
	add hl,hl			;11 - HL * 4
	add hl,hl			;11 - HL * 8
	add hl,de			;11 - HL * 9
objaddr3patch:
	ld de,0				;10 - patched on boot to table address + 53
	add hl,de			;11
	ret
objaddr3end:

; 0OP:12 = USL
; (overwrites I6 accelerations on patch, so cannot use JP or internal CALL)
usl:
	call pushpc
	; start with a space
	ld hl,BUFFER
	ld (hl),32
	; then object name from first global
	ld a,16
	call getglobal
	ld d,b
	ld e,c
	call objaddr
	call propaddr
	ld hl,1
	add hl,bc
	ld (pc),hl
	xor a
	ld (pc+2),a
	call pcupdate
	ld de,BUFFER+1
	call zscii
	; overflowed screen width?
	ld a,(BASEFULL+33)
	ld h,0
	ld l,a
	ld bc,BUFFER
	add hl,bc
	sbc hl,de
	jr nc,uslfill
	; yes, truncate and finish
	ld a,(BASEFULL+33)
	ld b,0
	ld c,a
	ld hl,BUFFER-4
	add hl,bc
	ld (hl),46		;.
	inc hl
	ld (hl),46		;.
	inc hl
	ld (hl),46		;.
	inc hl
	ld (hl),32		;space
	inc hl
	ld (hl),0
	call poppc
	ld l,RSTATUS
	scf
	ret
uslfill:
	; no, pad with spaces
	; on entry here, DE = zero-terminator, HL = bytes remaining in status line
	ld b,l
	ld a,32
uslfillloop:
	ld (de),a
	inc de
	djnz uslfillloop
	xor a
	ld (de),a
	; score or time?
	ld a,(BASEFULL+1)
	and 2
	jr nz,usltime
uslscore:
	; render score
	ld hl,-9
	add hl,de
	push hl
	ld a,17
	call getglobal
	ld h,b
	ld l,c
	pop de
	call printn
	ld a,47		;/
	ld (de),a
	inc de
	push de
	ld a,18
	call getglobal
	ld h,b
	ld l,c
	pop de
	call printn
	call poppc
	ld l,RSTATUS
	scf
	ret
usltime:
	; render time
	ld hl,-9
	add hl,de
	push hl
	ld a,17
	call getglobal
	ld a,l
	cp 11		;am or pm?
	jr c,usltimepm
	sub 12
	pop hl
	push hl
	ld bc,6
	add hl,bc
	ld (hl),80	;P
	inc hl
	ld (hl),77	;M
	pop de
	jr usltimehr
usltimepm:
	pop hl
	push hl
	ld bc,6
	add hl,bc
	ld (hl),65	;A
	inc hl
	ld (hl),77	;M
	pop de
usltimehr:
	or a
	jr nz,usltimehr1
	add a,12	;00 -> 12
usltimehr1:
	cp 9
	jr nc,usltimehr2
	inc de
usltimehr2:
	ld h,0
	ld l,a
	call printn
	ld a,58		;:
	ld (de),a
	inc de
	push de
	ld a,18
	call getglobal
	pop de
	ld h,0
	ld l,c
	cp 9
	jr nc,usltimemin2
	ld a,48		;0
	ld (de),a
	inc de
usltimemin2:
	call printn
	call poppc
	ld l,RSTATUS
	scf
	ret
uslend:

; ==============================================================================
; OPERAND TABLE
; ==============================================================================
; Defined here for convenience, but split into OPLOW/OPHIGH by patch.
org 0x2300
optable:
	.word nop2		; 00 = ---
	.word equalqss	; 01 = 2OP EQUAL? S,S
	.word lessqss	; 02 = 2OP LESS? S,S
	.word grtrqss	; 03 = 2OP GRTR? S,S
	.word dlessqss	; 04 = 2OP DLESS? S,S
	.word igrtrqss	; 05 = 2OP IGRTR? S,S
	.word inqss		; 06 = 2OP IN? S,S
	.word btstss	; 07 = 2OP BTST S,S
	.word borss		; 08 = 2OP BOR S,S
	.word bandss	; 09 = 2OP BAND S,S
	.word fsetqss	; 0A = 2OP FSET? S,S
	.word fsetss	; 0B = 2OP FSET S,S
	.word fclearss	; 0C = 2OP FCLEAR S,S
	.word setss		; 0D = 2OP SET S,S
	.word movess	; 0E = 2OP MOVE S,S
	.word getss		; 0F = 2OP GET S,S
	.word getbss	; 10 = 2OP GETB S,S
	.word getpss	; 11 = 2OP GETP S,S
	.word getptss	; 12 = 2OP GETPT S,S
	.word nextpss	; 13 = 2OP NEXTP S,S
	.word addss		; 14 = 2OP ADD S,S
	.word subss		; 15 = 2OP SUB S,S
	.word mulss		; 16 = 2OP MUL S,S
	.word divss		; 17 = 2OP DIV S,S
	.word modss		; 18 = 2OP MOD S,S
	.word call2ss	; 19 = 2OP CALL2 S,S
	.word icall2ss	; 1A = 2OP ICALL2 S,S
	.word colorss	; 1B = 2OP COLOR S,S
	.word throwss	; 1C = 2OP THROW S,S
	.word i6ptsizess; 1D = --- [used for I6 proplen]
	.word nop2		; 1E = ---
	.word nop2		; 1F = ---
	.word nop2		; 20 = --- [used by accelerations to skip 3 bytes]
	.word equalqsv	; 21 = 2OP EQUAL? S,V
	.word lessqsv	; 22 = 2OP LESS? S,V
	.word grtrqsv	; 23 = 2OP GRTR? S,V
	.word dlessqsv	; 24 = 2OP DLESS? S,V
	.word igrtrqsv	; 25 = 2OP IGRTR? S,V
	.word inqsv		; 26 = 2OP IN? S,V
	.word btstsv	; 27 = 2OP BTST S,V
	.word borsv		; 28 = 2OP BOR S,V
	.word bandsv	; 29 = 2OP BAND S,V
	.word fsetqsv	; 2A = 2OP FSET? S,V
	.word fsetsv	; 2B = 2OP FSET S,V
	.word fclearsv	; 2C = 2OP FCLEAR S,V
	.word setsv		; 2D = 2OP SET S,V
	.word movesv	; 2E = 2OP MOVE S,V
	.word getsv		; 2F = 2OP GET S,V
	.word getbsv	; 30 = 2OP GETB S,V
	.word getpsv	; 31 = 2OP GETP S,V
	.word getptsv	; 32 = 2OP GETPT S,V
	.word nextpsv	; 33 = 2OP NEXTP S,V
	.word addsv		; 34 = 2OP ADD S,V
	.word subsv		; 35 = 2OP SUB S,V
	.word mulsv		; 36 = 2OP MUL S,V
	.word divsv		; 37 = 2OP DIV S,V
	.word modsv		; 38 = 2OP MOD S,V
	.word call2sv	; 39 = 2OP CALL2 S,V
	.word icall2sv	; 3A = 2OP ICALL2 S,V
	.word colorsv	; 3B = 2OP COLOR S,V
	.word throwsv	; 3C = 2OP THROW S,V
	.word i6ptsizesv; 3D = --- [used for I6 proplen]
	.word nop2		; 3E = ---
	.word nop2		; 3F = ---
	.word nop2		; 40 = ---
	.word equalqvs	; 41 = 2OP EQUAL? V,S
	.word lessqvs	; 42 = 2OP LESS? V,S
	.word grtrqvs	; 43 = 2OP GRTR? V,S
	.word dlessqvs	; 44 = 2OP DLESS? V,S
	.word igrtrqvs	; 45 = 2OP IGRTR? V,S
	.word inqvs		; 46 = 2OP IN? V,S
	.word btstvs	; 47 = 2OP BTST V,S
	.word borvs		; 48 = 2OP BOR V,S
	.word bandvs	; 49 = 2OP BAND V,S
	.word fsetqvs	; 4A = 2OP FSET? V,S
	.word fsetvs	; 4B = 2OP FSET V,S
	.word fclearvs	; 4C = 2OP FCLEAR V,S
	.word setvs		; 4D = 2OP SET V,S
	.word movevs	; 4E = 2OP MOVE V,S
	.word getvs		; 4F = 2OP GET V,S
	.word getbvs	; 50 = 2OP GETB V,S
	.word getpvs	; 51 = 2OP GETP V,S
	.word getptvs	; 52 = 2OP GETPT V,S
	.word nextpvs	; 53 = 2OP NEXTP V,S
	.word addvs		; 54 = 2OP ADD V,S
	.word subvs		; 55 = 2OP SUB V,S
	.word mulvs		; 56 = 2OP MUL V,S
	.word divvs		; 57 = 2OP DIV V,S
	.word modvs		; 58 = 2OP MOD V,S
	.word call2vs	; 59 = 2OP CALL2 V,S
	.word icall2vs	; 5A = 2OP ICALL2 V,S
	.word colorvs	; 5B = 2OP COLOR V,S
	.word throwvs	; 5C = 2OP THROW V,S
	.word i6ptsizevs; 5D = --- [used for I6 proplen]
	.word nop2		; 5E = ---
	.word nop2		; 5F = ---
	.word nop2		; 60 = ---
	.word equalqvv	; 61 = 2OP EQUAL? V,V
	.word lessqvv	; 62 = 2OP LESS? V,V
	.word grtrqvv	; 63 = 2OP GRTR? V,V
	.word dlessqvv	; 64 = 2OP DLESS? V,V
	.word igrtrqvv	; 65 = 2OP IGRTR? V,V
	.word inqvv		; 66 = 2OP IN? V,V
	.word btstvv	; 67 = 2OP BTST V,V
	.word borvv		; 68 = 2OP BOR V,V
	.word bandvv	; 69 = 2OP BAND V,V
	.word fsetqvv	; 6A = 2OP FSET? V,V
	.word fsetvv	; 6B = 2OP FSET V,V
	.word fclearvv	; 6C = 2OP FCLEAR V,V
	.word setvv		; 6D = 2OP SET V,V
	.word movevv	; 6E = 2OP MOVE V,V
	.word getvv		; 6F = 2OP GET V,V
	.word getbvv	; 70 = 2OP GETB V,V
	.word getpvv	; 71 = 2OP GETP V,V
	.word getptvv	; 72 = 2OP GETPT V,V
	.word nextpvv	; 73 = 2OP NEXTP V,V
	.word addvv		; 74 = 2OP ADD V,V
	.word subvv		; 75 = 2OP SUB V,V
	.word mulvv		; 76 = 2OP MUL V,V
	.word divvv		; 77 = 2OP DIV V,V
	.word modvv		; 78 = 2OP MOD V,V
	.word call2vv	; 79 = 2OP CALL2 V,V
	.word icall2vv	; 7A = 2OP ICALL2 V,V
	.word colorvv	; 7B = 2OP COLOR V,V
	.word throwvv	; 7C = 2OP THROW V,V
	.word i6ptsizevv; 7D = --- [used for I6 proplen]
	.word nop2		; 7E = ---
	.word nop2		; 7F = ---
	.word zeroql	; 80 = 1OP ZERO? L
	.word nextql	; 81 = 1OP NEXT? L
	.word firstql	; 82 = 1OP FIRST? L
	.word locl		; 83 = 1OP LOC L
	.word ptsizel	; 84 = 1OP PTSIZE L
	.word incl		; 85 = 1OP INC L
	.word decl		; 86 = 1OP DEC L
	.word printbl	; 87 = 1OP PRINTB L
	.word call1l	; 88 = 1OP CALL1 L
	.word removel	; 89 = 1OP REMOVE L
	.word printdl	; 8A = 1OP PRINTD L
	.word returnl	; 8B = 1OP RETURN L
	.word jumpl		; 8C = 1OP JUMP L
	.word printl	; 8D = 1OP PRINT L
	.word valuel	; 8E = 1OP VALUE L
bcompatchl:
	.word icall1l	; 8F = 1OP ICALL1 L (patched to BCOM L in v3)
	.word zeroqs	; 90 = 1OP ZERO? S
	.word nextqs	; 91 = 1OP NEXT? S
	.word firstqs	; 92 = 1OP FIRST? S
	.word locs		; 93 = 1OP LOC S
	.word ptsizes	; 94 = 1OP PTSIZE S
	.word incs		; 95 = 1OP INC S
	.word decs		; 96 = 1OP DEC S
	.word printbs	; 97 = 1OP PRINTB S
	.word call1s	; 98 = 1OP CALL1 S
	.word removes	; 99 = 1OP REMOVE S
	.word printds	; 9A = 1OP PRINTD S
	.word returns	; 9B = 1OP RETURN S
	.word jumps		; 9C = 1OP JUMP S
	.word prints	; 9D = 1OP PRINT S
	.word values	; 9E = 1OP VALUE S
bcompatchs:
	.word icall1s	; 9F = 1OP ICALL1 S (patched to BCOM S in v3)
	.word zeroqv	; A0 = 1OP ZERO? V
	.word nextqv	; A1 = 1OP NEXT? V
	.word firstqv	; A2 = 1OP FIRST? V
	.word locv		; A3 = 1OP LOC V
	.word ptsizev	; A4 = 1OP PTSIZE V
	.word incv		; A5 = 1OP INC V
	.word decv		; A6 = 1OP DEC V
	.word printbv	; A7 = 1OP PRINTB V
	.word call1v	; A8 = 1OP CALL1 V
	.word removev	; A9 = 1OP REMOVE V
	.word printdv	; AA = 1OP PRINTD V
	.word returnv	; AB = 1OP RETURN V
	.word jumpv		; AC = 1OP JUMP V
	.word printv	; AD = 1OP PRINT V
	.word valuev	; AE = 1OP VALUE V
bcompatchv:
	.word icall1v	; AF = 1OP ICALL1 V (patched to BCOM V in v3)
	.word rtrue		; B0 = 0OP RTRUE
	.word rfalse	; B1 = 0OP RFALSE
	.word printi	; B2 = 0OP PRINTI
	.word printr	; B3 = 0OP PRINTR
	.word nop0		; B4 = --- [used by accelerations to skip 1 byte]
	.word save		; B5 = 0OP SAVE
	.word restore	; B6 = 0OP RESTORE
	.word restart	; B7 = 0OP RESTART
	.word rstack	; B8 = 0OP RSTACK
catchpatch:
	.word catch		; B9 = 0OP CATCH (patched to FSTACK in v3)
	.word quit		; BA = 0OP QUIT
	.word crlf		; BB = 0OP CRLF
uslpatch:
	.word nop0		; BC = 0OP USL (patched to actual address in v3)
	.word branch1	; BD = 0OP VERIFY (always branch)
	.word opext		; BE = [extended opcode]
	.word originalq	; BF = 0OP ORIGINAL?
	.word nopvar	; C0 = ---
	.word equalqvar	; C1 = VAR EQUAL? VAR
	.word lessqvar	; C2 = VAR LESS? VAR
	.word grtrqvar	; C3 = VAR GRTR? VAR
	.word dlessqvar	; C4 = VAR DLESS? VAR
	.word igrtrqvar	; C5 = VAR IGRTR? VAR
	.word inqvar	; C6 = VAR IN? VAR
	.word btstvar	; C7 = VAR BTST VAR
	.word borvar	; C8 = VAR BOR VAR
	.word bandvar	; C9 = VAR BAND VAR
	.word fsetqvar	; CA = VAR FSET? VAR
	.word fsetvar	; CB = VAR FSET VAR
	.word fclearvar	; CC = VAR FCLEAR VAR
	.word setvar	; CD = VAR SET VAR
	.word movevar	; CE = VAR MOVE VAR
	.word getopvar	; CF = VAR GET VAR
	.word getbvar	; D0 = VAR GETB VAR
	.word getpvar	; D1 = VAR GETP VAR
	.word getptvar	; D2 = VAR GETPT VAR
	.word nextpvar	; D3 = VAR NEXTP VAR
	.word addvar	; D4 = VAR ADD VAR
	.word subvar	; D5 = VAR SUB VAR
	.word mulvar	; D6 = VAR MUL VAR
	.word divvar	; D7 = VAR DIV VAR
	.word modvar	; D8 = VAR MOD VAR
	.word call2var	; D9 = VAR CALL2 VAR
	.word icall2var	; DA = VAR ICALL2 VAR
	.word colorvar	; DB = VAR COLOR VAR
	.word throwvar	; DC = VAR THROW VAR
	.word i6objin	; DD = --- [used for I6 objectloop (x in y) acceleration]
	.word nopvar	; DE = ---
	.word nopvar	; DF = ---
	.word callvar	; E0 = VAR CALL VAR
	.word putvar	; E1 = VAR PUT VAR
	.word putbvar	; E2 = VAR PUTB VAR
	.word putpvar	; E3 = VAR PUTP VAR
	.word readvar	; E4 = VAR READ VAR
	.word printcvar	; E5 = VAR PRINTC VAR
	.word printnvar	; E6 = VAR PRINTN VAR
	.word randomvar	; E7 = VAR RANDOM VAR
	.word pushvar	; E8 = VAR PUSH VAR
	.word popvar	; E9 = VAR POP VAR
	.word splitvar	; EA = VAR SPLIT VAR
	.word screenvar	; EB = VAR SCREEN VAR
	.word xcallvar	; EC = VAR XCALL VAR
	.word clearvar	; ED = VAR CLEAR VAR
	.word erasevar	; EE = VAR ERASE VAR
	.word cursetvar	; EF = VAR CURSET VAR
	.word curgetvar	; F0 = VAR CURGET VAR
	.word hlightvar	; F1 = VAR HLIGHT VAR
	.word bufoutvar	; F2 = VAR BUFOUT VAR
	.word diroutvar	; F3 = VAR DIROUT VAR
	.word nopvar	; F4 = VAR DIRIN VAR [not implemented]
	.word nopvar	; F5 = VAR SOUND VAR [not implemented]
	.word inputvar	; F6 = VAR INPUT VAR
	.word intblqvar	; F7 = VAR INTBL? VAR
	.word bcomvar	; F8 = VAR BCOM VAR
	.word icallvar	; F9 = VAR ICALL VAR
	.word ixcallvar	; FA = VAR IXCALL VAR
	.word lexvar	; FB = VAR LEX VAR
	.word zwstrvar	; FC = VAR ZWSTR VAR
	.word copytvar	; FD = VAR COPYT VAR
	.word printtvar	; FE = VAR PRINTT VAR
	.word assignedqvar	; FF = VAR ASSIGNEDQ VAR
