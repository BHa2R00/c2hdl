
/home/ftp/tmp/c2hdl_vib/.c2hdl-fixtures/arm/branch_indirect/gc.elf：     文件格式 elf32-littlearm


Disassembly of section .text:

 0x00000000 <_start>:
   0:	mov	fp, lr
   4:	mov	r0, #4096	@ 0x1000
   8:	mov	r1, #0
   c:	mov	r2, #3

 0x00000010 <loop>:
  10:	add	r1, r1, #10
  14:	subs	r2, r2, #1
  18:	bne	 0x10 <loop>
  1c:	str	r1, [r0]
  20:	mov	r3, #119	@ 0x77
  24:	cmp	r1, r1
  28:	beq	 0x30 <loop+0x20>
  2c:	mov	r3, #153	@ 0x99
  30:	str	r3, [r0, #4]
  34:	mov	r3, #17
  38:	cmp	r1, r1
  3c:	bne	 0x44 <loop+0x34>
  40:	mov	r3, #34	@ 0x22
  44:	str	r3, [r0, #8]
  48:	ldr	r4, [pc, #104]	@  0xb8 <done+0x8>
  4c:	mov	pc, r4
  50:	mov	r3, #153	@ 0x99
  54:	b	 0x98 <skip>

 0x00000058 <target_a>:
  58:	mov	r3, #51	@ 0x33
  5c:	str	r3, [r0, #12]
  60:	add	r5, r0, #64	@ 0x40
  64:	mov	sp, r5
  68:	ldr	r6, [pc, #76]	@  0xbc <done+0xc>
  6c:	push	{r6}		@ (str r6, [sp, #-4]!)
  70:	pop	{pc}		@ (ldr pc, [sp], #4)
  74:	b	 0x98 <skip>

 0x00000078 <after_pop>:
  78:	mov	r3, #85	@ 0x55
  7c:	str	r3, [r0, #20]
  80:	ldr	r7, [pc, #56]	@  0xc0 <done+0x10>
  84:	mov	r1, #21
  88:	mov	lr, pc
  8c:	bx	r7
  90:	str	r1, [r0, #24]
  94:	b	 0xb0 <done>

 0x00000098 <skip>:
  98:	mov	r3, #56832	@ 0xde00
  9c:	orr	r3, r3, #173	@ 0xad
  a0:	str	r3, [r0, #12]
  a4:	b	 0x98 <skip>

 0x000000a8 <helper>:
  a8:	add	r1, r1, r1
  ac:	bx	lr

 0x000000b0 <done>:
  b0:	mov	lr, fp
  b4:	bx	lr
  b8:	.word	0x00000058
  bc:	.word	0x00000078
  c0:	.word	0x000000a8
