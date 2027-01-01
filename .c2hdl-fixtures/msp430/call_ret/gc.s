
/home/ftp/tmp/c2hdl_vib/.c2hdl-fixtures/msp430/call_ret/gc.elf：     文件格式 elf32-msp430


Disassembly of section .text:

 0x00000000 <_start>:
   0:	mov	r1,	r15	;
   2:	mov	#4112,	r5	;#0x1010
   6:	mov	#6,	r12	;
   a:	call	#52		;#0x0034
   e:	mov	r12,	0(r5)	;
  12:	mov	#4112,	r13	;#0x1010
  16:	mov	#6,	r12	;
  1a:	call	#92		;#0x005c
  1e:	mov	r12,	2(r5)	;
  22:	call	#118		;#0x0076
  26:	mov	r12,	4(r5)	;
  2a:	mov	r1,	r14	;
  2c:	sub	r15,	r14	;
  2e:	mov	r14,	6(r5)	;
  32:	ret			

 0x00000034 <fact>:
  34:	cmp	#2,	r12	;r3 As==10
  36:	jl	$+18     	;abs 0x48
  38:	push	r12		;
  3a:	dec	r12		;
  3c:	call	#52		;#0x0034
  40:	pop	r13		;
  42:	call	#76		;#0x004c
  46:	ret			

 0x00000048 <fact_base>:
  48:	mov	#1,	r12	;r3 As==01
  4a:	ret			

 0x0000004c <mul16>:
  4c:	mov	r12,	r14	;
  4e:	clr	r12		;

 0x00000050 <mul_loop>:
  50:	cmp	#0,	r14	;r3 As==00
  52:	jz	$+8      	;abs 0x5a
  54:	add	r13,	r12	;
  56:	dec	r14		;
  58:	jmp	$-8      	;abs 0x50

 0x0000005a <mul_done>:
  5a:	ret			

 0x0000005c <sum_to>:
  5c:	push	r4		;
  5e:	push	r5		;
  60:	clr	r4		;
  62:	mov	r12,	r5	;

 0x00000064 <sum_loop>:
  64:	cmp	#0,	r5	;r3 As==00
  66:	jz	$+8      	;abs 0x6e
  68:	add	r5,	r4	;
  6a:	dec	r5		;
  6c:	jmp	$-8      	;abs 0x64

 0x0000006e <sum_done>:
  6e:	mov	r4,	r12	;
  70:	pop	r5		;
  72:	pop	r4		;
  74:	ret			

 0x00000076 <indirect>:
  76:	mov	#126,	r13	;#0x007e
  7a:	call	r13		;
  7c:	ret			

 0x0000007e <ind_target>:
  7e:	mov	#4660,	r12	;#0x1234
  82:	ret			
