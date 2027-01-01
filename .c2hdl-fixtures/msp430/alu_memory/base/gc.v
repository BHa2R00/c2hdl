module fx (clk, rstb, setb, idle, pc, pc0, addr, size, valid, write, wdata, rdata, ready, r0_init, r4_init, r5_init, r6_init, r7_init, msp_tmp_init, msp_ld_init, msp_entry_init, msp_sum_init);
input clk, rstb;
input setb;
output reg idle;
output reg [6:0] pc;
input [6:0] pc0;
output reg [15:0] addr;
output reg [2:0] size;
output reg valid, write;
output reg [15:0] wdata;
input [15:0] rdata;
input ready;
input [15:0] r0_init, r4_init, r5_init, r6_init, r7_init, msp_tmp_init, msp_ld_init, msp_entry_init, msp_sum_init;
wire [31:0] rdata_w = rdata;
wire [15:0] rdata_h = rdata;
wire [ 7:0] rdata_b = rdata;
reg [15:0] zero, r0, r4, r5, r6, r7, msp_tmp, msp_ld, msp_entry, msp_sum;
reg sr_n, sr_z, sr_c, sr_v;
reg [3:0] msp_step;
always@(negedge rstb or posedge clk) begin
  if(!rstb) begin
    zero <= 16'd0;
    sr_n <= 1'b0; sr_z <= 1'b0; sr_c <= 1'b0; sr_v <= 1'b0;
    msp_step <= 4'd0;
    idle <= 1;
    valid <= 0;
    write <= 0;
    size <= 0;
    addr = 0;
  end
  else begin
    zero <= 16'd0;
    if(!setb) begin
      pc <= (pc0 > 'h7C) ? 'h7C + 2 : pc0;
      r0 <= r0_init;
      r4 <= r4_init;
      r5 <= r5_init;
      r6 <= r6_init;
      r7 <= r7_init;
      msp_tmp <= msp_tmp_init;
      msp_ld <= msp_ld_init;
      msp_entry <= msp_entry_init;
      msp_sum <= msp_sum_init;
      msp_step <= 4'd0;
      idle <= 0;
    end
    else if(!idle) begin
      pc <= (pc > 'h7C) ? 'h7C + 2 : pc + 2;
      if(pc == msp_entry_init) idle <= 1;
      case(pc)
    // 00000000: mov
'h00000000 : begin pc <= pc + 4; r5 <= 16'h1010; end
    // 00000004: mov
'h00000004 : begin pc <= pc + 6; if(!valid) begin addr = $signed(0) + $signed(r5); valid <= 1; write <= 1; size <= 2; wdata <= 16'h0010; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; end end
    // 0000000A: mov
'h0000000A : begin pc <= pc + 6; if(!valid) begin addr = $signed(2) + $signed(r5); valid <= 1; write <= 1; size <= 2; wdata <= 16'h0005; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; end end
    // 00000010: mov
'h00000010 : begin pc <= pc + 6; if(!valid) begin addr = $signed(4) + $signed(r5); valid <= 1; write <= 1; size <= 2; wdata <= 16'h0100; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; end end
    // 00000016: mov
'h00000016 : begin pc <= pc + 4; r4 <= 16'h0003; end
    // 0000001A: add
'h0000001A : begin pc <= pc + 2; if(!valid) begin addr = $signed(0) + $signed(r5); valid <= 1; write <= 0; size <= 2; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; msp_ld = rdata_w; msp_tmp = (r4 + msp_ld); sr_n <= msp_tmp[15]; sr_z <= (msp_tmp == 16'd0); sr_c <= ({1'b0, r4} + {1'b0, msp_ld} + 1'b0) > 17'h0ffff; sr_v <= (r4[15] == msp_ld[15]) && (r4[15] != msp_tmp[15]); r4 <= msp_tmp; end end
    // 0000001C: mov
'h0000001C : begin pc <= pc + 4; if(!valid) begin addr = $signed(6) + $signed(r5); valid <= 1; write <= 1; size <= 2; wdata <= r4; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; end end
    // 00000020: mov
'h00000020 : begin pc <= pc + 4; r4 <= 16'h0005; end
    // 00000024: sub
'h00000024 : begin pc <= pc + 4; if(!valid) begin addr = $signed(2) + $signed(r5); valid <= 1; write <= 0; size <= 2; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; msp_ld = rdata_w; msp_tmp = (r4 - msp_ld); sr_n <= msp_tmp[15]; sr_z <= (msp_tmp == 16'd0); sr_c <= ({1'b0, r4} + {1'b0, ~msp_ld} + 1'b1) > 17'h0ffff; sr_v <= (r4[15] != msp_ld[15]) && (r4[15] != msp_tmp[15]); r4 <= msp_tmp; end end
    // 00000028: mov
'h00000028 : begin pc <= pc + 4; if(!valid) begin addr = $signed(8) + $signed(r5); valid <= 1; write <= 1; size <= 2; wdata <= r4; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; end end
    // 0000002C: mov
'h0000002C : begin pc <= pc + 4; r4 <= 16'h00FF; end
    // 00000030: and
'h00000030 : begin pc <= pc + 2; if(!valid) begin addr = $signed(0) + $signed(r5); valid <= 1; write <= 0; size <= 2; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; msp_ld = rdata_w; msp_tmp = (r4 & msp_ld); sr_n <= msp_tmp[15]; sr_z <= (msp_tmp == 16'd0); sr_c <= (msp_tmp != 16'd0); sr_v <= 1'b0; r4 <= msp_tmp; end end
    // 00000032: mov
'h00000032 : begin pc <= pc + 4; if(!valid) begin addr = $signed(10) + $signed(r5); valid <= 1; write <= 1; size <= 2; wdata <= r4; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; end end
    // 00000036: mov
'h00000036 : begin pc <= pc + 4; r4 <= 16'h0010; end
    // 0000003A: xor
'h0000003A : begin pc <= pc + 4; if(!valid) begin addr = $signed(2) + $signed(r5); valid <= 1; write <= 0; size <= 2; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; msp_ld = rdata_w; msp_tmp = (r4 ^ msp_ld); sr_n <= msp_tmp[15]; sr_z <= (msp_tmp == 16'd0); sr_c <= (msp_tmp != 16'd0); sr_v <= 1'b0; r4 <= msp_tmp; end end
    // 0000003E: mov
'h0000003E : begin pc <= pc + 4; if(!valid) begin addr = $signed(12) + $signed(r5); valid <= 1; write <= 1; size <= 2; wdata <= r4; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; end end
    // 00000042: add
'h00000042 : begin case(msp_step)
  0: begin pc <= pc; if(!valid) begin addr = $signed(4) + $signed(r5); valid <= 1; write <= 0; size <= 2; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; msp_ld = rdata_w; msp_tmp = (msp_ld + 16'h0011); sr_n <= msp_tmp[15]; sr_z <= (msp_tmp == 16'd0); sr_c <= ({1'b0, msp_ld} + {1'b0, 16'h0011} + 1'b0) > 17'h0ffff; sr_v <= (msp_ld[15] == 1'b0) && (msp_ld[15] != msp_tmp[15]); msp_step <= 2'd1; end end
  1: begin pc <= pc; if(!valid) begin addr = $signed(4) + $signed(r5); valid <= 1; write <= 1; size <= 2; wdata <= msp_tmp; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0;  msp_step <= 2'd0; pc <= 'h48; end end
  default: begin pc <= pc; end
 endcase end
    // 00000048: dec
'h00000048 : begin case(msp_step)
  0: begin pc <= pc; if(!valid) begin addr = $signed(4) + $signed(r5); valid <= 1; write <= 0; size <= 2; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; msp_ld = rdata_w; msp_tmp = msp_ld - 1; sr_n <= msp_tmp[15]; sr_z <= (msp_tmp == 16'd0); sr_c <= ($unsigned(msp_ld) > 16'd1); sr_v <= (msp_ld[15] && !msp_tmp[15]); msp_step <= 1; end end
  1: begin pc <= pc; if(!valid) begin addr = $signed(4) + $signed(r5); valid <= 1; write <= 1; size <= 2; wdata <= msp_tmp; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0;  msp_step <= 2'd0; pc <= 'h4C; end end
  default: begin pc <= pc; end
 endcase end
    // 0000004C: mov
'h0000004C : begin case(msp_step)
  0: begin pc <= pc; if(!valid) begin addr = $signed(4) + $signed(r5); valid <= 1; write <= 0; size <= 2; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; msp_ld = rdata_w; msp_step <= 2'd1; end end
  1: begin pc <= pc; if(!valid) begin addr = $signed(14) + $signed(r5); valid <= 1; write <= 1; size <= 2; wdata <= msp_ld; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0;  msp_step <= 2'd0; pc <= 'h52; end end
  default: begin pc <= pc; end
 endcase end
    // 00000052: mov
'h00000052 : begin pc <= pc + 2; r4 <= 16'h0001; end
    // 00000054: bit
'h00000054 : begin pc <= pc + 4; if(!valid) begin addr = $signed(0) + $signed(r5); valid <= 1; write <= 0; size <= 2; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; msp_ld = rdata_w; msp_tmp = (msp_ld & 16'h0001); sr_n <= msp_tmp[15]; sr_z <= (msp_tmp == 16'd0); sr_c <= (msp_tmp != 16'd0); sr_v <= 1'b0; pc <= 'h58; end end
    // 00000058: jz
'h00000058 : begin pc <= pc + 2; if(sr_z) pc <= 'h5E; end
    // 0000005A: mov
'h0000005A : begin pc <= pc + 4; r4 <= 16'hDEAD; end
    // 0000005E: mov
'h0000005E : begin pc <= pc + 4; if(!valid) begin addr = $signed(16) + $signed(r5); valid <= 1; write <= 1; size <= 2; wdata <= r4; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; end end
    // 00000062: mov
'h00000062 : begin pc <= pc + 4; r6 <= 16'h1010; end
    // 00000066: clr
'h00000066 : begin pc <= pc + 2; r7 <= 16'd0; end
    // 00000068: add
'h00000068 : begin pc <= pc + 2; if(!valid) begin addr = $signed(0) + $signed(r6); valid <= 1; write <= 0; size <= 2; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; msp_ld = rdata_w; msp_tmp = (r7 + msp_ld); sr_n <= msp_tmp[15]; sr_z <= (msp_tmp == 16'd0); sr_c <= ({1'b0, r7} + {1'b0, msp_ld} + 1'b0) > 17'h0ffff; sr_v <= (r7[15] == msp_ld[15]) && (r7[15] != msp_tmp[15]); r7 <= msp_tmp;  r6 <= r6 + 2;end end
    // 0000006A: add
'h0000006A : begin pc <= pc + 2; if(!valid) begin addr = $signed(0) + $signed(r6); valid <= 1; write <= 0; size <= 2; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; msp_ld = rdata_w; msp_tmp = (r7 + msp_ld); sr_n <= msp_tmp[15]; sr_z <= (msp_tmp == 16'd0); sr_c <= ({1'b0, r7} + {1'b0, msp_ld} + 1'b0) > 17'h0ffff; sr_v <= (r7[15] == msp_ld[15]) && (r7[15] != msp_tmp[15]); r7 <= msp_tmp;  r6 <= r6 + 2;end end
    // 0000006C: mov
'h0000006C : begin pc <= pc + 4; if(!valid) begin addr = $signed(18) + $signed(r5); valid <= 1; write <= 1; size <= 2; wdata <= r7; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; end end
    // 00000070: mov
'h00000070 : begin pc <= pc + 4; if(!valid) begin addr = $signed(20) + $signed(r5); valid <= 1; write <= 1; size <= 2; wdata <= r6; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; end end
    // 00000074: mov
'h00000074 : begin pc <= pc + 4; if(!valid) begin addr = $signed(4136) + $signed(0); valid <= 1; write <= 1; size <= 2; wdata <= 16'h0004; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; end end
    // 00000078: add
'h00000078 : begin case(msp_step)
  0: begin pc <= pc; if(!valid) begin addr = $signed(0) + $signed(r5); valid <= 1; write <= 0; size <= 2; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; msp_ld = rdata_w; msp_step <= 2'd1; end end
  1: begin pc <= pc; if(!valid) begin addr = $signed(4136) + $signed(0); valid <= 1; write <= 0; size <= 2; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; msp_sum = rdata_w; msp_tmp = (msp_sum + msp_ld); sr_n <= msp_tmp[15]; sr_z <= (msp_tmp == 16'd0); sr_c <= ({1'b0, msp_sum} + {1'b0, msp_ld} + 1'b0) > 17'h0ffff; sr_v <= (msp_sum[15] == msp_ld[15]) && (msp_sum[15] != msp_tmp[15]);  msp_step <= 2'd2; end end
  2: begin pc <= pc; if(!valid) begin addr = $signed(4136) + $signed(0); valid <= 1; write <= 1; size <= 2; wdata <= msp_tmp; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0;  msp_step <= 2'd0; pc <= 'h7C; end end
  default: begin pc <= pc; end
 endcase end
    // 0000007C: add
'h0000007C : begin case(msp_step)
  0: begin pc <= pc; if(!valid) begin addr = $signed(2) + $signed(r5); valid <= 1; write <= 0; size <= 2; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; msp_ld = rdata_w; msp_step <= 2'd1; end end
  1: begin pc <= pc; if(!valid) begin addr = $signed(4136) + $signed(0); valid <= 1; write <= 0; size <= 2; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; msp_sum = rdata_w; msp_tmp = (msp_sum + msp_ld); sr_n <= msp_tmp[15]; sr_z <= (msp_tmp == 16'd0); sr_c <= ({1'b0, msp_sum} + {1'b0, msp_ld} + 1'b0) > 17'h0ffff; sr_v <= (msp_sum[15] == msp_ld[15]) && (msp_sum[15] != msp_tmp[15]);  msp_step <= 2'd2; end end
  2: begin pc <= pc; if(!valid) begin addr = $signed(4136) + $signed(0); valid <= 1; write <= 1; size <= 2; wdata <= msp_tmp; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0;  msp_step <= 2'd0; pc <= 'h7E; end end
  default: begin pc <= pc; end
 endcase end
        default : pc <= pc;
      endcase
    end
  end
end
endmodule
