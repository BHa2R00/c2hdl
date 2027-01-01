@ Word, halfword and byte accesses with sign extension, plus pre/post
@ indexing and writeback.  Base window is 0x1000.
	.arch armv4t
	.arm
	.text
	.global _start
_start:
	mov	r0, #0x1000
	ldr	r1, =0x12345678
	str	r1, [r0]		@ 0x1000
	ldr	r1, =0x0000ABCD
	str	r1, [r0, #4]
	ldr	r1, =0x0000FF80
	str	r1, [r0, #8]

	@ loads: byte is zero extended, ldrsb sign extends
	ldrb	r2, [r0]		@ 0x78
	str	r2, [r0, #16]
	ldrb	r2, [r0, #1]		@ 0x56
	str	r2, [r0, #20]
	ldrsb	r2, [r0, #4]		@ 0xCD -> 0xFFFFFFCD
	str	r2, [r0, #24]
	ldrsb	r2, [r0, #5]		@ 0xAB -> 0xFFFFFFAB
	str	r2, [r0, #28]
	ldrsb	r2, [r0, #8]		@ 0x80 -> 0xFFFFFF80
	str	r2, [r0, #32]
	ldrsb	r2, [r0, #9]		@ 0xFF -> 0xFFFFFFFF
	str	r2, [r0, #36]

	@ halfword: zero extension and sign extension
	ldrh	r2, [r0, #4]		@ 0xABCD
	str	r2, [r0, #40]
	ldrsh	r2, [r0, #4]		@ 0xFFFFABCD
	str	r2, [r0, #44]
	ldrsh	r2, [r0, #8]		@ 0xFFFFFF80
	str	r2, [r0, #48]

	@ byte and halfword stores leave the other bytes of the word alone
	mov	r3, #0xAA
	strb	r3, [r0, #0]		@ 0x1000 low byte -> 0x...AA
	mov	r3, #0x00BB
	strh	r3, [r0, #2]		@ high half of 0x1000 -> 0x00BBAA
	ldr	r2, [r0]
	str	r2, [r0, #52]

	@ pre-indexed writeback: r4 ends at base+8, word loaded from base+8
	add	r4, r0, #0
	ldr	r2, [r4, #8]!		@ r2 = 0x1008 word, r4 = 0x1008
	str	r2, [r0, #56]
	str	r4, [r0, #60]

	@ post-indexed: value read at the old base, then the base advances
	add	r4, r0, #4
	ldr	r2, [r4], #4		@ r2 = 0xABCD at 0x1004, r4 = 0x1008
	str	r2, [r0, #64]
	str	r4, [r0, #68]

	@ pointer walking the array with byte stores
	add	r5, r0, #0x80
	mov	r3, #0x11
	strb	r3, [r5], #1
	mov	r3, #0x22
	strb	r3, [r5], #1
	mov	r3, #0x33
	strb	r3, [r5], #1
	mov	r3, #0x44
	strb	r3, [r5], #1
	ldr	r2, [r0, #0x80]		@ little endian: 0x44332211
	str	r2, [r0, #72]
	sub	r2, r5, r0
	str	r2, [r0, #76]		@ 0x84

	bx	lr
	@ EXPECT 0x1010 0x00000078
	@ EXPECT 0x1014 0x00000056
	@ EXPECT 0x1018 0xffffffcd
	@ EXPECT 0x101C 0xffffffab
	@ EXPECT 0x1020 0xffffff80
	@ EXPECT 0x1024 0xffffffff
	@ EXPECT 0x1028 0x0000abcd
	@ EXPECT 0x102C 0xffffabcd
	@ EXPECT 0x1030 0xffffff80
	@ EXPECT 0x1034 0x00bb56aa
	@ EXPECT 0x1038 0x0000ff80
	@ EXPECT 0x103C 0x00001008
	@ EXPECT 0x1040 0x0000abcd
	@ EXPECT 0x1044 0x00001008
	@ EXPECT 0x1048 0x44332211
	@ EXPECT 0x104C 0x00000084
