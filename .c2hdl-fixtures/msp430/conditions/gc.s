
/home/ftp/tmp/c2hdl_vib/.c2hdl-fixtures/msp430/conditions/gc.elf：     文件格式 elf32-msp430


Disassembly of section .text:

 0x00000000 <_start>:
   0:	mov	#4112,	r5	;#0x1010
   4:	clr	r6		;
   6:	mov	#5,	r4	;
   a:	cmp	#5,	r4	;
   e:	jnz	$+98     	;abs 0x70
  10:	jz	$+4      	;abs 0x14
  12:	jmp	$+94     	;abs 0x70

 0x00000014 <.L1^B1>:
  14:	inc	r6		;
  16:	clr	r4		;
  18:	cmp	#1,	r4	;r3 As==01
  1a:	jn	$+4      	;abs 0x1e
  1c:	jmp	$+84     	;abs 0x70

 0x0000001e <.L1^B2>:
  1e:	inc	r6		;
  20:	mov	#-1,	r4	;r3 As==11
  22:	cmp	#1,	r4	;r3 As==01
  24:	jge	$+76     	;abs 0x70
  26:	jl	$+4      	;abs 0x2a
  28:	jmp	$+72     	;abs 0x70

 0x0000002a <.L1^B3>:
  2a:	inc	r6		;
  2c:	mov	#1,	r4	;r3 As==01
  2e:	cmp	#-1,	r4	;r3 As==11
  30:	jl	$+64     	;abs 0x70
  32:	jge	$+4      	;abs 0x36
  34:	jmp	$+60     	;abs 0x70

 0x00000036 <.L1^B4>:
  36:	inc	r6		;
  38:	mov	#-1,	r4	;r3 As==11
  3a:	inc	r4		;
  3c:	jnc	$+52     	;abs 0x70
  3e:	jnz	$+50     	;abs 0x70
  40:	jz	$+4      	;abs 0x44
  42:	jmp	$+46     	;abs 0x70

 0x00000044 <.L1^B5>:
  44:	inc	r6		;
  46:	mov	r4,	0(r5)	;
  4a:	mov	#1,	r4	;r3 As==01
  4c:	decd	r4		;
  4e:	jc	$+34     	;abs 0x70
  50:	jnc	$+4      	;abs 0x54
  52:	jmp	$+30     	;abs 0x70

 0x00000054 <.L1^B6>:
  54:	inc	r6		;
  56:	mov	#32767,	r4	;#0x7fff
  5a:	inc	r4		;
  5c:	jge	$+4      	;abs 0x60
  5e:	jmp	$+18     	;abs 0x70

 0x00000060 <.L1^B7>:
  60:	inc	r6		;
  62:	mov	#-32768,r4	;#0x8000
  66:	dec	r4		;
  68:	jl	$+4      	;abs 0x6c
  6a:	jmp	$+6      	;abs 0x70

 0x0000006c <.L1^B8>:
  6c:	inc	r6		;
  6e:	jmp	$+6      	;abs 0x74

 0x00000070 <fail>:
  70:	mov	#-8531,	r6	;#0xdead

 0x00000074 <done>:
  74:	mov	r6,	2(r5)	;
