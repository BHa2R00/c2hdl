00000000 <helper>:
   0:	00150513          	addi	a0,a0,1
   4:	00008067          	ret
00000008 <mul_runtime>:
   8:	00050793          	mv	a5,a0
   c:	00000513          	li	a0,0
  10:	00059463          	bnez	a1,18 <mul_runtime+0x10>
  14:	00008067          	ret
  18:	0015f713          	andi	a4,a1,1
  1c:	00070463          	beqz	a4,24 <mul_runtime+0x1c>
  20:	00f50533          	add	a0,a0,a5
  24:	00179793          	slli	a5,a5,0x1
  28:	0015d593          	srli	a1,a1,0x1
  2c:	fe5ff06f          	j	10 <mul_runtime+0x8>
00000030 <target_fn>:
  30:	ff810113          	addi	sp,sp,-8
  34:	00300593          	li	a1,3
  38:	00112223          	sw	ra,4(sp)
  3c:	00812023          	sw	s0,0(sp)
  40:	00050413          	mv	s0,a0
  44:	fc5ff0ef          	jal	8 <mul_runtime>
  48:	fb9ff0ef          	jal	0 <helper>
  4c:	00412083          	lw	ra,4(sp)
  50:	00850533          	add	a0,a0,s0
  54:	00012403          	lw	s0,0(sp)
  58:	00810113          	addi	sp,sp,8
  5c:	00008067          	ret
