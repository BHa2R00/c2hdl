module fx (clk, rstb, setb, idle, pc, pc0, addr, size, valid, write, wdata, rdata, ready, r0_init, r1_init, r2_init, r3_init, r4_init, r5_init, r14_init);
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
input [31:0] r0_init, r1_init, r2_init, r3_init, r4_init, r5_init, r14_init;
wire [31:0] rdata_w = rdata;
wire [15:0] rdata_h = rdata;
wire [ 7:0] rdata_b = rdata;
reg [31:0] zero, r0, r1, r2, r3, r4, r5, r14;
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
      pc <= (pc0 > 'hD0) ? 'hD0 + 4 : pc0;
      r0 <= r0_init;
      r1 <= r1_init;
      r2 <= r2_init;
      r3 <= r3_init;
      r4 <= r4_init;
      r5 <= r5_init;
      r14 <= r14_init;
      msp_step <= 4'd0;
      idle <= 0;
    end
    else if(!idle) begin
      pc <= (pc > 'hD0) ? 'hD0 + 4 : pc + 4;
      if(pc == r14_init) idle <= 1;
      case(pc)
    // 00000000: mov r0, #4096
'h00000000 : begin pc <= pc + 4; arm_op2 = 32'h00001000; arm_shc = 1'b0; arm_tmp = arm_op2; r0 <= arm_tmp;  end
    // 00000004: ldr r1, [pc, #200]
'h00000004 : begin pc <= pc + 4; r1 <= 32'h12345678;  end
    // 00000008: str r1, [r0]
'h00000008 : begin pc <= pc + 4; if(!valid) begin arm_ea = r0; addr = arm_ea; valid <= 1; write <= 1; size <= 2; wdata <= r1; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; end end
    // 0000000C: ldr r1, [pc, #196]
'h0000000C : begin pc <= pc + 4; r1 <= 32'h0000ABCD;  end
    // 00000010: str r1, [r0, #4]
'h00000010 : begin pc <= pc + 4; if(!valid) begin arm_ea = r0 + 4; addr = arm_ea; valid <= 1; write <= 1; size <= 2; wdata <= r1; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; end end
    // 00000014: ldr r1, [pc, #192]
'h00000014 : begin pc <= pc + 4; r1 <= 32'h0000FF80;  end
    // 00000018: str r1, [r0, #8]
'h00000018 : begin pc <= pc + 4; if(!valid) begin arm_ea = r0 + 8; addr = arm_ea; valid <= 1; write <= 1; size <= 2; wdata <= r1; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; end end
    // 0000001C: ldrb r2, [r0]
'h0000001C : begin pc <= pc + 4; if(!valid) begin arm_ea = r0; addr = arm_ea; valid <= 1; write <= 0; size <= 0; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; r2 <= {24'b0, rdata_b}; end end
    // 00000020: str r2, [r0, #16]
'h00000020 : begin pc <= pc + 4; if(!valid) begin arm_ea = r0 + 16; addr = arm_ea; valid <= 1; write <= 1; size <= 2; wdata <= r2; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; end end
    // 00000024: ldrb r2, [r0, #1]
'h00000024 : begin pc <= pc + 4; if(!valid) begin arm_ea = r0 + 1; addr = arm_ea; valid <= 1; write <= 0; size <= 0; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; r2 <= {24'b0, rdata_b}; end end
    // 00000028: str r2, [r0, #20]
'h00000028 : begin pc <= pc + 4; if(!valid) begin arm_ea = r0 + 20; addr = arm_ea; valid <= 1; write <= 1; size <= 2; wdata <= r2; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; end end
    // 0000002C: ldrsb r2, [r0, #4]
'h0000002C : begin pc <= pc + 4; if(!valid) begin arm_ea = r0 + 4; addr = arm_ea; valid <= 1; write <= 0; size <= 0; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; r2 <= {{24{rdata_b[7]}}, rdata_b}; end end
    // 00000030: str r2, [r0, #24]
'h00000030 : begin pc <= pc + 4; if(!valid) begin arm_ea = r0 + 24; addr = arm_ea; valid <= 1; write <= 1; size <= 2; wdata <= r2; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; end end
    // 00000034: ldrsb r2, [r0, #5]
'h00000034 : begin pc <= pc + 4; if(!valid) begin arm_ea = r0 + 5; addr = arm_ea; valid <= 1; write <= 0; size <= 0; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; r2 <= {{24{rdata_b[7]}}, rdata_b}; end end
    // 00000038: str r2, [r0, #28]
'h00000038 : begin pc <= pc + 4; if(!valid) begin arm_ea = r0 + 28; addr = arm_ea; valid <= 1; write <= 1; size <= 2; wdata <= r2; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; end end
    // 0000003C: ldrsb r2, [r0, #8]
'h0000003C : begin pc <= pc + 4; if(!valid) begin arm_ea = r0 + 8; addr = arm_ea; valid <= 1; write <= 0; size <= 0; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; r2 <= {{24{rdata_b[7]}}, rdata_b}; end end
    // 00000040: str r2, [r0, #32]
'h00000040 : begin pc <= pc + 4; if(!valid) begin arm_ea = r0 + 32; addr = arm_ea; valid <= 1; write <= 1; size <= 2; wdata <= r2; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; end end
    // 00000044: ldrsb r2, [r0, #9]
'h00000044 : begin pc <= pc + 4; if(!valid) begin arm_ea = r0 + 9; addr = arm_ea; valid <= 1; write <= 0; size <= 0; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; r2 <= {{24{rdata_b[7]}}, rdata_b}; end end
    // 00000048: str r2, [r0, #36]
'h00000048 : begin pc <= pc + 4; if(!valid) begin arm_ea = r0 + 36; addr = arm_ea; valid <= 1; write <= 1; size <= 2; wdata <= r2; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; end end
    // 0000004C: ldrh r2, [r0, #4]
'h0000004C : begin pc <= pc + 4; if(!valid) begin arm_ea = r0 + 4; addr = arm_ea; valid <= 1; write <= 0; size <= 1; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; r2 <= {16'b0, rdata_h}; end end
    // 00000050: str r2, [r0, #40]
'h00000050 : begin pc <= pc + 4; if(!valid) begin arm_ea = r0 + 40; addr = arm_ea; valid <= 1; write <= 1; size <= 2; wdata <= r2; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; end end
    // 00000054: ldrsh r2, [r0, #4]
'h00000054 : begin pc <= pc + 4; if(!valid) begin arm_ea = r0 + 4; addr = arm_ea; valid <= 1; write <= 0; size <= 1; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; r2 <= {{16{rdata_h[15]}}, rdata_h}; end end
    // 00000058: str r2, [r0, #44]
'h00000058 : begin pc <= pc + 4; if(!valid) begin arm_ea = r0 + 44; addr = arm_ea; valid <= 1; write <= 1; size <= 2; wdata <= r2; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; end end
    // 0000005C: ldrsh r2, [r0, #8]
'h0000005C : begin pc <= pc + 4; if(!valid) begin arm_ea = r0 + 8; addr = arm_ea; valid <= 1; write <= 0; size <= 1; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; r2 <= {{16{rdata_h[15]}}, rdata_h}; end end
    // 00000060: str r2, [r0, #48]
'h00000060 : begin pc <= pc + 4; if(!valid) begin arm_ea = r0 + 48; addr = arm_ea; valid <= 1; write <= 1; size <= 2; wdata <= r2; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; end end
    // 00000064: mov r3, #170
'h00000064 : begin pc <= pc + 4; arm_op2 = 32'h000000AA; arm_shc = sr_c; arm_tmp = arm_op2; r3 <= arm_tmp;  end
    // 00000068: strb r3, [r0]
'h00000068 : begin pc <= pc + 4; if(!valid) begin arm_ea = r0; addr = arm_ea; valid <= 1; write <= 1; size <= 0; wdata <= r3; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; end end
    // 0000006C: mov r3, #187
'h0000006C : begin pc <= pc + 4; arm_op2 = 32'h000000BB; arm_shc = sr_c; arm_tmp = arm_op2; r3 <= arm_tmp;  end
    // 00000070: strh r3, [r0, #2]
'h00000070 : begin pc <= pc + 4; if(!valid) begin arm_ea = r0 + 2; addr = arm_ea; valid <= 1; write <= 1; size <= 1; wdata <= r3; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; end end
    // 00000074: ldr r2, [r0]
'h00000074 : begin pc <= pc + 4; if(!valid) begin arm_ea = r0; addr = arm_ea; valid <= 1; write <= 0; size <= 2; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; r2 <= rdata_w; end end
    // 00000078: str r2, [r0, #52]
'h00000078 : begin pc <= pc + 4; if(!valid) begin arm_ea = r0 + 52; addr = arm_ea; valid <= 1; write <= 1; size <= 2; wdata <= r2; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; end end
    // 0000007C: add r4, r0, #0
'h0000007C : begin pc <= pc + 4; arm_op1 = r0; arm_op2 = 32'h00000000; arm_shc = sr_c; arm_wide = {1'b0, arm_op1} + {1'b0, arm_op2}; arm_tmp = arm_wide[31:0]; r4 <= arm_tmp;  end
    // 00000080: ldr r2, [r4, #8]!
'h00000080 : begin pc <= pc + 4; if(!valid) begin arm_ea = r4 + 8; addr = arm_ea; valid <= 1; write <= 0; size <= 2; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; r2 <= rdata_w; r4 <= arm_ea; end end
    // 00000084: str r2, [r0, #56]
'h00000084 : begin pc <= pc + 4; if(!valid) begin arm_ea = r0 + 56; addr = arm_ea; valid <= 1; write <= 1; size <= 2; wdata <= r2; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; end end
    // 00000088: str r4, [r0, #60]
'h00000088 : begin pc <= pc + 4; if(!valid) begin arm_ea = r0 + 60; addr = arm_ea; valid <= 1; write <= 1; size <= 2; wdata <= r4; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; end end
    // 0000008C: add r4, r0, #4
'h0000008C : begin pc <= pc + 4; arm_op1 = r0; arm_op2 = 32'h00000004; arm_shc = sr_c; arm_wide = {1'b0, arm_op1} + {1'b0, arm_op2}; arm_tmp = arm_wide[31:0]; r4 <= arm_tmp;  end
    // 00000090: ldr r2, [r4], #4
'h00000090 : begin pc <= pc + 4; if(!valid) begin arm_ea = r4; arm_wb = r4 + 4; addr = arm_ea; valid <= 1; write <= 0; size <= 2; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; r2 <= rdata_w; r4 <= arm_wb; end end
    // 00000094: str r2, [r0, #64]
'h00000094 : begin pc <= pc + 4; if(!valid) begin arm_ea = r0 + 64; addr = arm_ea; valid <= 1; write <= 1; size <= 2; wdata <= r2; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; end end
    // 00000098: str r4, [r0, #68]
'h00000098 : begin pc <= pc + 4; if(!valid) begin arm_ea = r0 + 68; addr = arm_ea; valid <= 1; write <= 1; size <= 2; wdata <= r4; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; end end
    // 0000009C: add r5, r0, #128
'h0000009C : begin pc <= pc + 4; arm_op1 = r0; arm_op2 = 32'h00000080; arm_shc = sr_c; arm_wide = {1'b0, arm_op1} + {1'b0, arm_op2}; arm_tmp = arm_wide[31:0]; r5 <= arm_tmp;  end
    // 000000A0: mov r3, #17
'h000000A0 : begin pc <= pc + 4; arm_op2 = 32'h00000011; arm_shc = sr_c; arm_tmp = arm_op2; r3 <= arm_tmp;  end
    // 000000A4: strb r3, [r5], #1
'h000000A4 : begin pc <= pc + 4; if(!valid) begin arm_ea = r5; arm_wb = r5 + 1; addr = arm_ea; valid <= 1; write <= 1; size <= 0; wdata <= r3; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; r5 <= arm_wb; end end
    // 000000A8: mov r3, #34
'h000000A8 : begin pc <= pc + 4; arm_op2 = 32'h00000022; arm_shc = sr_c; arm_tmp = arm_op2; r3 <= arm_tmp;  end
    // 000000AC: strb r3, [r5], #1
'h000000AC : begin pc <= pc + 4; if(!valid) begin arm_ea = r5; arm_wb = r5 + 1; addr = arm_ea; valid <= 1; write <= 1; size <= 0; wdata <= r3; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; r5 <= arm_wb; end end
    // 000000B0: mov r3, #51
'h000000B0 : begin pc <= pc + 4; arm_op2 = 32'h00000033; arm_shc = sr_c; arm_tmp = arm_op2; r3 <= arm_tmp;  end
    // 000000B4: strb r3, [r5], #1
'h000000B4 : begin pc <= pc + 4; if(!valid) begin arm_ea = r5; arm_wb = r5 + 1; addr = arm_ea; valid <= 1; write <= 1; size <= 0; wdata <= r3; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; r5 <= arm_wb; end end
    // 000000B8: mov r3, #68
'h000000B8 : begin pc <= pc + 4; arm_op2 = 32'h00000044; arm_shc = sr_c; arm_tmp = arm_op2; r3 <= arm_tmp;  end
    // 000000BC: strb r3, [r5], #1
'h000000BC : begin pc <= pc + 4; if(!valid) begin arm_ea = r5; arm_wb = r5 + 1; addr = arm_ea; valid <= 1; write <= 1; size <= 0; wdata <= r3; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; r5 <= arm_wb; end end
    // 000000C0: ldr r2, [r0, #128]
'h000000C0 : begin pc <= pc + 4; if(!valid) begin arm_ea = r0 + 128; addr = arm_ea; valid <= 1; write <= 0; size <= 2; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; r2 <= rdata_w; end end
    // 000000C4: str r2, [r0, #72]
'h000000C4 : begin pc <= pc + 4; if(!valid) begin arm_ea = r0 + 72; addr = arm_ea; valid <= 1; write <= 1; size <= 2; wdata <= r2; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; end end
    // 000000C8: sub r2, r5, r0
'h000000C8 : begin pc <= pc + 4; arm_op1 = r5; arm_op2 = r0; arm_shc = sr_c; arm_wide = {1'b0, arm_op1} - {1'b0, arm_op2}; arm_tmp = arm_wide[31:0]; r2 <= arm_tmp;  end
    // 000000CC: str r2, [r0, #76]
'h000000CC : begin pc <= pc + 4; if(!valid) begin arm_ea = r0 + 76; addr = arm_ea; valid <= 1; write <= 1; size <= 2; wdata <= r2; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; end end
    // 000000D0: bx lr
'h000000D0 : begin pc <= pc + 12; pc <= r14;  end
        default : pc <= pc;
      endcase
    end
  end
end
endmodule
