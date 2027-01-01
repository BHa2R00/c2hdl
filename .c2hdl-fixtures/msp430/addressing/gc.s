
/home/ftp/tmp/c2hdl_vib/.c2hdl-fixtures/msp430/addressing/gc.elf：     文件格式 elf32-msp430


Disassembly of section .text:

 0x00000000 <_start>:
   0:	mov	#4112,	r5	;#0x1010
   4:	mov	#4660,	0(r5)	;#0x1234
   a:	mov.b	#171,	2(r5)	;#0x00ab
  10:	mov.b	#205,	3(r5)	;#0x00cd
  16:	mov	@r5,	r6	;
  18:	mov	2(r5),	r7	;
  1c:	mov	#-1,	r8	;r3 As==11
  1e:	inc	r8		;
  20:	mov	#32767,	r9	;#0x7fff
  24:	inc	r9		;
  26:	mov.b	3(r5),	r10	;
  2a:	sxt	r10		;
  2c:	mov	&0x1010,r11	;0x1010
  30:	mov	#4114,	r13	;#0x1012
  34:	mov	@r13,	r14	;
  36:	mov	#4112,	r15	;#0x1010
  3a:	mov	@r15+,	r4	;
  3c:	mov	#4128,	r5	;#0x1020
  40:	mov	r6,	0(r5)	;
  44:	mov	r7,	2(r5)	;
  48:	mov	r8,	4(r5)	;
  4c:	mov	r9,	6(r5)	;
  50:	mov	r10,	8(r5)	;
  54:	mov	r11,	10(r5)	; 0x000a
  58:	mov	r14,	12(r5)	; 0x000c
  5c:	mov	r4,	14(r5)	; 0x000e
  60:	mov	r15,	16(r5)	; 0x0010
  64:	mov	#4112,	r15	;#0x1010
  68:	mov.b	@r15+,	r4	;
  6a:	mov	r4,	18(r5)	; 0x0012
  6e:	mov	r15,	20(r5)	; 0x0014
