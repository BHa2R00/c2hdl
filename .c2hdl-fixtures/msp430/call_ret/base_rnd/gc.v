module fx (clk, rstb, setb, idle, pc, pc0, addr, size, valid, write, wdata, rdata, ready, r1_init, r4_init, r5_init, r12_init, r13_init, r14_init, r15_init, msp_ret_init, msp_tmp_init, msp_entry_init);
input clk, rstb;
input setb;
output reg idle;
output reg [7:0] pc;
input [7:0] pc0;
output reg [15:0] addr;
output reg [2:0] size;
output reg valid, write;
output reg [15:0] wdata;
input [15:0] rdata;
input ready;
input [15:0] r1_init, r4_init, r5_init, r12_init, r13_init, r14_init, r15_init, msp_ret_init, msp_tmp_init, msp_entry_init;
wire [31:0] rdata_w = rdata;
wire [15:0] rdata_h = rdata;
wire [ 7:0] rdata_b = rdata;
reg [15:0] zero, r1, r4, r5, r12, r13, r14, r15, msp_ret, msp_tmp, msp_entry;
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
      pc <= (pc0 > 'h82) ? 'h82 + 2 : pc0;
      r1 <= r1_init;
      r4 <= r4_init;
      r5 <= r5_init;
      r12 <= r12_init;
      r13 <= r13_init;
      r14 <= r14_init;
      r15 <= r15_init;
      msp_ret <= msp_ret_init;
      msp_tmp <= msp_tmp_init;
      msp_entry <= msp_entry_init;
      msp_step <= 4'd0;
      idle <= 0;
    end
    else if(!idle) begin
      pc <= (pc > 'h82) ? 'h82 + 2 : pc + 2;
      if(pc == msp_entry_init) idle <= 1;
      case(pc)
    // 00000000: mov
'h00000000 : begin pc <= pc + 2; r15 <= r1; end
    // 00000002: mov
'h00000002 : begin pc <= pc + 4; r5 <= 16'h1010; end
    // 00000006: mov
'h00000006 : begin pc <= pc + 4; r12 <= 16'h0006; end
    // 0000000A: call
'h0000000A : begin pc <= pc + 4; if(!valid) begin r1 <= r1 - 2; addr = $signed(r1) - $signed(2); valid <= 1; write <= 1; size <= 2; wdata <= pc + 4; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; pc <= 'h34; end end
    // 0000000E: mov
'h0000000E : begin pc <= pc + 4; if(!valid) begin addr = $signed(0) + $signed(r5); valid <= 1; write <= 1; size <= 2; wdata <= r12; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; end end
    // 00000012: mov
'h00000012 : begin pc <= pc + 4; r13 <= 16'h1010; end
    // 00000016: mov
'h00000016 : begin pc <= pc + 4; r12 <= 16'h0006; end
    // 0000001A: call
'h0000001A : begin pc <= pc + 4; if(!valid) begin r1 <= r1 - 2; addr = $signed(r1) - $signed(2); valid <= 1; write <= 1; size <= 2; wdata <= pc + 4; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; pc <= 'h5C; end end
    // 0000001E: mov
'h0000001E : begin pc <= pc + 4; if(!valid) begin addr = $signed(2) + $signed(r5); valid <= 1; write <= 1; size <= 2; wdata <= r12; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; end end
    // 00000022: call
'h00000022 : begin pc <= pc + 4; if(!valid) begin r1 <= r1 - 2; addr = $signed(r1) - $signed(2); valid <= 1; write <= 1; size <= 2; wdata <= pc + 4; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; pc <= 'h76; end end
    // 00000026: mov
'h00000026 : begin pc <= pc + 4; if(!valid) begin addr = $signed(4) + $signed(r5); valid <= 1; write <= 1; size <= 2; wdata <= r12; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; end end
    // 0000002A: mov
'h0000002A : begin pc <= pc + 2; r14 <= r1; end
    // 0000002C: sub
'h0000002C : begin pc <= pc + 2; msp_tmp = (r14 - r15); sr_n <= msp_tmp[15]; sr_z <= (msp_tmp == 16'd0); sr_c <= ({1'b0, r14} + {1'b0, ~r15} + 1'b1) > 17'h0ffff; sr_v <= (r14[15] != r15[15]) && (r14[15] != msp_tmp[15]); r14 <= msp_tmp;  end
    // 0000002E: mov
'h0000002E : begin pc <= pc + 4; if(!valid) begin addr = $signed(6) + $signed(r5); valid <= 1; write <= 1; size <= 2; wdata <= r14; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; end end
    // 00000032: ret
'h00000032 : begin pc <= pc + 2; if(!valid) begin addr = $signed(r1) + $signed(0); valid <= 1; write <= 0; size <= 2; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; msp_ret = rdata_w; r1 <= r1 + 2; pc <= msp_ret; end end
    // 00000034: cmp
'h00000034 : begin pc <= pc + 2; msp_tmp = (r12 - 16'h0002); sr_n <= msp_tmp[15]; sr_z <= (msp_tmp == 16'd0); sr_c <= ({1'b0, r12} + {1'b0, ~16'h0002} + 1'b1) > 17'h0ffff; sr_v <= (r12[15] != 1'b0) && (r12[15] != msp_tmp[15]);  end
    // 00000036: jl
'h00000036 : begin pc <= pc + 2; if(sr_n != sr_v) pc <= 'h48; end
    // 00000038: push
'h00000038 : begin pc <= pc + 2; if(!valid) begin r1 <= r1 - 2; addr = $signed(r1) - $signed(2); valid <= 1; write <= 1; size <= 2; wdata <= r12; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; end end
    // 0000003A: dec
'h0000003A : begin pc <= pc + 2; msp_tmp = r12 - 1; sr_n <= msp_tmp[15]; sr_z <= (msp_tmp == 16'd0); sr_c <= ($unsigned(r12) > 16'd1); sr_v <= (r12[15] && !msp_tmp[15]); r12 <= msp_tmp;  end
    // 0000003C: call
'h0000003C : begin pc <= pc + 4; if(!valid) begin r1 <= r1 - 2; addr = $signed(r1) - $signed(2); valid <= 1; write <= 1; size <= 2; wdata <= pc + 4; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; pc <= 'h34; end end
    // 00000040: pop
'h00000040 : begin pc <= pc + 2; if(!valid) begin addr = $signed(r1); valid <= 1; write <= 0; size <= 2; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; r13 <= rdata_w; r1 <= r1 + 2; end end
    // 00000042: call
'h00000042 : begin pc <= pc + 4; if(!valid) begin r1 <= r1 - 2; addr = $signed(r1) - $signed(2); valid <= 1; write <= 1; size <= 2; wdata <= pc + 4; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; pc <= 'h4C; end end
    // 00000046: ret
'h00000046 : begin pc <= pc + 2; if(!valid) begin addr = $signed(r1) + $signed(0); valid <= 1; write <= 0; size <= 2; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; msp_ret = rdata_w; r1 <= r1 + 2; pc <= msp_ret; end end
    // 00000048: mov
'h00000048 : begin pc <= pc + 2; r12 <= 16'h0001; end
    // 0000004A: ret
'h0000004A : begin pc <= pc + 2; if(!valid) begin addr = $signed(r1) + $signed(0); valid <= 1; write <= 0; size <= 2; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; msp_ret = rdata_w; r1 <= r1 + 2; pc <= msp_ret; end end
    // 0000004C: mov
'h0000004C : begin pc <= pc + 2; r14 <= r12; end
    // 0000004E: clr
'h0000004E : begin pc <= pc + 2; r12 <= 16'd0; end
    // 00000050: cmp
'h00000050 : begin pc <= pc + 2; msp_tmp = (r14 - 16'h0000); sr_n <= msp_tmp[15]; sr_z <= (msp_tmp == 16'd0); sr_c <= ({1'b0, r14} + {1'b0, ~16'h0000} + 1'b1) > 17'h0ffff; sr_v <= (r14[15] != 1'b0) && (r14[15] != msp_tmp[15]);  end
    // 00000052: jz
'h00000052 : begin pc <= pc + 2; if(sr_z) pc <= 'h5A; end
    // 00000054: add
'h00000054 : begin pc <= pc + 2; msp_tmp = (r12 + r13); sr_n <= msp_tmp[15]; sr_z <= (msp_tmp == 16'd0); sr_c <= ({1'b0, r12} + {1'b0, r13} + 1'b0) > 17'h0ffff; sr_v <= (r12[15] == r13[15]) && (r12[15] != msp_tmp[15]); r12 <= msp_tmp;  end
    // 00000056: dec
'h00000056 : begin pc <= pc + 2; msp_tmp = r14 - 1; sr_n <= msp_tmp[15]; sr_z <= (msp_tmp == 16'd0); sr_c <= ($unsigned(r14) > 16'd1); sr_v <= (r14[15] && !msp_tmp[15]); r14 <= msp_tmp;  end
    // 00000058: jmp
'h00000058 : begin pc <= pc + 2; pc <= 'h50; end
    // 0000005A: ret
'h0000005A : begin pc <= pc + 2; if(!valid) begin addr = $signed(r1) + $signed(0); valid <= 1; write <= 0; size <= 2; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; msp_ret = rdata_w; r1 <= r1 + 2; pc <= msp_ret; end end
    // 0000005C: push
'h0000005C : begin pc <= pc + 2; if(!valid) begin r1 <= r1 - 2; addr = $signed(r1) - $signed(2); valid <= 1; write <= 1; size <= 2; wdata <= r4; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; end end
    // 0000005E: push
'h0000005E : begin pc <= pc + 2; if(!valid) begin r1 <= r1 - 2; addr = $signed(r1) - $signed(2); valid <= 1; write <= 1; size <= 2; wdata <= r5; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; end end
    // 00000060: clr
'h00000060 : begin pc <= pc + 2; r4 <= 16'd0; end
    // 00000062: mov
'h00000062 : begin pc <= pc + 2; r5 <= r12; end
    // 00000064: cmp
'h00000064 : begin pc <= pc + 2; msp_tmp = (r5 - 16'h0000); sr_n <= msp_tmp[15]; sr_z <= (msp_tmp == 16'd0); sr_c <= ({1'b0, r5} + {1'b0, ~16'h0000} + 1'b1) > 17'h0ffff; sr_v <= (r5[15] != 1'b0) && (r5[15] != msp_tmp[15]);  end
    // 00000066: jz
'h00000066 : begin pc <= pc + 2; if(sr_z) pc <= 'h6E; end
    // 00000068: add
'h00000068 : begin pc <= pc + 2; msp_tmp = (r4 + r5); sr_n <= msp_tmp[15]; sr_z <= (msp_tmp == 16'd0); sr_c <= ({1'b0, r4} + {1'b0, r5} + 1'b0) > 17'h0ffff; sr_v <= (r4[15] == r5[15]) && (r4[15] != msp_tmp[15]); r4 <= msp_tmp;  end
    // 0000006A: dec
'h0000006A : begin pc <= pc + 2; msp_tmp = r5 - 1; sr_n <= msp_tmp[15]; sr_z <= (msp_tmp == 16'd0); sr_c <= ($unsigned(r5) > 16'd1); sr_v <= (r5[15] && !msp_tmp[15]); r5 <= msp_tmp;  end
    // 0000006C: jmp
'h0000006C : begin pc <= pc + 2; pc <= 'h64; end
    // 0000006E: mov
'h0000006E : begin pc <= pc + 2; r12 <= r4; end
    // 00000070: pop
'h00000070 : begin pc <= pc + 2; if(!valid) begin addr = $signed(r1); valid <= 1; write <= 0; size <= 2; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; r5 <= rdata_w; r1 <= r1 + 2; end end
    // 00000072: pop
'h00000072 : begin pc <= pc + 2; if(!valid) begin addr = $signed(r1); valid <= 1; write <= 0; size <= 2; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; r4 <= rdata_w; r1 <= r1 + 2; end end
    // 00000074: ret
'h00000074 : begin pc <= pc + 2; if(!valid) begin addr = $signed(r1) + $signed(0); valid <= 1; write <= 0; size <= 2; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; msp_ret = rdata_w; r1 <= r1 + 2; pc <= msp_ret; end end
    // 00000076: mov
'h00000076 : begin pc <= pc + 4; r13 <= 16'h007E; end
    // 0000007A: call
'h0000007A : begin pc <= pc + 2; if(!valid) begin r1 <= r1 - 2; addr = $signed(r1) - $signed(2); valid <= 1; write <= 1; size <= 2; wdata <= pc + 2; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; pc <= r13; end end
    // 0000007C: ret
'h0000007C : begin pc <= pc + 2; if(!valid) begin addr = $signed(r1) + $signed(0); valid <= 1; write <= 0; size <= 2; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; msp_ret = rdata_w; r1 <= r1 + 2; pc <= msp_ret; end end
    // 0000007E: mov
'h0000007E : begin pc <= pc + 4; r12 <= 16'h1234; end
    // 00000082: ret
'h00000082 : begin pc <= pc + 2; if(!valid) begin addr = $signed(r1) + $signed(0); valid <= 1; write <= 0; size <= 2; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; msp_ret = rdata_w; r1 <= r1 + 2; pc <= msp_ret; end end
        default : pc <= pc;
      endcase
    end
  end
end
endmodule
