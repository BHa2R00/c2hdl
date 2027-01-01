
/home/ftp/tmp/c2hdl_vib/.c2hdl-fixtures/msp430/tmp_c1/gc.elf：     文件格式 elf32-msp430


Disassembly of section .text:

 0x00000000 <_start>:
   0:	mov	#4112,	r5	;#0x1010
   4:	clr	r6		;
   6:	mov	#5,	r4	;
   a:	cmp	#5,	r4	;
   e:	jnz	$+6      	;abs 0x14
  10:	mov	#1,	r6	;r3 As==01
  12:	jmp	$+6      	;abs 0x18

 0x00000014 <f1>:
  14:	mov	#-8531,	r6	;#0xdead

 0x00000018 <c1>:
  18:	mov	r6,	0(r5)	;
  1c:	clr	r6		;
  1e:	clr	r4		;
  20:	cmp	#1,	r4	;r3 As==01
  22:	jn	$+6      	;abs 0x28
  24:	mov	#2,	r6	;r3 As==10
  26:	jmp	$+6      	;abs 0x2c

 0x00000028 <f2>:
  28:	mov	#-8531,	r6	;#0xdead

 0x0000002c <c2>:
  2c:	mov	r6,	2(r5)	;
  30:	clr	r6		;
  32:	mov	#-1,	r4	;r3 As==11
  34:	cmp	#1,	r4	;r3 As==01
  36:	jge	$+8      	;abs 0x3e
  38:	mov	#3,	r6	;
  3c:	jmp	$+6      	;abs 0x42

 0x0000003e <f3>:
  3e:	mov	#-8531,	r6	;#0xdead

 0x00000042 <c3>:
  42:	mov	r6,	4(r5)	;
  46:	clr	r6		;
  48:	mov	#1,	r4	;r3 As==01
  4a:	cmp	#-1,	r4	;r3 As==11
  4c:	jl	$+6      	;abs 0x52
  4e:	mov	#4,	r6	;r2 As==10
  50:	jmp	$+6      	;abs 0x56

 0x00000052 <f4>:
  52:	mov	#-8531,	r6	;#0xdead

 0x00000056 <c4>:
  56:	mov	r6,	6(r5)	;
  5a:	clr	r6		;
  5c:	mov	#-1,	r4	;r3 As==11
  5e:	inc	r4		;
  60:	jnc	$+8      	;abs 0x68
  62:	mov	#5,	r6	;
  66:	jmp	$+6      	;abs 0x6c

 0x00000068 <f5>:
  68:	mov	#-8531,	r6	;#0xdead

 0x0000006c <c5>:
  6c:	mov	r6,	8(r5)	;
  70:	clr	r6		;
  72:	mov	#1,	r4	;r3 As==01
  74:	decd	r4		;
  76:	jc	$+8      	;abs 0x7e
  78:	mov	#6,	r6	;
  7c:	jmp	$+6      	;abs 0x82

 0x0000007e <f6>:
  7e:	mov	#-8531,	r6	;#0xdead

 0x00000082 <c6>:
  82:	mov	r6,	10(r5)	; 0x000a
