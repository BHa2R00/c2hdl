@ Data processing with immediate and register-shifted operands, and the
@ flag-setting forms.  Each result is stored to the window at 0x1000.
	.arch armv4t
	.arm
	.text
	.global _start
_start:
	mov	r0, #0x1000
	mov	r1, #12

	@ immediate operand
	add	r2, r1, #5		@ 17
	str	r2, [r0, #0]
	sub	r2, r1, #5		@ 7
	str	r2, [r0, #4]
	bic	r2, r1, #4		@ 8
	str	r2, [r0, #8]
	orr	r2, r1, #3		@ 15
	str	r2, [r0, #12]

	@ register with a shift operand: the shift does not modify r3
	mov	r3, #1
	lsl	r2, r1, r3		@ 24
	str	r2, [r0, #16]
	mov	r3, #0x10000
	lsl	r3, r3, #4		@ 0x100000, written to r3 itself
	str	r3, [r0, #20]

	@ data-processing aliases: mov/mvn/rsb/add/adc/sbc compiles to these
	mvn	r2, r1			@ ~12
	str	r2, [r0, #24]
	rsb	r2, r1, #30		@ 30 - 12
	str	r2, [r0, #28]

	@ multiply and multiply-accumulate
	mov	r4, #7
	mul	r2, r1, r4		@ 84
	str	r2, [r0, #32]
	mla	r2, r1, r4, r2		@ 84 + 84
	str	r2, [r0, #36]

	@ flag-setting add sets C on carry-out; adc adds the carry back
	mov	r5, #0xFFFFFFFF
	adds	r6, r5, #1		@ wraps to 0, C set, Z set
	str	r6, [r0, #40]
	adc	r7, r6, #0		@ 0 + 0 + carry = 1
	str	r7, [r0, #44]

	@ EOR and ASR/LSR by immediate
	mov	r5, #0xF0
	eor	r2, r5, #0x0F		@ 0xFF
	str	r2, [r0, #48]
	mov	r5, #0xFFFFFF00
	asr	r2, r5, #4		@ arithmetic: sign bits in
	str	r2, [r0, #52]
	mov	r5, #0xFFFFFF00
	lsr	r2, r5, #4		@ logical: zero bits in
	str	r2, [r0, #56]

	@ CMN / TEQ / TST set flags only, no destination write
	mov	r1, #0
	tst	r5, #0x0F		@ 0xFFFFFF00 & 0xF == 0 -> Z set
	beq	1f
	b	fail
1:	mov	r5, #0x10
	teq	r5, #0x10		@ equal -> Z set
	beq	1f
	b	fail
1:	mov	r5, #5
	cmn	r5, #1			@ -1 + 5 == 4, positive
	bmi	fail
	mov	r5, #8
	str	r5, [r0, #60]

	bx	lr
fail:
	mov	r5, #0xDE00
	orr	r5, r5, #0xAD
	str	r5, [r0, #60]
	bx	lr
	@ EXPECT 0x1000 0x00000011
	@ EXPECT 0x1004 0x00000007
	@ EXPECT 0x1008 0x00000008
	@ EXPECT 0x100C 0x0000000f
	@ EXPECT 0x1010 0x00000018
	@ EXPECT 0x1014 0x00100000
	@ EXPECT 0x1018 0xfffffff3
	@ EXPECT 0x101C 0x00000012
	@ EXPECT 0x1020 0x00000054
	@ EXPECT 0x1024 0x000000a8
	@ EXPECT 0x1028 0x00000000
	@ EXPECT 0x102C 0x00000001
	@ EXPECT 0x1030 0x000000ff
	@ EXPECT 0x1034 0xfffffff0
	@ EXPECT 0x1038 0x0ffffff0
	@ EXPECT 0x103C 0x00000008
