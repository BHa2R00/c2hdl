
/home/ftp/tmp/c2hdl_vib/.c2hdl-fixtures/arm/data_proc/gc.elf：     文件格式 elf32-littlearm


Disassembly of section .text:

 0x00000000 <_start>:
   0:	mov	r0, #4096	@ 0x1000
   4:	mov	r1, #12
   8:	add	r2, r1, #5
   c:	str	r2, [r0]
  10:	sub	r2, r1, #5
  14:	str	r2, [r0, #4]
  18:	bic	r2, r1, #4
  1c:	str	r2, [r0, #8]
  20:	orr	r2, r1, #3
  24:	str	r2, [r0, #12]
  28:	mov	r3, #1
  2c:	lsl	r2, r1, r3
  30:	str	r2, [r0, #16]
  34:	mov	r3, #65536	@ 0x10000
  38:	lsl	r3, r3, #4
  3c:	str	r3, [r0, #20]
  40:	mvn	r2, r1
  44:	str	r2, [r0, #24]
  48:	rsb	r2, r1, #30
  4c:	str	r2, [r0, #28]
  50:	mov	r4, #7
  54:	mul	r2, r1, r4
  58:	str	r2, [r0, #32]
  5c:	mla	r2, r1, r4, r2
  60:	str	r2, [r0, #36]	@ 0x24
  64:	mvn	r5, #0
  68:	adds	r6, r5, #1
  6c:	str	r6, [r0, #40]	@ 0x28
  70:	adc	r7, r6, #0
  74:	str	r7, [r0, #44]	@ 0x2c
  78:	mov	r5, #240	@ 0xf0
  7c:	eor	r2, r5, #15
  80:	str	r2, [r0, #48]	@ 0x30
  84:	mvn	r5, #255	@ 0xff
  88:	asr	r2, r5, #4
  8c:	str	r2, [r0, #52]	@ 0x34
  90:	mvn	r5, #255	@ 0xff
  94:	lsr	r2, r5, #4
  98:	str	r2, [r0, #56]	@ 0x38
  9c:	mov	r1, #0
  a0:	tst	r5, #15
  a4:	beq	 0xac <_start+0xac>
  a8:	b	 0xd4 <fail>
  ac:	mov	r5, #16
  b0:	teq	r5, #16
  b4:	beq	 0xbc <_start+0xbc>
  b8:	b	 0xd4 <fail>
  bc:	mov	r5, #5
  c0:	cmn	r5, #1
  c4:	bmi	 0xd4 <fail>
  c8:	mov	r5, #8
  cc:	str	r5, [r0, #60]	@ 0x3c
  d0:	bx	lr

 0x000000d4 <fail>:
  d4:	mov	r5, #56832	@ 0xde00
  d8:	orr	r5, r5, #173	@ 0xad
  dc:	str	r5, [r0, #60]	@ 0x3c
  e0:	bx	lr
