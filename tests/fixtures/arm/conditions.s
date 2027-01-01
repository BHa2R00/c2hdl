@ Every ARMv4T condition code, taken and not taken, at the signed/unsigned
@ boundaries.  r6 counts the checks that passed; any wrong outcome branches
@ to fail and leaves 0xDEAD there.  r0 holds the memory window base.
	.arch armv4t
	.arm
	.text
	.global _start
_start:
	mov	r0, #0x1000
	mov	r6, #0

	@ EQ/NE from the Z flag: 5 - 5 == 0
	mov	r1, #5
	cmp	r1, #5
	bne	fail
	beq	1f
	b	fail
1:	add	r6, r6, #1

	@ MI/PL from N: 0 - 1 == 0xFFFFFFFF
	mov	r1, #0
	cmp	r1, #1
	bpl	fail
	bmi	1f
	b	fail
1:	add	r6, r6, #1

	@ CS/CC: 5 - 10 borrows (no carry); 10 - 5 sets it
	mov	r1, #5
	cmp	r1, #10
	bcs	fail
	bcc	1f
	b	fail
1:	add	r6, r6, #1
	mov	r1, #10
	cmp	r1, #5
	bcc	fail
	bcs	1f
	b	fail
1:	add	r6, r6, #1

	@ VS/VC: 0x7FFFFFFF + 1 overflows
	mov	r1, #0x80000000
	sub	r1, r1, #1
	adds	r1, r1, #1
	bvc	fail
	bvs	1f
	b	fail
1:	add	r6, r6, #1

	@ HI/LS (unsigned): 5 > 2 high; 2 > 5 not high; 5 >= 5 not high (Z set)
	mov	r1, #5
	cmp	r1, #2
	bls	fail
	bhi	1f
	b	fail
1:	add	r6, r6, #1
	mov	r1, #5
	cmp	r1, #5
	bhi	fail
	bls	1f
	b	fail
1:	add	r6, r6, #1

	@ GE/LT (signed): -1 < 1
	mov	r1, #0
	sub	r1, r1, #1
	cmp	r1, #1
	bge	fail
	blt	1f
	b	fail
1:	add	r6, r6, #1

	@ GT/LE (signed): 1 > -1 true; -1 > 1 false; 5 > 5 false (Z set)
	mov	r1, #1
	mov	r2, #0
	sub	r2, r2, #1
	cmp	r1, r2
	ble	fail
	bgt	1f
	b	fail
1:	add	r6, r6, #1
	mov	r1, #5
	cmp	r1, #5
	bgt	fail
	ble	1f
	b	fail
1:	add	r6, r6, #1

	@ AL: always taken
	b	1f
	b	fail
1:	add	r6, r6, #1

	str	r6, [r0]
	bx	lr
fail:
	mov	r6, #0xDE00
	orr	r6, r6, #0xAD
	str	r6, [r0]
	bx	lr
	@ EXPECT 0x1000 0x0000000b
