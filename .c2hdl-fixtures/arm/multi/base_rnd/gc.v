module fx (clk, rstb, setb, idle, pc, pc0, addr, size, valid, write, wdata, rdata, ready, r0_init, r1_init, r2_init, r3_init, r4_init, r5_init, r6_init, r7_init, r9_init, r10_init, r13_init, r14_init);
input clk, rstb;
input setb;
output reg idle;
output reg [8:0] pc;
input [8:0] pc0;
output reg [31:0] addr;
output reg [2:0] size;
output reg valid, write;
output reg [31:0] wdata;
input [31:0] rdata;
input ready;
input [31:0] r0_init, r1_init, r2_init, r3_init, r4_init, r5_init, r6_init, r7_init, r9_init, r10_init, r13_init, r14_init;
wire [31:0] rdata_w = rdata;
wire [15:0] rdata_h = rdata;
wire [ 7:0] rdata_b = rdata;
reg [31:0] zero, r0, r1, r2, r3, r4, r5, r6, r7, r9, r10, r13, r14;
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
      pc <= (pc0 > 'hFC) ? 'hFC + 4 : pc0;
      r0 <= r0_init;
      r1 <= r1_init;
      r2 <= r2_init;
      r3 <= r3_init;
      r4 <= r4_init;
      r5 <= r5_init;
      r6 <= r6_init;
      r7 <= r7_init;
      r9 <= r9_init;
      r10 <= r10_init;
      r13 <= r13_init;
      r14 <= r14_init;
      msp_step <= 4'd0;
      idle <= 0;
    end
    else if(!idle) begin
      pc <= (pc > 'hFC) ? 'hFC + 4 : pc + 4;
      if(pc == r14_init) idle <= 1;
      case(pc)
    // 00000000: mov sl, lr
'h00000000 : begin pc <= pc + 4; arm_op2 = r14; arm_shc = sr_c; arm_tmp = arm_op2; r10 <= arm_tmp;  end
    // 00000004: mov r0, #4096
'h00000004 : begin pc <= pc + 4; arm_op2 = 32'h00001000; arm_shc = 1'b0; arm_tmp = arm_op2; r0 <= arm_tmp;  end
    // 00000008: add r1, r0, #32
'h00000008 : begin pc <= pc + 4; arm_op1 = r0; arm_op2 = 32'h00000020; arm_shc = sr_c; arm_wide = {1'b0, arm_op1} + {1'b0, arm_op2}; arm_tmp = arm_wide[31:0]; r1 <= arm_tmp;  end
    // 0000000C: mov r2, #1
'h0000000C : begin pc <= pc + 4; arm_op2 = 32'h00000001; arm_shc = sr_c; arm_tmp = arm_op2; r2 <= arm_tmp;  end
    // 00000010: mov r3, #2
'h00000010 : begin pc <= pc + 4; arm_op2 = 32'h00000002; arm_shc = sr_c; arm_tmp = arm_op2; r3 <= arm_tmp;  end
    // 00000014: mov r4, #3
'h00000014 : begin pc <= pc + 4; arm_op2 = 32'h00000003; arm_shc = sr_c; arm_tmp = arm_op2; r4 <= arm_tmp;  end
    // 00000018: stmia r1!, {r2, r3, r4}
'h00000018 : begin case(msp_step)
  0: begin pc <= pc; if(!valid) begin arm_ea = r1 + 0; arm_wb = r1 + 12; addr = arm_ea; valid <= 1; write <= 1; size <= 2; wdata <= r2; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; msp_step <= 4'd1; pc <= pc; end end
  1: begin pc <= pc; if(!valid) begin addr = arm_ea + 4; valid <= 1; write <= 1; size <= 2; wdata <= r3; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; msp_step <= 4'd2; pc <= pc; end end
  2: begin pc <= pc; if(!valid) begin addr = arm_ea + 8; valid <= 1; write <= 1; size <= 2; wdata <= r4; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; r1 <= arm_wb; msp_step <= 4'd0; pc <= 'h1C; end end
  default: begin pc <= pc; end
 endcase end
    // 0000001C: str r1, [r0]
'h0000001C : begin pc <= pc + 4; if(!valid) begin arm_ea = r0; addr = arm_ea; valid <= 1; write <= 1; size <= 2; wdata <= r1; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; end end
    // 00000020: sub r1, r1, #12
'h00000020 : begin pc <= pc + 4; arm_op1 = r1; arm_op2 = 32'h0000000C; arm_shc = sr_c; arm_wide = {1'b0, arm_op1} - {1'b0, arm_op2}; arm_tmp = arm_wide[31:0]; r1 <= arm_tmp;  end
    // 00000024: ldm r1, {r5, r6, r7}
'h00000024 : begin case(msp_step)
  0: begin pc <= pc; if(!valid) begin arm_ea = r1 + 0; arm_wb = r1 + 12; addr = arm_ea; valid <= 1; write <= 0; size <= 2; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; r5 <= rdata_w; msp_step <= 4'd1; pc <= pc; end end
  1: begin pc <= pc; if(!valid) begin addr = arm_ea + 4; valid <= 1; write <= 0; size <= 2; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; r6 <= rdata_w; msp_step <= 4'd2; pc <= pc; end end
  2: begin pc <= pc; if(!valid) begin addr = arm_ea + 8; valid <= 1; write <= 0; size <= 2; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; r7 <= rdata_w; msp_step <= 4'd0; pc <= 'h28; end end
  default: begin pc <= pc; end
 endcase end
    // 00000028: str r5, [r0, #4]
'h00000028 : begin pc <= pc + 4; if(!valid) begin arm_ea = r0 + 4; addr = arm_ea; valid <= 1; write <= 1; size <= 2; wdata <= r5; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; end end
    // 0000002C: str r6, [r0, #8]
'h0000002C : begin pc <= pc + 4; if(!valid) begin arm_ea = r0 + 8; addr = arm_ea; valid <= 1; write <= 1; size <= 2; wdata <= r6; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; end end
    // 00000030: str r7, [r0, #12]
'h00000030 : begin pc <= pc + 4; if(!valid) begin arm_ea = r0 + 12; addr = arm_ea; valid <= 1; write <= 1; size <= 2; wdata <= r7; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; end end
    // 00000034: add r1, r0, #96
'h00000034 : begin pc <= pc + 4; arm_op1 = r0; arm_op2 = 32'h00000060; arm_shc = sr_c; arm_wide = {1'b0, arm_op1} + {1'b0, arm_op2}; arm_tmp = arm_wide[31:0]; r1 <= arm_tmp;  end
    // 00000038: mov r2, #170
'h00000038 : begin pc <= pc + 4; arm_op2 = 32'h000000AA; arm_shc = sr_c; arm_tmp = arm_op2; r2 <= arm_tmp;  end
    // 0000003C: mov r3, #187
'h0000003C : begin pc <= pc + 4; arm_op2 = 32'h000000BB; arm_shc = sr_c; arm_tmp = arm_op2; r3 <= arm_tmp;  end
    // 00000040: stmdb r1!, {r2, r3}
'h00000040 : begin case(msp_step)
  0: begin pc <= pc; if(!valid) begin arm_ea = r1 - 8; arm_wb = r1 - 8; addr = arm_ea; valid <= 1; write <= 1; size <= 2; wdata <= r2; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; msp_step <= 4'd1; pc <= pc; end end
  1: begin pc <= pc; if(!valid) begin addr = arm_ea + 4; valid <= 1; write <= 1; size <= 2; wdata <= r3; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; r1 <= arm_wb; msp_step <= 4'd0; pc <= 'h44; end end
  default: begin pc <= pc; end
 endcase end
    // 00000044: str r1, [r0, #16]
'h00000044 : begin pc <= pc + 4; if(!valid) begin arm_ea = r0 + 16; addr = arm_ea; valid <= 1; write <= 1; size <= 2; wdata <= r1; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; end end
    // 00000048: ldr r5, [r0, #88]
'h00000048 : begin pc <= pc + 4; if(!valid) begin arm_ea = r0 + 88; addr = arm_ea; valid <= 1; write <= 0; size <= 2; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; r5 <= rdata_w; end end
    // 0000004C: str r5, [r0, #20]
'h0000004C : begin pc <= pc + 4; if(!valid) begin arm_ea = r0 + 20; addr = arm_ea; valid <= 1; write <= 1; size <= 2; wdata <= r5; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; end end
    // 00000050: ldr r5, [r0, #92]
'h00000050 : begin pc <= pc + 4; if(!valid) begin arm_ea = r0 + 92; addr = arm_ea; valid <= 1; write <= 0; size <= 2; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; r5 <= rdata_w; end end
    // 00000054: str r5, [r0, #24]
'h00000054 : begin pc <= pc + 4; if(!valid) begin arm_ea = r0 + 24; addr = arm_ea; valid <= 1; write <= 1; size <= 2; wdata <= r5; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; end end
    // 00000058: add r9, r0, #256
'h00000058 : begin pc <= pc + 4; arm_op1 = r0; arm_op2 = 32'h00000100; arm_shc = 1'b0; arm_wide = {1'b0, arm_op1} + {1'b0, arm_op2}; arm_tmp = arm_wide[31:0]; r9 <= arm_tmp;  end
    // 0000005C: mov sp, r9
'h0000005C : begin pc <= pc + 4; arm_op2 = r9; arm_shc = sr_c; arm_tmp = arm_op2; r13 <= arm_tmp;  end
    // 00000060: mov r2, #85
'h00000060 : begin pc <= pc + 4; arm_op2 = 32'h00000055; arm_shc = sr_c; arm_tmp = arm_op2; r2 <= arm_tmp;  end
    // 00000064: push {r2, lr}
'h00000064 : begin case(msp_step)
  0: begin pc <= pc; if(!valid) begin arm_ea = r13 - 8; arm_wb = r13 - 8; addr = arm_ea; valid <= 1; write <= 1; size <= 2; wdata <= r2; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; msp_step <= 4'd1; pc <= pc; end end
  1: begin pc <= pc; if(!valid) begin addr = arm_ea + 4; valid <= 1; write <= 1; size <= 2; wdata <= r14; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; r13 <= arm_wb; msp_step <= 4'd0; pc <= 'h68; end end
  default: begin pc <= pc; end
 endcase end
    // 00000068: pop {r5, r6}
'h00000068 : begin case(msp_step)
  0: begin pc <= pc; if(!valid) begin arm_ea = r13 + 0; arm_wb = r13 + 8; addr = arm_ea; valid <= 1; write <= 0; size <= 2; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; r5 <= rdata_w; msp_step <= 4'd1; pc <= pc; end end
  1: begin pc <= pc; if(!valid) begin addr = arm_ea + 4; valid <= 1; write <= 0; size <= 2; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; r6 <= rdata_w; r13 <= arm_wb; msp_step <= 4'd0; pc <= 'h6C; end end
  default: begin pc <= pc; end
 endcase end
    // 0000006C: str r5, [r0, #28]
'h0000006C : begin pc <= pc + 4; if(!valid) begin arm_ea = r0 + 28; addr = arm_ea; valid <= 1; write <= 1; size <= 2; wdata <= r5; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; end end
    // 00000070: sub r5, sp, r9
'h00000070 : begin pc <= pc + 4; arm_op1 = r13; arm_op2 = r9; arm_shc = sr_c; arm_wide = {1'b0, arm_op1} - {1'b0, arm_op2}; arm_tmp = arm_wide[31:0]; r5 <= arm_tmp;  end
    // 00000074: str r5, [r0, #32]
'h00000074 : begin pc <= pc + 4; if(!valid) begin arm_ea = r0 + 32; addr = arm_ea; valid <= 1; write <= 1; size <= 2; wdata <= r5; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; end end
    // 00000078: mov r1, #0
'h00000078 : begin pc <= pc + 4; arm_op2 = 32'h00000000; arm_shc = sr_c; arm_tmp = arm_op2; r1 <= arm_tmp;  end
    // 0000007C: mov r2, #3
'h0000007C : begin pc <= pc + 4; arm_op2 = 32'h00000003; arm_shc = sr_c; arm_tmp = arm_op2; r2 <= arm_tmp;  end
    // 00000080: bl 0xb8 <outer>
'h00000080 : begin pc <= pc + 4; pc <= 'hB8; r14 <= pc + 4;  end
    // 00000084: str r1, [r0, #36]
'h00000084 : begin pc <= pc + 4; if(!valid) begin arm_ea = r0 + 36; addr = arm_ea; valid <= 1; write <= 1; size <= 2; wdata <= r1; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; end end
    // 00000088: mov r2, #5
'h00000088 : begin pc <= pc + 4; arm_op2 = 32'h00000005; arm_shc = sr_c; arm_tmp = arm_op2; r2 <= arm_tmp;  end
    // 0000008C: bl 0xd0 <fact>
'h0000008C : begin pc <= pc + 4; pc <= 'hD0; r14 <= pc + 4;  end
    // 00000090: str r2, [r0, #40]
'h00000090 : begin pc <= pc + 4; if(!valid) begin arm_ea = r0 + 40; addr = arm_ea; valid <= 1; write <= 1; size <= 2; wdata <= r2; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; end end
    // 00000094: mov r1, #7
'h00000094 : begin pc <= pc + 4; arm_op2 = 32'h00000007; arm_shc = sr_c; arm_tmp = arm_op2; r1 <= arm_tmp;  end
    // 00000098: bl 0xf8 <via_reg>
'h00000098 : begin pc <= pc + 4; pc <= 'hF8; r14 <= pc + 4;  end
    // 0000009C: str r1, [r0, #44]
'h0000009C : begin pc <= pc + 4; if(!valid) begin arm_ea = r0 + 44; addr = arm_ea; valid <= 1; write <= 1; size <= 2; wdata <= r1; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; end end
    // 000000A0: mov r3, pc
'h000000A0 : begin pc <= pc + 4; arm_op2 = (pc + 8); arm_shc = sr_c; arm_tmp = arm_op2; r3 <= arm_tmp;  end
    // 000000A4: ldr r4, [pc, #84]
'h000000A4 : begin pc <= pc + 4; r4 <= 32'h000000A0;  end
    // 000000A8: sub r3, r3, r4
'h000000A8 : begin pc <= pc + 4; arm_op1 = r3; arm_op2 = r4; arm_shc = sr_c; arm_wide = {1'b0, arm_op1} - {1'b0, arm_op2}; arm_tmp = arm_wide[31:0]; r3 <= arm_tmp;  end
    // 000000AC: str r3, [r0, #48]
'h000000AC : begin pc <= pc + 4; if(!valid) begin arm_ea = r0 + 48; addr = arm_ea; valid <= 1; write <= 1; size <= 2; wdata <= r3; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; end end
    // 000000B0: mov lr, sl
'h000000B0 : begin pc <= pc + 4; arm_op2 = r10; arm_shc = sr_c; arm_tmp = arm_op2; r14 <= arm_tmp;  end
    // 000000B4: bx lr
'h000000B4 : begin pc <= pc + 4; pc <= r14;  end
    // 000000B8: push {lr}
'h000000B8 : begin pc <= pc + 4; if(!valid) begin arm_ea = r13 - 4; arm_wb = r13 - 4; addr = arm_ea; valid <= 1; write <= 1; size <= 2; wdata <= r14; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; r13 <= arm_wb; pc <= 'hBC; end end
    // 000000BC: add r1, r1, #1
'h000000BC : begin pc <= pc + 4; arm_op1 = r1; arm_op2 = 32'h00000001; arm_shc = sr_c; arm_wide = {1'b0, arm_op1} + {1'b0, arm_op2}; arm_tmp = arm_wide[31:0]; r1 <= arm_tmp;  end
    // 000000C0: bl 0xc8 <inner>
'h000000C0 : begin pc <= pc + 4; pc <= 'hC8; r14 <= pc + 4;  end
    // 000000C4: pop {pc}
'h000000C4 : begin pc <= pc + 4; if(!valid) begin arm_ea = r13 + 0; arm_wb = r13 + 4; addr = arm_ea; valid <= 1; write <= 0; size <= 2; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; pc <= rdata_w; r13 <= arm_wb; end end
    // 000000C8: add r1, r1, r2
'h000000C8 : begin pc <= pc + 4; arm_op1 = r1; arm_op2 = r2; arm_shc = sr_c; arm_wide = {1'b0, arm_op1} + {1'b0, arm_op2}; arm_tmp = arm_wide[31:0]; r1 <= arm_tmp;  end
    // 000000CC: bx lr
'h000000CC : begin pc <= pc + 4; pc <= r14;  end
    // 000000D0: cmp r2, #1
'h000000D0 : begin pc <= pc + 4; arm_op1 = r2; arm_op2 = 32'h00000001; arm_shc = sr_c; arm_wide = {1'b0, arm_op1} - {1'b0, arm_op2}; arm_tmp = arm_wide[31:0]; sr_c <= (arm_wide[32] == 1'b0); sr_v <= (arm_op1[31] != arm_op2[31]) && (arm_tmp[31] != arm_op1[31]); sr_n <= arm_tmp[31]; sr_z <= (arm_tmp == 32'd0);  end
    // 000000D4: ble 0xf0 <fact_done>
'h000000D4 : begin pc <= pc + 4; if((sr_z || (sr_n != sr_v))) begin pc <= 'hF0;  end end
    // 000000D8: push {r2, lr}
'h000000D8 : begin case(msp_step)
  0: begin pc <= pc; if(!valid) begin arm_ea = r13 - 8; arm_wb = r13 - 8; addr = arm_ea; valid <= 1; write <= 1; size <= 2; wdata <= r2; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; msp_step <= 4'd1; pc <= pc; end end
  1: begin pc <= pc; if(!valid) begin addr = arm_ea + 4; valid <= 1; write <= 1; size <= 2; wdata <= r14; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; r13 <= arm_wb; msp_step <= 4'd0; pc <= 'hDC; end end
  default: begin pc <= pc; end
 endcase end
    // 000000DC: sub r2, r2, #1
'h000000DC : begin pc <= pc + 4; arm_op1 = r2; arm_op2 = 32'h00000001; arm_shc = sr_c; arm_wide = {1'b0, arm_op1} - {1'b0, arm_op2}; arm_tmp = arm_wide[31:0]; r2 <= arm_tmp;  end
    // 000000E0: bl 0xd0 <fact>
'h000000E0 : begin pc <= pc + 4; pc <= 'hD0; r14 <= pc + 4;  end
    // 000000E4: pop {r3, lr}
'h000000E4 : begin case(msp_step)
  0: begin pc <= pc; if(!valid) begin arm_ea = r13 + 0; arm_wb = r13 + 8; addr = arm_ea; valid <= 1; write <= 0; size <= 2; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; r3 <= rdata_w; msp_step <= 4'd1; pc <= pc; end end
  1: begin pc <= pc; if(!valid) begin addr = arm_ea + 4; valid <= 1; write <= 0; size <= 2; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; r14 <= rdata_w; r13 <= arm_wb; msp_step <= 4'd0; pc <= 'hE8; end end
  default: begin pc <= pc; end
 endcase end
    // 000000E8: mul r2, r3, r2
'h000000E8 : begin pc <= pc + 4; arm_tmp = r3 * r2; r2 <= arm_tmp;  end
    // 000000EC: bx lr
'h000000EC : begin pc <= pc + 4; pc <= r14;  end
    // 000000F0: mov r2, #1
'h000000F0 : begin pc <= pc + 4; arm_op2 = 32'h00000001; arm_shc = sr_c; arm_tmp = arm_op2; r2 <= arm_tmp;  end
    // 000000F4: bx lr
'h000000F4 : begin pc <= pc + 4; pc <= r14;  end
    // 000000F8: add r1, r1, r1
'h000000F8 : begin pc <= pc + 4; arm_op1 = r1; arm_op2 = r1; arm_shc = sr_c; arm_wide = {1'b0, arm_op1} + {1'b0, arm_op2}; arm_tmp = arm_wide[31:0]; r1 <= arm_tmp;  end
    // 000000FC: bx lr
'h000000FC : begin pc <= pc + 4; pc <= r14;  end
        default : pc <= pc;
      endcase
    end
  end
end
endmodule
