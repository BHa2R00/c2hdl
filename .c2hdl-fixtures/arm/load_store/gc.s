
/home/ftp/tmp/c2hdl_vib/.c2hdl-fixtures/arm/load_store/gc.elf：     文件格式 elf32-littlearm


Disassembly of section .text:

 0x00000000 <_start>:
   0:	mov	r0, #4096	@ 0x1000
   4:	ldr	r1, [pc, #200]	@  0xd4 <_start+0xd4>
   8:	str	r1, [r0]
   c:	ldr	r1, [pc, #196]	@  0xd8 <_start+0xd8>
  10:	str	r1, [r0, #4]
  14:	ldr	r1, [pc, #192]	@  0xdc <_start+0xdc>
  18:	str	r1, [r0, #8]
  1c:	ldrb	r2, [r0]
  20:	str	r2, [r0, #16]
  24:	ldrb	r2, [r0, #1]
  28:	str	r2, [r0, #20]
  2c:	ldrsb	r2, [r0, #4]
  30:	str	r2, [r0, #24]
  34:	ldrsb	r2, [r0, #5]
  38:	str	r2, [r0, #28]
  3c:	ldrsb	r2, [r0, #8]
  40:	str	r2, [r0, #32]
  44:	ldrsb	r2, [r0, #9]
  48:	str	r2, [r0, #36]	@ 0x24
  4c:	ldrh	r2, [r0, #4]
  50:	str	r2, [r0, #40]	@ 0x28
  54:	ldrsh	r2, [r0, #4]
  58:	str	r2, [r0, #44]	@ 0x2c
  5c:	ldrsh	r2, [r0, #8]
  60:	str	r2, [r0, #48]	@ 0x30
  64:	mov	r3, #170	@ 0xaa
  68:	strb	r3, [r0]
  6c:	mov	r3, #187	@ 0xbb
  70:	strh	r3, [r0, #2]
  74:	ldr	r2, [r0]
  78:	str	r2, [r0, #52]	@ 0x34
  7c:	add	r4, r0, #0
  80:	ldr	r2, [r4, #8]!
  84:	str	r2, [r0, #56]	@ 0x38
  88:	str	r4, [r0, #60]	@ 0x3c
  8c:	add	r4, r0, #4
  90:	ldr	r2, [r4], #4
  94:	str	r2, [r0, #64]	@ 0x40
  98:	str	r4, [r0, #68]	@ 0x44
  9c:	add	r5, r0, #128	@ 0x80
  a0:	mov	r3, #17
  a4:	strb	r3, [r5], #1
  a8:	mov	r3, #34	@ 0x22
  ac:	strb	r3, [r5], #1
  b0:	mov	r3, #51	@ 0x33
  b4:	strb	r3, [r5], #1
  b8:	mov	r3, #68	@ 0x44
  bc:	strb	r3, [r5], #1
  c0:	ldr	r2, [r0, #128]	@ 0x80
  c4:	str	r2, [r0, #72]	@ 0x48
  c8:	sub	r2, r5, r0
  cc:	str	r2, [r0, #76]	@ 0x4c
  d0:	bx	lr
  d4:	.word	0x12345678
  d8:	.word	0x0000abcd
  dc:	.word	0x0000ff80
