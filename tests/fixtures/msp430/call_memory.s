; call through memory: the operand's address holds the new PC and the return
; address is pushed first.  Covers @Rn, X(Rn), @Rn+ and absolute (&addr)
; addressing, plus the symbolic PC-relative form whose resolved address is
; only given in objdump's ";PC rel." comment (slot is .set into the RAM
; window so objdump prints a displacement rather than a data word).
	.text
	.global _start
_start:
	mov	r1, r15			; remember the testbench's stack top
	mov	#0x1010, r13		; pointer table
	mov	#far_a, 0(r13)
	mov	#far_b, 2(r13)
	mov	#far_a, 4(r13)		; for the auto-increment form
	call	@r13			; @Rn -> far_a
	mov	r12, 16(r13)		; 0x1020 = 0x1111
	call	2(r13)			; X(Rn) -> far_b
	mov	r12, 18(r13)		; 0x1022 = 0x2222
	call	&0x1010			; absolute -> the cell at 0x1010 (far_a)
	mov	r12, 20(r13)		; 0x1024 = 0x1111
	mov	#0x1014, r14
	call	@r14+			; @Rn+ -> far_a, r14 becomes 0x1016
	mov	r12, 22(r13)		; 0x1026 = 0x1111
	mov	r14, 24(r13)		; 0x1028 = 0x1016 (pointer stepped by 2)
	mov	#far_b, &slot		; seed the RAM cell the symbolic call reads
	call	slot			; PC relative: pc is loaded from slot
	mov	r12, 28(r13)		; 0x102C = 0x2222
	mov	slot, r12		; the same PC-relative read as a plain load
	mov	#far_b, r14
	sub	r12, r14		; the cell must hold far_b's address
	mov	r14, 30(r13)		; 0x102E = 0 (layout independent)
	mov	r1, r14
	sub	r15, r14
	mov	r14, 26(r13)		; 0x102A = SP delta 0: every frame unwound
	ret				; pops the seeded sentinel and idles
far_a:
	mov	#0x1111, r12
	ret
far_b:
	mov	#0x2222, r12
	ret

	.set	slot, 0x1030

	; EXPECT 0x1020 0x1111
	; EXPECT 0x1022 0x2222
	; EXPECT 0x1024 0x1111
	; EXPECT 0x1026 0x1111
	; EXPECT 0x1028 0x1016
	; EXPECT 0x102a 0x0000
	; EXPECT 0x102c 0x2222
	; EXPECT 0x102e 0x0000
