module fx (clk, rstb, setb, idle, pc, pc0, addr, size, valid, write, wdata, rdata, ready, r0_init, r1_init, r2_init, r3_init, r4_init, r5_init, r6_init, r7_init, r14_init);
input clk, rstb;
input setb;
output reg idle;
output reg [7:0] pc;
input [7:0] pc0;
output reg [31:0] addr;
output reg [2:0] size;
output reg valid, write;
output reg [31:0] wdata;
input [31:0] rdata;
input ready;
input [31:0] r0_init, r1_init, r2_init, r3_init, r4_init, r5_init, r6_init, r7_init, r14_init;
wire [31:0] rdata_w = rdata;
wire [15:0] rdata_h = rdata;
wire [ 7:0] rdata_b = rdata;
reg [31:0] zero, r0, r1, r2, r3, r4, r5, r6, r7, r14;
reg sr_n, sr_z, sr_c, sr_v;
reg [3:0] msp_step;
reg [31:0] arm_tmp, arm_op2, arm_op1, arm_ea, arm_wb;
reg [32:0] arm_wide;
reg arm_shc;
function [32:0] arm_shift_fn;
  input [31:0] value;
  input [2:0] kind;
  input [7:0] amt;
  input carry_in;
  reg [31:0] r;
  reg c;
  integer n;
  begin
    r = value; c = carry_in; n = 0;
    if (kind == 3'd0) begin
      if (amt == 0) begin r = value; c = carry_in; end
      else if (amt < 32) begin r = value << amt; c = (value >> (32 - amt)) & 1; end
      else if (amt == 32) begin r = 0; c = value[0]; end
      else begin r = 0; c = 0; end
    end else if (kind == 3'd1) begin
      if (amt == 0) begin r = value; c = carry_in; end
      else if (amt < 32) begin r = value >> amt; c = (value >> (amt - 1)) & 1; end
      else if (amt == 32) begin r = 0; c = value[31]; end
      else begin r = 0; c = 0; end
    end else if (kind == 3'd2) begin
      if (amt == 0) begin r = value; c = carry_in; end
      else if (amt < 32) begin r = $signed(value) >>> amt; c = (value >> (amt - 1)) & 1; end
      else begin r = {32{value[31]}}; c = value[31]; end
    end else if (kind == 3'd3) begin
      if (amt == 0) begin r = value; c = carry_in; end
      else begin n = amt & 31;
        if (n == 0) begin r = value; c = value[31]; end
        else begin r = (value >> n) | (value << (32 - n)); c = value[n-1]; end
      end
    end else begin
      r = {carry_in, value[31:1]}; c = value[0];
    end
    arm_shift_fn = {c, r};
  end
endfunction
always@(negedge rstb or posedge clk) begin
  if(!rstb) begin
    zero <= 32'd0;
    sr_n <= 1'b0; sr_z <= 1'b0; sr_c <= 1'b0; sr_v <= 1'b0;
    msp_step <= 4'd0;
    idle <= 1;
    valid <= 0;
    write <= 0;
    size <= 0;
    addr = 0;
  end
  else begin
    zero <= 32'd0;
    if(!setb) begin
      pc <= (pc0 > 'hE0) ? 'hE0 + 4 : pc0;
      r0 <= r0_init;
      r1 <= r1_init;
      r2 <= r2_init;
      r3 <= r3_init;
      r4 <= r4_init;
      r5 <= r5_init;
      r6 <= r6_init;
      r7 <= r7_init;
      r14 <= r14_init;
      msp_step <= 4'd0;
      idle <= 0;
    end
    else if(!idle) begin
      pc <= (pc > 'hE0) ? 'hE0 + 4 : pc + 4;
      if(pc == r14_init) idle <= 1;
      case(pc)
    // 00000000: mov r0, #4096
'h00000000 : begin pc <= pc + 4; arm_op2 = 32'h00001000; arm_shc = 1'b0; arm_tmp = arm_op2; r0 <= arm_tmp;  end
    // 00000004: mov r1, #12
'h00000004 : begin pc <= pc + 4; arm_op2 = 32'h0000000C; arm_shc = sr_c; arm_tmp = arm_op2; r1 <= arm_tmp;  end
    // 00000008: add r2, r1, #5
'h00000008 : begin pc <= pc + 4; arm_op1 = r1; arm_op2 = 32'h00000005; arm_shc = sr_c; arm_wide = {1'b0, arm_op1} + {1'b0, arm_op2}; arm_tmp = arm_wide[31:0]; r2 <= arm_tmp;  end
    // 0000000C: str r2, [r0]
'h0000000C : begin pc <= pc + 4; if(!valid) begin arm_ea = r0; addr = arm_ea; valid <= 1; write <= 1; size <= 2; wdata <= r2; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; end end
    // 00000010: sub r2, r1, #5
'h00000010 : begin pc <= pc + 4; arm_op1 = r1; arm_op2 = 32'h00000005; arm_shc = sr_c; arm_wide = {1'b0, arm_op1} - {1'b0, arm_op2}; arm_tmp = arm_wide[31:0]; r2 <= arm_tmp;  end
    // 00000014: str r2, [r0, #4]
'h00000014 : begin pc <= pc + 4; if(!valid) begin arm_ea = r0 + 4; addr = arm_ea; valid <= 1; write <= 1; size <= 2; wdata <= r2; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; end end
    // 00000018: bic r2, r1, #4
'h00000018 : begin pc <= pc + 4; arm_op1 = r1; arm_op2 = 32'h00000004; arm_shc = sr_c; arm_tmp = arm_op1 & ~arm_op2; r2 <= arm_tmp;  end
    // 0000001C: str r2, [r0, #8]
'h0000001C : begin pc <= pc + 4; if(!valid) begin arm_ea = r0 + 8; addr = arm_ea; valid <= 1; write <= 1; size <= 2; wdata <= r2; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; end end
    // 00000020: orr r2, r1, #3
'h00000020 : begin pc <= pc + 4; arm_op1 = r1; arm_op2 = 32'h00000003; arm_shc = sr_c; arm_tmp = arm_op1 | arm_op2; r2 <= arm_tmp;  end
    // 00000024: str r2, [r0, #12]
'h00000024 : begin pc <= pc + 4; if(!valid) begin arm_ea = r0 + 12; addr = arm_ea; valid <= 1; write <= 1; size <= 2; wdata <= r2; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; end end
    // 00000028: mov r3, #1
'h00000028 : begin pc <= pc + 4; arm_op2 = 32'h00000001; arm_shc = sr_c; arm_tmp = arm_op2; r3 <= arm_tmp;  end
    // 0000002C: lsl r2, r1, r3
'h0000002C : begin pc <= pc + 4; {arm_shc, arm_op2} = arm_shift_fn(r1, 3'd0, r3[7:0], sr_c); arm_tmp = arm_op2; r2 <= arm_tmp;  end
    // 00000030: str r2, [r0, #16]
'h00000030 : begin pc <= pc + 4; if(!valid) begin arm_ea = r0 + 16; addr = arm_ea; valid <= 1; write <= 1; size <= 2; wdata <= r2; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; end end
    // 00000034: mov r3, #65536
'h00000034 : begin pc <= pc + 4; arm_op2 = 32'h00010000; arm_shc = 1'b0; arm_tmp = arm_op2; r3 <= arm_tmp;  end
    // 00000038: lsl r3, r3, #4
'h00000038 : begin pc <= pc + 4; {arm_shc, arm_op2} = arm_shift_fn(r3, 3'd0, 8'd4, sr_c); arm_tmp = arm_op2; r3 <= arm_tmp;  end
    // 0000003C: str r3, [r0, #20]
'h0000003C : begin pc <= pc + 4; if(!valid) begin arm_ea = r0 + 20; addr = arm_ea; valid <= 1; write <= 1; size <= 2; wdata <= r3; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; end end
    // 00000040: mvn r2, r1
'h00000040 : begin pc <= pc + 4; arm_op2 = r1; arm_shc = sr_c; arm_tmp = ~arm_op2; r2 <= arm_tmp;  end
    // 00000044: str r2, [r0, #24]
'h00000044 : begin pc <= pc + 4; if(!valid) begin arm_ea = r0 + 24; addr = arm_ea; valid <= 1; write <= 1; size <= 2; wdata <= r2; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; end end
    // 00000048: rsb r2, r1, #30
'h00000048 : begin pc <= pc + 4; arm_op1 = r1; arm_op2 = 32'h0000001E; arm_shc = sr_c; arm_wide = {1'b0, arm_op2} - {1'b0, arm_op1}; arm_tmp = arm_wide[31:0]; r2 <= arm_tmp;  end
    // 0000004C: str r2, [r0, #28]
'h0000004C : begin pc <= pc + 4; if(!valid) begin arm_ea = r0 + 28; addr = arm_ea; valid <= 1; write <= 1; size <= 2; wdata <= r2; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; end end
    // 00000050: mov r4, #7
'h00000050 : begin pc <= pc + 4; arm_op2 = 32'h00000007; arm_shc = sr_c; arm_tmp = arm_op2; r4 <= arm_tmp;  end
    // 00000054: mul r2, r1, r4
'h00000054 : begin pc <= pc + 4; arm_tmp = r1 * r4; r2 <= arm_tmp;  end
    // 00000058: str r2, [r0, #32]
'h00000058 : begin pc <= pc + 4; if(!valid) begin arm_ea = r0 + 32; addr = arm_ea; valid <= 1; write <= 1; size <= 2; wdata <= r2; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; end end
    // 0000005C: mla r2, r1, r4, r2
'h0000005C : begin pc <= pc + 4; arm_tmp = r1 * r4 + r2; r2 <= arm_tmp;  end
    // 00000060: str r2, [r0, #36]
'h00000060 : begin pc <= pc + 4; if(!valid) begin arm_ea = r0 + 36; addr = arm_ea; valid <= 1; write <= 1; size <= 2; wdata <= r2; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; end end
    // 00000064: mvn r5, #0
'h00000064 : begin pc <= pc + 4; arm_op2 = 32'h00000000; arm_shc = sr_c; arm_tmp = ~arm_op2; r5 <= arm_tmp;  end
    // 00000068: adds r6, r5, #1
'h00000068 : begin pc <= pc + 4; arm_op1 = r5; arm_op2 = 32'h00000001; arm_shc = sr_c; arm_wide = {1'b0, arm_op1} + {1'b0, arm_op2}; arm_tmp = arm_wide[31:0]; sr_c <= arm_wide[32]; sr_v <= (arm_op1[31] == arm_op2[31]) && (arm_tmp[31] != arm_op1[31]); r6 <= arm_tmp; sr_n <= arm_tmp[31]; sr_z <= (arm_tmp == 32'd0);  end
    // 0000006C: str r6, [r0, #40]
'h0000006C : begin pc <= pc + 4; if(!valid) begin arm_ea = r0 + 40; addr = arm_ea; valid <= 1; write <= 1; size <= 2; wdata <= r6; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; end end
    // 00000070: adc r7, r6, #0
'h00000070 : begin pc <= pc + 4; arm_op1 = r6; arm_op2 = 32'h00000000; arm_shc = sr_c; arm_wide = {1'b0, arm_op1} + {1'b0, arm_op2} + {32'd0, sr_c}; arm_tmp = arm_wide[31:0]; r7 <= arm_tmp;  end
    // 00000074: str r7, [r0, #44]
'h00000074 : begin pc <= pc + 4; if(!valid) begin arm_ea = r0 + 44; addr = arm_ea; valid <= 1; write <= 1; size <= 2; wdata <= r7; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; end end
    // 00000078: mov r5, #240
'h00000078 : begin pc <= pc + 4; arm_op2 = 32'h000000F0; arm_shc = sr_c; arm_tmp = arm_op2; r5 <= arm_tmp;  end
    // 0000007C: eor r2, r5, #15
'h0000007C : begin pc <= pc + 4; arm_op1 = r5; arm_op2 = 32'h0000000F; arm_shc = sr_c; arm_tmp = arm_op1 ^ arm_op2; r2 <= arm_tmp;  end
    // 00000080: str r2, [r0, #48]
'h00000080 : begin pc <= pc + 4; if(!valid) begin arm_ea = r0 + 48; addr = arm_ea; valid <= 1; write <= 1; size <= 2; wdata <= r2; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; end end
    // 00000084: mvn r5, #255
'h00000084 : begin pc <= pc + 4; arm_op2 = 32'h000000FF; arm_shc = sr_c; arm_tmp = ~arm_op2; r5 <= arm_tmp;  end
    // 00000088: asr r2, r5, #4
'h00000088 : begin pc <= pc + 4; {arm_shc, arm_op2} = arm_shift_fn(r5, 3'd2, 8'd4, sr_c); arm_tmp = arm_op2; r2 <= arm_tmp;  end
    // 0000008C: str r2, [r0, #52]
'h0000008C : begin pc <= pc + 4; if(!valid) begin arm_ea = r0 + 52; addr = arm_ea; valid <= 1; write <= 1; size <= 2; wdata <= r2; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; end end
    // 00000090: mvn r5, #255
'h00000090 : begin pc <= pc + 4; arm_op2 = 32'h000000FF; arm_shc = sr_c; arm_tmp = ~arm_op2; r5 <= arm_tmp;  end
    // 00000094: lsr r2, r5, #4
'h00000094 : begin pc <= pc + 4; {arm_shc, arm_op2} = arm_shift_fn(r5, 3'd1, 8'd4, sr_c); arm_tmp = arm_op2; r2 <= arm_tmp;  end
    // 00000098: str r2, [r0, #56]
'h00000098 : begin pc <= pc + 4; if(!valid) begin arm_ea = r0 + 56; addr = arm_ea; valid <= 1; write <= 1; size <= 2; wdata <= r2; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; end end
    // 0000009C: mov r1, #0
'h0000009C : begin pc <= pc + 4; arm_op2 = 32'h00000000; arm_shc = sr_c; arm_tmp = arm_op2; r1 <= arm_tmp;  end
    // 000000A0: tst r5, #15
'h000000A0 : begin pc <= pc + 4; arm_op1 = r5; arm_op2 = 32'h0000000F; arm_shc = sr_c; arm_tmp = arm_op1 & arm_op2; sr_n <= arm_tmp[31]; sr_z <= (arm_tmp == 32'd0); sr_c <= arm_shc;  end
    // 000000A4: beq 0xac <_start+0xac>
'h000000A4 : begin pc <= pc + 4; if(sr_z) begin pc <= 'hAC;  end end
    // 000000A8: b 0xd4 <fail>
'h000000A8 : begin pc <= pc + 4; pc <= 'hD4;  end
    // 000000AC: mov r5, #16
'h000000AC : begin pc <= pc + 4; arm_op2 = 32'h00000010; arm_shc = sr_c; arm_tmp = arm_op2; r5 <= arm_tmp;  end
    // 000000B0: teq r5, #16
'h000000B0 : begin pc <= pc + 4; arm_op1 = r5; arm_op2 = 32'h00000010; arm_shc = sr_c; arm_tmp = arm_op1 ^ arm_op2; sr_n <= arm_tmp[31]; sr_z <= (arm_tmp == 32'd0); sr_c <= arm_shc;  end
    // 000000B4: beq 0xbc <_start+0xbc>
'h000000B4 : begin pc <= pc + 4; if(sr_z) begin pc <= 'hBC;  end end
    // 000000B8: b 0xd4 <fail>
'h000000B8 : begin pc <= pc + 4; pc <= 'hD4;  end
    // 000000BC: mov r5, #5
'h000000BC : begin pc <= pc + 4; arm_op2 = 32'h00000005; arm_shc = sr_c; arm_tmp = arm_op2; r5 <= arm_tmp;  end
    // 000000C0: cmn r5, #1
'h000000C0 : begin pc <= pc + 4; arm_op1 = r5; arm_op2 = 32'h00000001; arm_shc = sr_c; arm_wide = {1'b0, arm_op1} + {1'b0, arm_op2}; arm_tmp = arm_wide[31:0]; sr_c <= arm_wide[32]; sr_v <= (arm_op1[31] == arm_op2[31]) && (arm_tmp[31] != arm_op1[31]); sr_n <= arm_tmp[31]; sr_z <= (arm_tmp == 32'd0);  end
    // 000000C4: bmi 0xd4 <fail>
'h000000C4 : begin pc <= pc + 4; if(sr_n) begin pc <= 'hD4;  end end
    // 000000C8: mov r5, #8
'h000000C8 : begin pc <= pc + 4; arm_op2 = 32'h00000008; arm_shc = sr_c; arm_tmp = arm_op2; r5 <= arm_tmp;  end
    // 000000CC: str r5, [r0, #60]
'h000000CC : begin pc <= pc + 4; if(!valid) begin arm_ea = r0 + 60; addr = arm_ea; valid <= 1; write <= 1; size <= 2; wdata <= r5; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; end end
    // 000000D0: bx lr
'h000000D0 : begin pc <= pc + 4; pc <= r14;  end
    // 000000D4: mov r5, #56832
'h000000D4 : begin pc <= pc + 4; arm_op2 = 32'h0000DE00; arm_shc = 1'b0; arm_tmp = arm_op2; r5 <= arm_tmp;  end
    // 000000D8: orr r5, r5, #173
'h000000D8 : begin pc <= pc + 4; arm_op1 = r5; arm_op2 = 32'h000000AD; arm_shc = sr_c; arm_tmp = arm_op1 | arm_op2; r5 <= arm_tmp;  end
    // 000000DC: str r5, [r0, #60]
'h000000DC : begin pc <= pc + 4; if(!valid) begin arm_ea = r0 + 60; addr = arm_ea; valid <= 1; write <= 1; size <= 2; wdata <= r5; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; end end
    // 000000E0: bx lr
'h000000E0 : begin pc <= pc + 4; pc <= r14;  end
        default : pc <= pc;
      endcase
    end
  end
end
endmodule
