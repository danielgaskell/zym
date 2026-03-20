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
.code

.export _passback1
.export _passback2
_passback1: .word 0
_passback2: .word 0

.export _opparse
.export _opparse_bank
_opparse_bank: .word opbnk+1

_opparse:
	push ix
	push iy
	push bc
opbnk:
	ld b,0
	ld ix,0x0400
	ld iy,0xFEFF
	ld de,(_passback1)
	ld hl,(_passback2)
	call #0xFF03
	nop ; bug in WinApe(?) sometimes skips one opcode here?
	ld (_passback1),de
	ld (_passback2),ix
	pop bc
	pop iy
	pop ix
	ret

.export _patch
.export _patch_bank
_patch_bank: .word ptbnk+1

_patch:
	push ix
	push iy
	push bc
ptbnk:
	ld b,0
	ld ix,0x040E
	ld iy,0xFEFF
	call #0xFF03
	nop ; bug in WinApe(?) sometimes skips one opcode here?
	pop bc
	pop iy
	pop ix
	ret
