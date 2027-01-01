@ Direct branches, bx, indirect call, writing the PC, and the sparse PC
@ mapping that results from jumping around the listing.
	.arch armv4t
	.arm
	.text
	.global _start
_start:
	mov	r11, lr			@ keep the return sentinel: later bl's clobber LR
	mov	r0, #0x1000

	@ forward and backward conditional branches
	mov	r1, #0
	mov	r2, #3
loop:
	add	r1, r1, #10
	subs	r2, r2, #1
	bne	loop
	str	r1, [r0, #0]		@ 30

	@ a taken bne skips a mov; the operand of an untaken one is untouched
	mov	r3, #0x77
	cmp	r1, r1			@ Z set
	beq	1f
	mov	r3, #0x99		@ skipped
1:	str	r3, [r0, #4]		@ 0x77

	mov	r3, #0x11
	cmp	r1, r1
	bne	2f			@ not taken
	mov	r3, #0x22
2:	str	r3, [r0, #8]		@ 0x11

	@ write the PC directly: an indirect jump over the next store
	ldr	r4, =target_a
	mov	pc, r4
	mov	r3, #0x99		@ skipped
	b	skip
target_a:
	mov	r3, #0x33
	str	r3, [r0, #12]

	@ pop {pc}: the return address comes off the stack
	add	r5, r0, #0x40
	mov	r13, r5
	ldr	r6, =after_pop
	push	{r6}
	pop	{pc}
	b	skip
after_pop:
	mov	r3, #0x55
	str	r3, [r0, #20]

	@ indirect call through a register with bx (LR set by hand)
	ldr	r7, =helper
	mov	r1, #21
	mov	lr, pc
	bx	r7
	str	r1, [r0, #24]		@ helper doubled it: 42
	b	done

skip:
	mov	r3, #0xDE00
	orr	r3, r3, #0xAD
	str	r3, [r0, #12]
	b	skip

helper:
	add	r1, r1, r1
	bx	lr

done:
	mov	lr, r11
	bx	lr

	@ EXPECT 0x1000 0x0000001e
	@ EXPECT 0x1004 0x00000077
	@ EXPECT 0x1008 0x00000022
	@ EXPECT 0x100C 0x00000033
	@ EXPECT 0x1010 0x00000000
	@ EXPECT 0x1014 0x00000055
	@ EXPECT 0x1018 0x0000002a
