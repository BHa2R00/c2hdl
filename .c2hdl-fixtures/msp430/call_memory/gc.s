
/home/ftp/tmp/c2hdl_vib/.c2hdl-fixtures/msp430/call_memory/gc.elf：     文件格式 elf32-msp430


Disassembly of section .text:

 0x00000000 <_start>:
   0:	mov	r1,	r15	;
   2:	mov	#4112,	r13	;#0x1010
   6:	mov	#98,	0(r13)	;#0x0062
   c:	mov	#104,	2(r13)	;#0x0068
  12:	mov	#98,	4(r13)	;#0x0062
  18:	call	@r13		;
  1a:	mov	r12,	16(r13)	; 0x0010
  1e:	call	2(r13)		;
  22:	mov	r12,	18(r13)	; 0x0012
  26:	call	&0x1010		;
  2a:	mov	r12,	20(r13)	; 0x0014
  2e:	mov	#4116,	r14	;#0x1014
  32:	call	@r14+		;
  34:	mov	r12,	22(r13)	; 0x0016
  38:	mov	r14,	24(r13)	; 0x0018
  3c:	mov	#104,	&0x1030	;#0x0068
  42:	call	0x0fec		;PC rel. 0x1030
  46:	mov	r12,	28(r13)	; 0x001c
  4a:	mov	0x0fe4,	r12	;PC rel. 0x1030
  4e:	mov	#104,	r14	;#0x0068
  52:	sub	r12,	r14	;
  54:	mov	r14,	30(r13)	; 0x001e
  58:	mov	r1,	r14	;
  5a:	sub	r15,	r14	;
  5c:	mov	r14,	26(r13)	; 0x001a
  60:	ret			

 0x00000062 <far_a>:
  62:	mov	#4369,	r12	;#0x1111
  66:	ret			

 0x00000068 <far_b>:
  68:	mov	#8738,	r12	;#0x2222
  6c:	ret			
