; ALU operations whose source or destination is in memory: one access fused
; into the ALU state, two accesses split over microsteps.
	.text
	.global _start
_start:
	mov	#0x1010, r5
	mov	#0x0010, 0(r5)		; source word
	mov	#0x0005, 2(r5)		; second word
	mov	#0x0100, 4(r5)		; destination word

	; ALU with a memory source: single access, one microstep
	mov	#0x0003, r4
	add	0(r5), r4		; 3 + 0x10
	mov	r4, 6(r5)
	mov	#0x0005, r4
	sub	2(r5), r4		; 5 - 5 = 0
	mov	r4, 8(r5)
	mov	#0x00FF, r4
	and	0(r5), r4		; 0xFF & 0x10
	mov	r4, 10(r5)
	mov	#0x0010, r4
	xor	2(r5), r4		; 0x10 ^ 5
	mov	r4, 12(r5)

	; ALU with a memory destination: read then write, two microsteps
	add	#0x0011, 4(r5)		; 0x100 + 0x11
	sub	#0x0001, 4(r5)		; 0x111 - 1
	mov	4(r5), 14(r5)

	; bit tests a memory operand without writing it
	mov	#0x0001, r4
	bit	#0x0001, 0(r5)		; 0x10 & 1 == 0 -> Z set
	jz	bit_ok
	mov	#0xDEAD, r4
bit_ok:
	mov	r4, 16(r5)

	; auto-increment source: the pointer advances even when the ALU is fused
	mov	#0x1010, r6
	mov	#0x0000, r7
	add	@r6+, r7		; 0 + 0x10, r6 -> 0x1012
	add	@r6+, r7		; 0x10 + 5, r6 -> 0x1014
	mov	r7, 18(r5)
	mov	r6, 20(r5)

	; both operands in memory: source read, destination read, destination
	; write -- three transactions over three microsteps of one PC
	mov	#0x0004, &0x1028
	add	0(r5), &0x1028	; 4 + 0x10 = 0x14
	add	2(r5), &0x1028	; 0x14 + 5 = 0x19

	; EXPECT 0x1016 0x0013
	; EXPECT 0x1018 0x0000
	; EXPECT 0x101A 0x0010
	; EXPECT 0x101C 0x0015
	; EXPECT 0x101E 0x0110
	; EXPECT 0x1020 0x0001
	; EXPECT 0x1022 0x0015
	; EXPECT 0x1024 0x1014
	; EXPECT 0x1028 0x0019
