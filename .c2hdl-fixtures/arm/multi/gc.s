
/home/ftp/tmp/c2hdl_vib/.c2hdl-fixtures/arm/multi/gc.elf：     文件格式 elf32-littlearm


Disassembly of section .text:

 0x00000000 <_start>:
   0:	mov	sl, lr
   4:	mov	r0, #4096	@ 0x1000
   8:	add	r1, r0, #32
   c:	mov	r2, #1
  10:	mov	r3, #2
  14:	mov	r4, #3
  18:	stmia	r1!, {r2, r3, r4}
  1c:	str	r1, [r0]
  20:	sub	r1, r1, #12
  24:	ldm	r1, {r5, r6, r7}
  28:	str	r5, [r0, #4]
  2c:	str	r6, [r0, #8]
  30:	str	r7, [r0, #12]
  34:	add	r1, r0, #96	@ 0x60
  38:	mov	r2, #170	@ 0xaa
  3c:	mov	r3, #187	@ 0xbb
  40:	stmdb	r1!, {r2, r3}
  44:	str	r1, [r0, #16]
  48:	ldr	r5, [r0, #88]	@ 0x58
  4c:	str	r5, [r0, #20]
  50:	ldr	r5, [r0, #92]	@ 0x5c
  54:	str	r5, [r0, #24]
  58:	add	r9, r0, #256	@ 0x100
  5c:	mov	sp, r9
  60:	mov	r2, #85	@ 0x55
  64:	push	{r2, lr}
  68:	pop	{r5, r6}
  6c:	str	r5, [r0, #28]
  70:	sub	r5, sp, r9
  74:	str	r5, [r0, #32]
  78:	mov	r1, #0
  7c:	mov	r2, #3
  80:	bl	 0xb8 <outer>
  84:	str	r1, [r0, #36]	@ 0x24
  88:	mov	r2, #5
  8c:	bl	 0xd0 <fact>
  90:	str	r2, [r0, #40]	@ 0x28
  94:	mov	r1, #7
  98:	bl	 0xf8 <via_reg>
  9c:	str	r1, [r0, #44]	@ 0x2c

 0x000000a0 <pc_here>:
  a0:	mov	r3, pc
  a4:	ldr	r4, [pc, #84]	@  0x100 <via_reg+0x8>
  a8:	sub	r3, r3, r4
  ac:	str	r3, [r0, #48]	@ 0x30
  b0:	mov	lr, sl
  b4:	bx	lr

 0x000000b8 <outer>:
  b8:	push	{lr}		@ (str lr, [sp, #-4]!)
  bc:	add	r1, r1, #1
  c0:	bl	 0xc8 <inner>
  c4:	pop	{pc}		@ (ldr pc, [sp], #4)

 0x000000c8 <inner>:
  c8:	add	r1, r1, r2
  cc:	bx	lr

 0x000000d0 <fact>:
  d0:	cmp	r2, #1
  d4:	ble	 0xf0 <fact_done>
  d8:	push	{r2, lr}
  dc:	sub	r2, r2, #1
  e0:	bl	 0xd0 <fact>
  e4:	pop	{r3, lr}
  e8:	mul	r2, r3, r2
  ec:	bx	lr

 0x000000f0 <fact_done>:
  f0:	mov	r2, #1
  f4:	bx	lr

 0x000000f8 <via_reg>:
  f8:	add	r1, r1, r1
  fc:	bx	lr
 100:	.word	0x000000a0
