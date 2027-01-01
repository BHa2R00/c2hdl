; @SP+ steps by 2 for byte accesses too (SLAU445), unlike a general register.
	.text
	.global _start
_start:
	mov	#0x1100, r1		; stack pointer to scratch area
	mov	#0x1121, @r1		; word
	mov	#0x3322, 2(r1)		; word
	mov	@r1+, r5		; r1 += 2
	mov	r1, r6			; -> 0x1102
	mov.b	@r1+, r7		; byte read, r1 must still advance by 2
	mov	r1, r8			; -> 0x1104
	mov.b	r7, 0(r1)		; store the loaded byte for inspection
	mov	r7, 2(r1)
	mov	#0x1010, r9
	mov	r5, 0(r9)
	mov	r6, 2(r9)
	mov	r7, 4(r9)
	mov	r8, 6(r9)
	mov	r7, 8(r9)		; whole register: the high byte must be clear
	; EXPECT 0x1010 0x1121
	; EXPECT 0x1012 0x1102
	; EXPECT 0x1014 0x0022
	; EXPECT 0x1016 0x1104
	; EXPECT 0x1018 0x0022
	; EXPECT 0x1104 0x0022
	; EXPECT 0x1106 0x0022
