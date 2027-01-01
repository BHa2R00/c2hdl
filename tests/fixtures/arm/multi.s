@ Block transfers, push/pop, LR save, PC restore, nested and recursive calls.
	.arch armv4t
	.arm
	.text
	.global _start
_start:
	mov	r10, lr			@ the bl calls below clobber LR
	mov	r0, #0x1000

	@ stmia / ldmdb: store ascending, load with the shared base adjusted
	add	r1, r0, #0x20
	mov	r2, #1
	mov	r3, #2
	mov	r4, #3
	stmia	r1!, {r2, r3, r4}
	str	r1, [r0, #0]		@ base advanced by 12
	sub	r1, r1, #12
	ldmia	r1, {r5, r6, r7}
	str	r5, [r0, #4]
	str	r6, [r0, #8]
	str	r7, [r0, #12]

	@ stmdb writes downwards from the base
	add	r1, r0, #0x60
	mov	r2, #0xAA
	mov	r3, #0xBB
	stmdb	r1!, {r2, r3}
	str	r1, [r0, #16]		@ 0x1058
	ldr	r5, [r0, #0x58]
	str	r5, [r0, #20]		@ 0xAA at the lower slot
	ldr	r5, [r0, #0x5C]
	str	r5, [r0, #24]		@ 0xBB

	@ push/pop keep the stack pointer balanced and LR usable
	add	r9, r0, #0x100
	mov	r13, r9
	mov	r2, #0x55
	push	{r2, lr}
	pop	{r5, r6}
	str	r5, [r0, #28]
	sub	r5, r13, r9
	str	r5, [r0, #32]		@ SP back where it started

	@ nested calls: the return address goes through LR on the stack
	mov	r1, #0
	mov	r2, #3
	bl	outer
	str	r1, [r0, #36]		@ 3 + 1 = 4

	@ recursion: factorial 5 = 120
	mov	r2, #5
	bl	fact
	str	r2, [r0, #40]

	@ indirect call through a register, and bx lr restoring the PC
	mov	r1, #7
	bl	via_reg
	str	r1, [r0, #44]		@ doubled by the indirect target

	@ reading the PC: it reads as this instruction's address + 8
pc_here:
	mov	r3, pc
	ldr	r4, =pc_here
	sub	r3, r3, r4
	str	r3, [r0, #48]		@ 8
	mov	lr, r10
	bx	lr

outer:
	push	{lr}
	add	r1, r1, #1
	bl	inner
	pop	{pc}

inner:
	add	r1, r1, r2
	bx	lr

fact:
	cmp	r2, #1
	ble	fact_done
	push	{r2, lr}
	sub	r2, r2, #1
	bl	fact
	pop	{r3, lr}
	mul	r2, r3, r2
	bx	lr
fact_done:
	mov	r2, #1
	bx	lr

via_reg:
	add	r1, r1, r1
	bx	lr

	@ EXPECT 0x1000 0x0000102c
	@ EXPECT 0x1004 0x00000001
	@ EXPECT 0x1008 0x00000002
	@ EXPECT 0x100C 0x00000003
	@ EXPECT 0x1010 0x00001058
	@ EXPECT 0x1014 0x000000aa
	@ EXPECT 0x1018 0x000000bb
	@ EXPECT 0x101C 0x00000055
	@ EXPECT 0x1020 0x00000000
	@ EXPECT 0x1024 0x00000004
	@ EXPECT 0x1028 0x00000078
	@ EXPECT 0x102C 0x0000000e
	@ EXPECT 0x1030 0x00000008
