; .B/.W accesses, odd/even byte addresses, 16-bit wrap, sign extension,
; register/immediate/indexed/absolute/indirect/auto-increment addressing.
	.text
	.global _start
_start:
	mov	#0x1010, r5
	mov	#0x1234, 0(r5)		; word store
	mov.b	#0xAB, 2(r5)		; byte store, even address
	mov.b	#0xCD, 3(r5)		; byte store, odd address
	mov	@r5, r6			; indirect read  -> 0x1234
	mov	2(r5), r7		; indexed read   -> 0xCDAB
	mov	#0xFFFF, r8
	inc	r8			; 16-bit wrap    -> 0x0000
	mov	#0x7FFF, r9
	inc	r9			; signed overflow -> 0x8000
	mov.b	3(r5), r10		; odd byte read  -> 0x00CD
	sxt	r10			; sign extend    -> 0xFFCD
	mov	&0x1010, r11		; absolute addressing
	mov	#0x1012, r13
	mov	@r13, r14		; indirect at 0x1012
	mov	#0x1010, r15
	mov	@r15+, r4		; word auto-inc: r4=0x1234, r15=0x1012
	mov	#0x1020, r5
	mov	r6, 0(r5)
	mov	r7, 2(r5)
	mov	r8, 4(r5)
	mov	r9, 6(r5)
	mov	r10, 8(r5)
	mov	r11, 10(r5)
	mov	r14, 12(r5)
	mov	r4, 14(r5)
	mov	r15, 16(r5)
	mov	#0x1010, r15
	mov.b	@r15+, r4		; byte auto-inc: r4=0x34, r15=0x1011
	mov	r4, 18(r5)
	mov	r15, 20(r5)
	; EXPECT 0x1010 0x1234
	; EXPECT 0x1012 0xCDAB
	; EXPECT 0x1020 0x1234
	; EXPECT 0x1022 0xCDAB
	; EXPECT 0x1024 0x0000
	; EXPECT 0x1026 0x8000
	; EXPECT 0x1028 0xFFCD
	; EXPECT 0x102A 0x1234
	; EXPECT 0x102C 0xCDAB
	; EXPECT 0x102E 0x1234
	; EXPECT 0x1030 0x1012
	; EXPECT 0x1032 0x0034
	; EXPECT 0x1034 0x1011
