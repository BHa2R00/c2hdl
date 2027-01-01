; call/ret, nested calls and recursion; the return address lands on the stack.
	.text
	.global _start
_start:
	mov	r1, r15		; remember the testbench's stack top
	mov	#0x1010, r5
	mov	#6, r12
	call	#fact
	mov	r12, 0(r5)		; 6! = 720 = 0x02D0
	mov	#0x1010, r13
	mov	#6, r12
	call	#sum_to
	mov	r12, 2(r5)		; 1+2+...+6 = 21
	call	#indirect		; returns through a register
	mov	r12, 4(r5)
	mov	r1, r14			; SUB writes the destination, and r1 is SP
	sub	r15, r14		; so the delta must not land back in r1
	mov	r14, 6(r5)		; SP delta must be 0: every frame unwound
	ret				; pops the seeded sentinel and idles

; r12 = r12! (recursive)
fact:
	cmp	#2, r12
	jl	fact_base		; signed r12 < 2 ends the recursion
	push	r12
	dec	r12
	call	#fact
	pop	r13
	call	#mul16
	ret
fact_base:
	mov	#1, r12
	ret

; 16x16 -> 16 bit multiply via repeated addition (r12 = r12 * r13)
mul16:
	mov	r12, r14
	clr	r12
mul_loop:
	cmp	#0, r14
	jz	mul_done
	add	r13, r12
	dec	r14
	jmp	mul_loop
mul_done:
	ret

; r12 = 1 + 2 + ... + r12, iterative through a nested call
sum_to:
	push	r4
	push	r5
	clr	r4
	mov	r12, r5
sum_loop:
	cmp	#0, r5
	jz	sum_done
	add	r5, r4
	dec	r5
	jmp	sum_loop
sum_done:
	mov	r4, r12
	pop	r5
	pop	r4
	ret

; call through a register and return to the caller of this function
indirect:
	mov	#ind_target, r13
	call	r13
	ret
ind_target:
	mov	#0x1234, r12
	ret

	; EXPECT 0x1010 0x02D0
	; EXPECT 0x1012 0x0015
	; EXPECT 0x1014 0x1234
	; EXPECT 0x1016 0x0000
