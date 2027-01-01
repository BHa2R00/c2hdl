; Straight-line register chains through caller-saved registers.  --opt1
; forwards each definition into its consumer and drops the dead write, so the
; stored value must be unchanged from --no-opt.
	.text
	.global _start
_start:
	mov	#0x1010, r5
	mov	#0x1234, r11
	mov	r11, r12
	mov	r12, r13
	mov	r13, 0(r5)		; -> 0x1234
	mov	#0x0001, r11
	mov	r11, r12
	mov	r12, r13
	mov	r13, 2(r5)		; -> 0x0001
	mov	#0x7FFF, r11
	add	#1, r11			; 0x8000, flags set: not a plain chain
	mov	r11, r12
	mov	r12, 4(r5)		; -> 0x8000
	mov	#0x00AB, r14
	mov	r14, r15
	mov	r15, r13
	mov	r13, 6(r5)		; -> 0x00AB
	; the last definition of a chain stays readable afterwards
	mov	#0x55AA, r11
	mov	r11, r12
	mov	r12, 8(r5)		; -> 0x55AA
	mov	r12, 10(r5)		; -> 0x55AA (r12 still holds it)
	; EXPECT 0x1010 0x1234
	; EXPECT 0x1012 0x0001
	; EXPECT 0x1014 0x8000
	; EXPECT 0x1016 0x00AB
	; EXPECT 0x1018 0x55AA
	; EXPECT 0x101A 0x55AA
