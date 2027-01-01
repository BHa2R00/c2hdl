module fx (clk, rstb, setb, idle, pc, pc0, addr, size, valid, write, wdata, rdata, ready, r0_init, r1_init, r12_init, r13_init, r14_init, r15_init, msp_ret_init, msp_tmp_init, msp_ld_init, msp_entry_init);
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
input [15:0] r0_init, r1_init, r12_init, r13_init, r14_init, r15_init, msp_ret_init, msp_tmp_init, msp_ld_init, msp_entry_init;
wire [31:0] rdata_w = rdata;
wire [15:0] rdata_h = rdata;
wire [ 7:0] rdata_b = rdata;
reg [15:0] zero, r0, r1, r12, r13, r14, r15, msp_ret, msp_tmp, msp_ld, msp_entry;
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
      pc <= (pc0 > 'h6C) ? 'h6C + 2 : pc0;
      r0 <= r0_init;
      r1 <= r1_init;
      r12 <= r12_init;
      r13 <= r13_init;
      r14 <= r14_init;
      r15 <= r15_init;
      msp_ret <= msp_ret_init;
      msp_tmp <= msp_tmp_init;
      msp_ld <= msp_ld_init;
      msp_entry <= msp_entry_init;
      msp_step <= 4'd0;
      idle <= 0;
    end
    else if(!idle) begin
      pc <= (pc > 'h6C) ? 'h6C + 2 : pc + 2;
      if(pc == msp_entry_init) idle <= 1;
      case(pc)
    // 00000000: mov
'h00000000 : begin pc <= pc + 2; r15 <= r1; end
    // 00000002: mov
'h00000002 : begin pc <= pc + 4; r13 <= 16'h1010; end
    // 00000006: mov
'h00000006 : begin pc <= pc + 6; if(!valid) begin addr = $signed(0) + $signed(r13); valid <= 1; write <= 1; size <= 2; wdata <= 16'h0062; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; end end
    // 0000000C: mov
'h0000000C : begin pc <= pc + 6; if(!valid) begin addr = $signed(2) + $signed(r13); valid <= 1; write <= 1; size <= 2; wdata <= 16'h0068; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; end end
    // 00000012: mov
'h00000012 : begin pc <= pc + 6; if(!valid) begin addr = $signed(4) + $signed(r13); valid <= 1; write <= 1; size <= 2; wdata <= 16'h0062; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; end end
    // 00000018: call
'h00000018 : begin case(msp_step)
  0: begin pc <= pc; if(!valid) begin r1 <= r1 - 2; addr = $signed(r1) - $signed(2); valid <= 1; write <= 1; size <= 2; wdata <= pc + 2; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; msp_step <= 2'd1; pc <= pc; end end
  1: begin pc <= pc; if(!valid) begin addr = $signed(0) + $signed(r13); valid <= 1; write <= 0; size <= 2; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; msp_ret = rdata_w;  msp_step <= 2'd0; pc <= msp_ret; end end
  default: begin pc <= pc; end
 endcase end
    // 0000001A: mov
'h0000001A : begin pc <= pc + 4; if(!valid) begin addr = $signed(16) + $signed(r13); valid <= 1; write <= 1; size <= 2; wdata <= r12; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; end end
    // 0000001E: call
'h0000001E : begin case(msp_step)
  0: begin pc <= pc; if(!valid) begin r1 <= r1 - 2; addr = $signed(r1) - $signed(2); valid <= 1; write <= 1; size <= 2; wdata <= pc + 4; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; msp_step <= 2'd1; pc <= pc; end end
  1: begin pc <= pc; if(!valid) begin addr = $signed(2) + $signed(r13); valid <= 1; write <= 0; size <= 2; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; msp_ret = rdata_w;  msp_step <= 2'd0; pc <= msp_ret; end end
  default: begin pc <= pc; end
 endcase end
    // 00000022: mov
'h00000022 : begin pc <= pc + 4; if(!valid) begin addr = $signed(18) + $signed(r13); valid <= 1; write <= 1; size <= 2; wdata <= r12; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; end end
    // 00000026: call
'h00000026 : begin case(msp_step)
  0: begin pc <= pc; if(!valid) begin r1 <= r1 - 2; addr = $signed(r1) - $signed(2); valid <= 1; write <= 1; size <= 2; wdata <= pc + 4; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; msp_step <= 2'd1; pc <= pc; end end
  1: begin pc <= pc; if(!valid) begin addr = $signed(4112) + $signed(0); valid <= 1; write <= 0; size <= 2; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; msp_ret = rdata_w;  msp_step <= 2'd0; pc <= msp_ret; end end
  default: begin pc <= pc; end
 endcase end
    // 0000002A: mov
'h0000002A : begin pc <= pc + 4; if(!valid) begin addr = $signed(20) + $signed(r13); valid <= 1; write <= 1; size <= 2; wdata <= r12; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; end end
    // 0000002E: mov
'h0000002E : begin pc <= pc + 4; r14 <= 16'h1014; end
    // 00000032: call
'h00000032 : begin case(msp_step)
  0: begin pc <= pc; if(!valid) begin r1 <= r1 - 2; addr = $signed(r1) - $signed(2); valid <= 1; write <= 1; size <= 2; wdata <= pc + 2; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; msp_step <= 2'd1; pc <= pc; end end
  1: begin pc <= pc; if(!valid) begin addr = $signed(0) + $signed(r14); valid <= 1; write <= 0; size <= 2; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; msp_ret = rdata_w; r14 <= r14 + 2;  msp_step <= 2'd0; pc <= msp_ret; end end
  default: begin pc <= pc; end
 endcase end
    // 00000034: mov
'h00000034 : begin pc <= pc + 4; if(!valid) begin addr = $signed(22) + $signed(r13); valid <= 1; write <= 1; size <= 2; wdata <= r12; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; end end
    // 00000038: mov
'h00000038 : begin pc <= pc + 4; if(!valid) begin addr = $signed(24) + $signed(r13); valid <= 1; write <= 1; size <= 2; wdata <= r14; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; end end
    // 0000003C: mov
'h0000003C : begin pc <= pc + 6; if(!valid) begin addr = $signed(4144) + $signed(0); valid <= 1; write <= 1; size <= 2; wdata <= 16'h0068; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; end end
    // 00000042: call
'h00000042 : begin case(msp_step)
  0: begin pc <= pc; if(!valid) begin r1 <= r1 - 2; addr = $signed(r1) - $signed(2); valid <= 1; write <= 1; size <= 2; wdata <= pc + 4; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; msp_step <= 2'd1; pc <= pc; end end
  1: begin pc <= pc; if(!valid) begin addr = $signed(4144) + $signed(0); valid <= 1; write <= 0; size <= 2; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; msp_ret = rdata_w;  msp_step <= 2'd0; pc <= msp_ret; end end
  default: begin pc <= pc; end
 endcase end
    // 00000046: mov
'h00000046 : begin pc <= pc + 4; if(!valid) begin addr = $signed(28) + $signed(r13); valid <= 1; write <= 1; size <= 2; wdata <= r12; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; end end
    // 0000004A: mov
'h0000004A : begin pc <= pc + 4; if(!valid) begin addr = $signed(4144) + $signed(0); valid <= 1; write <= 0; size <= 2; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; r12 <= rdata_w; end end
    // 0000004E: mov
'h0000004E : begin pc <= pc + 4; r14 <= 16'h0068; end
    // 00000052: sub
'h00000052 : begin pc <= pc + 2; msp_tmp = (r14 - r12); sr_n <= msp_tmp[15]; sr_z <= (msp_tmp == 16'd0); sr_c <= ({1'b0, r14} + {1'b0, ~r12} + 1'b1) > 17'h0ffff; sr_v <= (r14[15] != r12[15]) && (r14[15] != msp_tmp[15]); r14 <= msp_tmp;  end
    // 00000054: mov
'h00000054 : begin pc <= pc + 4; if(!valid) begin addr = $signed(30) + $signed(r13); valid <= 1; write <= 1; size <= 2; wdata <= r14; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; end end
    // 00000058: mov
'h00000058 : begin pc <= pc + 2; r14 <= r1; end
    // 0000005A: sub
'h0000005A : begin pc <= pc + 2; msp_tmp = (r14 - r15); sr_n <= msp_tmp[15]; sr_z <= (msp_tmp == 16'd0); sr_c <= ({1'b0, r14} + {1'b0, ~r15} + 1'b1) > 17'h0ffff; sr_v <= (r14[15] != r15[15]) && (r14[15] != msp_tmp[15]); r14 <= msp_tmp;  end
    // 0000005C: mov
'h0000005C : begin pc <= pc + 4; if(!valid) begin addr = $signed(26) + $signed(r13); valid <= 1; write <= 1; size <= 2; wdata <= r14; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; end end
    // 00000060: ret
'h00000060 : begin pc <= pc + 2; if(!valid) begin addr = $signed(r1) + $signed(0); valid <= 1; write <= 0; size <= 2; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; msp_ret = rdata_w; r1 <= r1 + 2; pc <= msp_ret; end end
    // 00000062: mov
'h00000062 : begin pc <= pc + 4; r12 <= 16'h1111; end
    // 00000066: ret
'h00000066 : begin pc <= pc + 2; if(!valid) begin addr = $signed(r1) + $signed(0); valid <= 1; write <= 0; size <= 2; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; msp_ret = rdata_w; r1 <= r1 + 2; pc <= msp_ret; end end
    // 00000068: mov
'h00000068 : begin pc <= pc + 4; r12 <= 16'h2222; end
    // 0000006C: ret
'h0000006C : begin pc <= pc + 2; if(!valid) begin addr = $signed(r1) + $signed(0); valid <= 1; write <= 0; size <= 2; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; msp_ret = rdata_w; r1 <= r1 + 2; pc <= msp_ret; end end
        default : pc <= pc;
      endcase
    end
  end
end
endmodule
