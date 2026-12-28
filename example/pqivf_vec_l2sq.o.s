00000000 <pqi_sq2>:
   0:	fec10113          	addi	sp,sp,-20
   4:	00812623          	sw	s0,12(sp)
   8:	00001417          	auipc	s0,0x1
   c:	01c40413          	addi	s0,s0,28 # 1024 <g_pq_tables_ready>
  10:	00042583          	lw	a1,0(s0)
  14:	00112823          	sw	ra,16(sp)
  18:	00912423          	sw	s1,8(sp)
  1c:	00a12023          	sw	a0,0(sp)
  20:	02059c63          	bnez	a1,58 <pqi_sq2+0x58>
  24:	00001497          	auipc	s1,0x1
  28:	00448493          	addi	s1,s1,4 # 1028 <g_pq_sq2>
  2c:	00058513          	mv	a0,a1
  30:	00b12223          	sw	a1,4(sp)
  34:	054000ef          	jal	88 <__mulsi3>
  38:	00412583          	lw	a1,4(sp)
  3c:	00a4a023          	sw	a0,0(s1)
  40:	0ff00793          	li	a5,255
  44:	00158593          	addi	a1,a1,1
  48:	00448493          	addi	s1,s1,4
  4c:	fef590e3          	bne	a1,a5,2c <pqi_sq2+0x2c>
  50:	00100793          	li	a5,1
  54:	00f42023          	sw	a5,0(s0)
  58:	00012503          	lw	a0,0(sp)
  5c:	0fe00793          	li	a5,254
  60:	00a7d463          	bge	a5,a0,68 <pqi_sq2+0x68>
  64:	00078513          	mv	a0,a5
  68:	00251513          	slli	a0,a0,0x2
  6c:	00a40433          	add	s0,s0,a0
  70:	00442503          	lw	a0,4(s0)
  74:	01012083          	lw	ra,16(sp)
  78:	00c12403          	lw	s0,12(sp)
  7c:	00812483          	lw	s1,8(sp)
  80:	01410113          	addi	sp,sp,20
  84:	00008067          	ret
00000088 <__mulsi3>:
  88:	41f55793          	srai	a5,a0,0x1f
  8c:	00a7c733          	xor	a4,a5,a0
  90:	40f70733          	sub	a4,a4,a5
  94:	00058693          	mv	a3,a1
  98:	00000793          	li	a5,0
  9c:	00069c63          	bnez	a3,b4 <__mulsi3+0x2c>
  a0:	00b54533          	xor	a0,a0,a1
  a4:	00055463          	bgez	a0,ac <__mulsi3+0x24>
  a8:	40f007b3          	neg	a5,a5
  ac:	00078513          	mv	a0,a5
  b0:	00008067          	ret
  b4:	0016f613          	andi	a2,a3,1
  b8:	00060463          	beqz	a2,c0 <__mulsi3+0x38>
  bc:	00e787b3          	add	a5,a5,a4
  c0:	00171713          	slli	a4,a4,0x1
  c4:	0016d693          	srli	a3,a3,0x1
  c8:	fd5ff06f          	j	9c <__mulsi3+0x14>
000000cc <pq_hw_vec_l2sq>:
  cc:	fe810113          	addi	sp,sp,-24
  d0:	00812823          	sw	s0,16(sp)
  d4:	00912623          	sw	s1,12(sp)
  d8:	00112a23          	sw	ra,20(sp)
  dc:	00a12023          	sw	a0,0(sp)
  e0:	00000413          	li	s0,0
  e4:	00000493          	li	s1,0
  e8:	00c44e63          	blt	s0,a2,104 <pq_hw_vec_l2sq+0x38>
  ec:	01412083          	lw	ra,20(sp)
  f0:	01012403          	lw	s0,16(sp)
  f4:	00048513          	mv	a0,s1
  f8:	00c12483          	lw	s1,12(sp)
  fc:	01810113          	addi	sp,sp,24
 100:	00008067          	ret
 104:	00012783          	lw	a5,0(sp)
 108:	00858733          	add	a4,a1,s0
 10c:	00070703          	lb	a4,0(a4)
 110:	008787b3          	add	a5,a5,s0
 114:	00078783          	lb	a5,0(a5)
 118:	00c12423          	sw	a2,8(sp)
 11c:	00b12223          	sw	a1,4(sp)
 120:	40e787b3          	sub	a5,a5,a4
 124:	41f7d513          	srai	a0,a5,0x1f
 128:	00f547b3          	xor	a5,a0,a5
 12c:	40a78533          	sub	a0,a5,a0
 130:	ed1ff0ef          	jal	0 <pqi_sq2>
 134:	00812603          	lw	a2,8(sp)
 138:	00412583          	lw	a1,4(sp)
 13c:	00a484b3          	add	s1,s1,a0
 140:	00140413          	addi	s0,s0,1
 144:	fa5ff06f          	j	e8 <pq_hw_vec_l2sq+0x1c>
