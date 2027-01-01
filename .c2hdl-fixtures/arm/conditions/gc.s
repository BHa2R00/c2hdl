
/home/ftp/tmp/c2hdl_vib/.c2hdl-fixtures/arm/conditions/gc.elf：     文件格式 elf32-littlearm


Disassembly of section .text:

 0x00000000 <_start>:
   0:	mov	r0, #4096	@ 0x1000
   4:	mov	r6, #0
   8:	mov	r1, #5
   c:	cmp	r1, #5
  10:	bne	 0x11c <fail>
  14:	beq	 0x1c <_start+0x1c>
  18:	b	 0x11c <fail>
  1c:	add	r6, r6, #1
  20:	mov	r1, #0
  24:	cmp	r1, #1
  28:	bpl	 0x11c <fail>
  2c:	bmi	 0x34 <_start+0x34>
  30:	b	 0x11c <fail>
  34:	add	r6, r6, #1
  38:	mov	r1, #5
  3c:	cmp	r1, #10
  40:	bcs	 0x11c <fail>
  44:	bcc	 0x4c <_start+0x4c>
  48:	b	 0x11c <fail>
  4c:	add	r6, r6, #1
  50:	mov	r1, #10
  54:	cmp	r1, #5
  58:	bcc	 0x11c <fail>
  5c:	bcs	 0x64 <_start+0x64>
  60:	b	 0x11c <fail>
  64:	add	r6, r6, #1
  68:	mov	r1, #-2147483648	@ 0x80000000
  6c:	sub	r1, r1, #1
  70:	adds	r1, r1, #1
  74:	bvc	 0x11c <fail>
  78:	bvs	 0x80 <_start+0x80>
  7c:	b	 0x11c <fail>
  80:	add	r6, r6, #1
  84:	mov	r1, #5
  88:	cmp	r1, #2
  8c:	bls	 0x11c <fail>
  90:	bhi	 0x98 <_start+0x98>
  94:	b	 0x11c <fail>
  98:	add	r6, r6, #1
  9c:	mov	r1, #5
  a0:	cmp	r1, #5
  a4:	bhi	 0x11c <fail>
  a8:	bls	 0xb0 <_start+0xb0>
  ac:	b	 0x11c <fail>
  b0:	add	r6, r6, #1
  b4:	mov	r1, #0
  b8:	sub	r1, r1, #1
  bc:	cmp	r1, #1
  c0:	bge	 0x11c <fail>
  c4:	blt	 0xcc <_start+0xcc>
  c8:	b	 0x11c <fail>
  cc:	add	r6, r6, #1
  d0:	mov	r1, #1
  d4:	mov	r2, #0
  d8:	sub	r2, r2, #1
  dc:	cmp	r1, r2
  e0:	ble	 0x11c <fail>
  e4:	bgt	 0xec <_start+0xec>
  e8:	b	 0x11c <fail>
  ec:	add	r6, r6, #1
  f0:	mov	r1, #5
  f4:	cmp	r1, #5
  f8:	bgt	 0x11c <fail>
  fc:	ble	 0x104 <_start+0x104>
 100:	b	 0x11c <fail>
 104:	add	r6, r6, #1
 108:	b	 0x110 <_start+0x110>
 10c:	b	 0x11c <fail>
 110:	add	r6, r6, #1
 114:	str	r6, [r0]
 118:	bx	lr

 0x0000011c <fail>:
 11c:	mov	r6, #56832	@ 0xde00
 120:	orr	r6, r6, #173	@ 0xad
 124:	str	r6, [r0]
 128:	bx	lr
