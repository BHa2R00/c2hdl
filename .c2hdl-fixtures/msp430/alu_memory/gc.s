
/home/ftp/tmp/c2hdl_vib/.c2hdl-fixtures/msp430/alu_memory/gc.elf：     文件格式 elf32-msp430


Disassembly of section .text:

 0x00000000 <_start>:
   0:	mov	#4112,	r5	;#0x1010
   4:	mov	#16,	0(r5)	;#0x0010
   a:	mov	#5,	2(r5)	;
  10:	mov	#256,	4(r5)	;#0x0100
  16:	mov	#3,	r4	;
  1a:	add	@r5,	r4	;
  1c:	mov	r4,	6(r5)	;
  20:	mov	#5,	r4	;
  24:	sub	2(r5),	r4	;
  28:	mov	r4,	8(r5)	;
  2c:	mov	#255,	r4	;#0x00ff
  30:	and	@r5,	r4	;
  32:	mov	r4,	10(r5)	; 0x000a
  36:	mov	#16,	r4	;#0x0010
  3a:	xor	2(r5),	r4	;
  3e:	mov	r4,	12(r5)	; 0x000c
  42:	add	#17,	4(r5)	;#0x0011
  48:	dec	4(r5)		;
  4c:	mov	4(r5),	14(r5)	; 0x000e
  52:	mov	#1,	r4	;r3 As==01
  54:	bit	#1,	0(r5)	;r3 As==01
  58:	jz	$+6      	;abs 0x5e
  5a:	mov	#-8531,	r4	;#0xdead

 0x0000005e <bit_ok>:
  5e:	mov	r4,	16(r5)	; 0x0010
  62:	mov	#4112,	r6	;#0x1010
  66:	clr	r7		;
  68:	add	@r6+,	r7	;
  6a:	add	@r6+,	r7	;
  6c:	mov	r7,	18(r5)	; 0x0012
  70:	mov	r6,	20(r5)	; 0x0014
  74:	mov	#4,	&0x1028	;r2 As==10
  78:	add	@r5,	&0x1028	;
  7c:	add	2(r5),	&0x1028	;
