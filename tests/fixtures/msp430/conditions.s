; Every accepted conditional branch, taken and not taken, at the signed and
; unsigned boundaries.  r6 counts the checks that passed; any wrong outcome
; jumps to fail and leaves 0xDEAD there.
	.text
	.global _start
_start:
	mov	#0x1010, r5
	clr	r6

	; Z: 5 - 5 == 0 -> jz taken, jnz not taken
	mov	#5, r4
	cmp	#5, r4
	jnz	fail
	jz	1f
	jmp	fail
1:	inc	r6

	; N: 0 - 1 == 0xFFFF -> jn taken, jz not taken
	clr	r4
	cmp	#1, r4
	jn	1f
	jmp	fail
1:	inc	r6

	; signed: -1 < 1 -> jge not taken, jl taken
	mov	#-1, r4
	cmp	#1, r4
	jge	fail
	jl	1f
	jmp	fail
1:	inc	r6

	; signed: 1 >= -1 -> jl not taken, jge taken
	mov	#1, r4
	cmp	#-1, r4
	jl	fail
	jge	1f
	jmp	fail
1:	inc	r6

	; unsigned carry: 0xFFFF + 1 == 0x10000 -> jc taken, result wraps to 0
	mov	#-1, r4
	add	#1, r4
	jnc	fail
	jnz	fail
	jz	1f
	jmp	fail
1:	inc	r6
	mov	r4, 0(r5)

	; unsigned borrow: 1 - 2 -> jc not taken, jnc taken
	mov	#1, r4
	sub	#2, r4
	jc	fail
	jnc	1f
	jmp	fail
1:	inc	r6

	; signed overflow, positive: 0x7FFF + 1 == 0x8000 -> N == V -> jge taken
	mov	#0x7FFF, r4
	add	#1, r4
	jge	1f
	jmp	fail
1:	inc	r6

	; signed overflow, negative: 0x8000 - 1 == 0x7FFF -> N != V -> jl taken
	mov	#-32768, r4
	sub	#1, r4
	jl	1f
	jmp	fail
1:	inc	r6

	jmp	done
fail:
	mov	#0xDEAD, r6
done:
	mov	r6, 2(r5)
	; EXPECT 0x1010 0x0000
	; EXPECT 0x1012 0x0008
