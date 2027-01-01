module fx (clk, rstb, setb, idle, pc, pc0, addr, size, valid, write, wdata, rdata, ready, r0_init, r4_init, r5_init, r6_init, r7_init, r8_init, r9_init, r10_init, r11_init, r13_init, r14_init, r15_init, msp_tmp_init, msp_ld_init, msp_entry_init);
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
input [15:0] r0_init, r4_init, r5_init, r6_init, r7_init, r8_init, r9_init, r10_init, r11_init, r13_init, r14_init, r15_init, msp_tmp_init, msp_ld_init, msp_entry_init;
wire [31:0] rdata_w = rdata;
wire [15:0] rdata_h = rdata;
wire [ 7:0] rdata_b = rdata;
reg [15:0] zero, r0, r4, r5, r6, r7, r8, r9, r10, r11, r13, r14, r15, msp_tmp, msp_ld, msp_entry;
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
      pc <= (pc0 > 'h6E) ? 'h6E + 2 : pc0;
      r0 <= r0_init;
      r4 <= r4_init;
      r5 <= r5_init;
      r6 <= r6_init;
      r7 <= r7_init;
      r8 <= r8_init;
      r9 <= r9_init;
      r10 <= r10_init;
      r11 <= r11_init;
      r13 <= r13_init;
      r14 <= r14_init;
      r15 <= r15_init;
      msp_tmp <= msp_tmp_init;
      msp_ld <= msp_ld_init;
      msp_entry <= msp_entry_init;
      msp_step <= 4'd0;
      idle <= 0;
    end
    else if(!idle) begin
      pc <= (pc > 'h6E) ? 'h6E + 2 : pc + 2;
      if(pc == msp_entry_init) idle <= 1;
      case(pc)
    // 00000000: mov
'h00000000 : begin pc <= pc + 4; r5 <= 16'h1010; end
    // 00000004: mov
'h00000004 : begin pc <= pc + 6; if(!valid) begin addr = $signed(0) + $signed(r5); valid <= 1; write <= 1; size <= 2; wdata <= 16'h1234; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; end end
    // 0000000A: mov.b
'h0000000A : begin pc <= pc + 6; if(!valid) begin addr = $signed(2) + $signed(r5); valid <= 1; write <= 1; size <= 1; wdata <= 16'h00AB; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; end end
    // 00000010: mov.b
'h00000010 : begin pc <= pc + 6; if(!valid) begin addr = $signed(3) + $signed(r5); valid <= 1; write <= 1; size <= 1; wdata <= 16'h00CD; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; end end
    // 00000016: mov
'h00000016 : begin pc <= pc + 2; if(!valid) begin addr = $signed(0) + $signed(r5); valid <= 1; write <= 0; size <= 2; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; r6 <= rdata_w; end end
    // 00000018: mov
'h00000018 : begin pc <= pc + 4; if(!valid) begin addr = $signed(2) + $signed(r5); valid <= 1; write <= 0; size <= 2; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; r7 <= rdata_w; end end
    // 0000001C: mov
'h0000001C : begin pc <= pc + 2; r8 <= 16'hFFFF; end
    // 0000001E: inc
'h0000001E : begin pc <= pc + 2; msp_tmp = r8 + 1; sr_n <= msp_tmp[15]; sr_z <= (msp_tmp == 16'd0); sr_c <= 1'b1; sr_v <= (!r8[15] && msp_tmp[15]); r8 <= msp_tmp;  end
    // 00000020: mov
'h00000020 : begin pc <= pc + 4; r9 <= 16'h7FFF; end
    // 00000024: inc
'h00000024 : begin pc <= pc + 2; msp_tmp = r9 + 1; sr_n <= msp_tmp[15]; sr_z <= (msp_tmp == 16'd0); sr_c <= 1'b1; sr_v <= (!r9[15] && msp_tmp[15]); r9 <= msp_tmp;  end
    // 00000026: mov.b
'h00000026 : begin pc <= pc + 4; if(!valid) begin addr = $signed(3) + $signed(r5); valid <= 1; write <= 0; size <= 1; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; r10 <= {8'd0, rdata_b}; end end
    // 0000002A: sxt
'h0000002A : begin pc <= pc + 2; r10 <= {{8{r10[7]}},r10[7:0]}; end
    // 0000002C: mov
'h0000002C : begin pc <= pc + 4; if(!valid) begin addr = $signed(4112) + $signed(0); valid <= 1; write <= 0; size <= 2; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; r11 <= rdata_w; end end
    // 00000030: mov
'h00000030 : begin pc <= pc + 4; r13 <= 16'h1012; end
    // 00000034: mov
'h00000034 : begin pc <= pc + 2; if(!valid) begin addr = $signed(0) + $signed(r13); valid <= 1; write <= 0; size <= 2; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; r14 <= rdata_w; end end
    // 00000036: mov
'h00000036 : begin pc <= pc + 4; r15 <= 16'h1010; end
    // 0000003A: mov
'h0000003A : begin pc <= pc + 2; if(!valid) begin addr = $signed(0) + $signed(r15); valid <= 1; write <= 0; size <= 2; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; r4 <= rdata_w; end if(ready) begin r15 <= r15 + 2; end end
    // 0000003C: mov
'h0000003C : begin pc <= pc + 4; r5 <= 16'h1020; end
    // 00000040: mov
'h00000040 : begin pc <= pc + 4; if(!valid) begin addr = $signed(0) + $signed(r5); valid <= 1; write <= 1; size <= 2; wdata <= r6; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; end end
    // 00000044: mov
'h00000044 : begin pc <= pc + 4; if(!valid) begin addr = $signed(2) + $signed(r5); valid <= 1; write <= 1; size <= 2; wdata <= r7; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; end end
    // 00000048: mov
'h00000048 : begin pc <= pc + 4; if(!valid) begin addr = $signed(4) + $signed(r5); valid <= 1; write <= 1; size <= 2; wdata <= r8; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; end end
    // 0000004C: mov
'h0000004C : begin pc <= pc + 4; if(!valid) begin addr = $signed(6) + $signed(r5); valid <= 1; write <= 1; size <= 2; wdata <= r9; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; end end
    // 00000050: mov
'h00000050 : begin pc <= pc + 4; if(!valid) begin addr = $signed(8) + $signed(r5); valid <= 1; write <= 1; size <= 2; wdata <= r10; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; end end
    // 00000054: mov
'h00000054 : begin pc <= pc + 4; if(!valid) begin addr = $signed(10) + $signed(r5); valid <= 1; write <= 1; size <= 2; wdata <= r11; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; end end
    // 00000058: mov
'h00000058 : begin pc <= pc + 4; if(!valid) begin addr = $signed(12) + $signed(r5); valid <= 1; write <= 1; size <= 2; wdata <= r14; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; end end
    // 0000005C: mov
'h0000005C : begin pc <= pc + 4; if(!valid) begin addr = $signed(14) + $signed(r5); valid <= 1; write <= 1; size <= 2; wdata <= r4; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; end end
    // 00000060: mov
'h00000060 : begin pc <= pc + 4; if(!valid) begin addr = $signed(16) + $signed(r5); valid <= 1; write <= 1; size <= 2; wdata <= r15; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; end end
    // 00000064: mov
'h00000064 : begin pc <= pc + 4; r15 <= 16'h1010; end
    // 00000068: mov.b
'h00000068 : begin pc <= pc + 2; if(!valid) begin addr = $signed(0) + $signed(r15); valid <= 1; write <= 0; size <= 1; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; r4 <= {8'd0, rdata_b}; end if(ready) begin r15 <= r15 + 1; end end
    // 0000006A: mov
'h0000006A : begin pc <= pc + 4; if(!valid) begin addr = $signed(18) + $signed(r5); valid <= 1; write <= 1; size <= 2; wdata <= r4; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; end end
    // 0000006E: mov
'h0000006E : begin pc <= pc + 2; if(!valid) begin addr = $signed(20) + $signed(r5); valid <= 1; write <= 1; size <= 2; wdata <= r15; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; end end
        default : pc <= pc;
      endcase
    end
  end
end
endmodule
