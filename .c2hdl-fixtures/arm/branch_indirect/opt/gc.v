module fx (clk, rstb, setb, idle, pc, pc0, addr, size, valid, write, wdata, rdata, ready, r0_init, r1_init, r2_init, r3_init, r4_init, r5_init, r6_init, r7_init, r11_init, r13_init, r14_init);
input clk, rstb;
input setb;
output reg idle;
output wire [7:0] pc;
input [7:0] pc0;
output reg [31:0] addr;
output reg [2:0] size;
output reg valid, write;
output reg [31:0] wdata;
input [31:0] rdata;
input ready;
input [31:0] r0_init, r1_init, r2_init, r3_init, r4_init, r5_init, r6_init, r7_init, r11_init, r13_init, r14_init;
wire [31:0] rdata_w = rdata;
wire [15:0] rdata_h = rdata;
wire [ 7:0] rdata_b = rdata;
reg [31:0] zero, r0, r1, r2, r3, r4, r5, r6, r7, r11, r13, r14;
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
localparam integer MEALY_STATE_BITS = 6;
localparam [MEALY_STATE_BITS-1:0] MEALY_SENTINEL = 36;
localparam [MEALY_STATE_BITS-1:0] MEALY_RETURN = 37;
reg [MEALY_STATE_BITS-1:0] mealy_state;
function [7:0] mealy_state_arch;
  input [MEALY_STATE_BITS-1:0] value;
  begin
    case(value)
      0: mealy_state_arch = 'h0;
      1: mealy_state_arch = 'h10;
      2: mealy_state_arch = 'h18;
      3: mealy_state_arch = 'h1C;
      4: mealy_state_arch = 'h20;
      5: mealy_state_arch = 'h28;
      6: mealy_state_arch = 'h2C;
      7: mealy_state_arch = 'h30;
      8: mealy_state_arch = 'h34;
      9: mealy_state_arch = 'h3C;
      10: mealy_state_arch = 'h40;
      11: mealy_state_arch = 'h44;
      12: mealy_state_arch = 'h48;
      13: mealy_state_arch = 'h4C;
      14: mealy_state_arch = 'h50;
      15: mealy_state_arch = 'h54;
      16: mealy_state_arch = 'h58;
      17: mealy_state_arch = 'h5C;
      18: mealy_state_arch = 'h60;
      19: mealy_state_arch = 'h6C;
      20: mealy_state_arch = 'h70;
      21: mealy_state_arch = 'h74;
      22: mealy_state_arch = 'h78;
      23: mealy_state_arch = 'h7C;
      24: mealy_state_arch = 'h80;
      25: mealy_state_arch = 'h88;
      26: mealy_state_arch = 'h8C;
      27: mealy_state_arch = 'h90;
      28: mealy_state_arch = 'h94;
      29: mealy_state_arch = 'h98;
      30: mealy_state_arch = 'hA0;
      31: mealy_state_arch = 'hA4;
      32: mealy_state_arch = 'hA8;
      33: mealy_state_arch = 'hAC;
      34: mealy_state_arch = 'hB0;
      35: mealy_state_arch = 'hB4;
      MEALY_SENTINEL: mealy_state_arch = 'hB8;
      MEALY_RETURN: mealy_state_arch = r14_init;
      default: mealy_state_arch = 'hB8;
    endcase
  end
endfunction
assign pc = mealy_state_arch(mealy_state);
function [MEALY_STATE_BITS-1:0] mealy_arch_state;
  input [7:0] value;
  begin
    case(value)
      'h0: mealy_arch_state = 0;
      'h10: mealy_arch_state = 1;
      'h18: mealy_arch_state = 2;
      'h1C: mealy_arch_state = 3;
      'h20: mealy_arch_state = 4;
      'h28: mealy_arch_state = 5;
      'h2C: mealy_arch_state = 6;
      'h30: mealy_arch_state = 7;
      'h34: mealy_arch_state = 8;
      'h3C: mealy_arch_state = 9;
      'h40: mealy_arch_state = 10;
      'h44: mealy_arch_state = 11;
      'h48: mealy_arch_state = 12;
      'h4C: mealy_arch_state = 13;
      'h50: mealy_arch_state = 14;
      'h54: mealy_arch_state = 15;
      'h58: mealy_arch_state = 16;
      'h5C: mealy_arch_state = 17;
      'h60: mealy_arch_state = 18;
      'h6C: mealy_arch_state = 19;
      'h70: mealy_arch_state = 20;
      'h74: mealy_arch_state = 21;
      'h78: mealy_arch_state = 22;
      'h7C: mealy_arch_state = 23;
      'h80: mealy_arch_state = 24;
      'h88: mealy_arch_state = 25;
      'h8C: mealy_arch_state = 26;
      'h90: mealy_arch_state = 27;
      'h94: mealy_arch_state = 28;
      'h98: mealy_arch_state = 29;
      'hA0: mealy_arch_state = 30;
      'hA4: mealy_arch_state = 31;
      'hA8: mealy_arch_state = 32;
      'hAC: mealy_arch_state = 33;
      'hB0: mealy_arch_state = 34;
      'hB4: mealy_arch_state = 35;
      'hB8: mealy_arch_state = MEALY_SENTINEL;
      default: mealy_arch_state = MEALY_SENTINEL;
    endcase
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
    mealy_state <= 0;
  end
  else begin
    zero <= 32'd0;
    if(!setb) begin
      mealy_state <= (pc0 == r14_init) ? MEALY_RETURN : (pc0 > 'hB4) ? MEALY_SENTINEL : mealy_arch_state(pc0);
      r0 <= r0_init;
      r1 <= r1_init;
      r2 <= r2_init;
      r3 <= r3_init;
      r4 <= r4_init;
      r5 <= r5_init;
      r6 <= r6_init;
      r7 <= r7_init;
      r11 <= r11_init;
      r13 <= r13_init;
      r14 <= r14_init;
      msp_step <= 4'd0;
      idle <= 0;
    end
    else if(!idle) begin
      // c2hdl: every optimized superstate assigns its successor explicitly
      if(pc == r14_init) idle <= 1;
      case(mealy_state)
    // 00000000: mov fp, lr
      0 : begin arm_op2 = r14; arm_shc = sr_c; arm_tmp = arm_op2; r11 = arm_tmp;      // 00000004: mov r0, #4096
arm_op2 = 32'h00001000; arm_shc = 1'b0; arm_tmp = arm_op2; r0 = arm_tmp;      // 00000008: mov r1, #0
arm_op2 = 32'h00000000; arm_shc = sr_c; arm_tmp = arm_op2; r1 = arm_tmp;      // 0000000C: mov r2, #3
arm_op2 = 32'h00000003; arm_shc = sr_c; arm_tmp = arm_op2; r2 = arm_tmp;        mealy_state = 1;
 end
    // 00000010: add r1, r1, #10
      1 : begin arm_op1 = r1; arm_op2 = 32'h0000000A; arm_shc = sr_c; arm_wide = {1'b0, arm_op1} + {1'b0, arm_op2}; arm_tmp = arm_wide[31:0]; r1 = arm_tmp;      // 00000014: subs r2, r2, #1
arm_op1 = r2; arm_op2 = 32'h00000001; arm_shc = sr_c; arm_wide = {1'b0, arm_op1} - {1'b0, arm_op2}; arm_tmp = arm_wide[31:0]; sr_c = (arm_wide[32] == 1'b0); sr_v = (arm_op1[31] != arm_op2[31]) && (arm_tmp[31] != arm_op1[31]); r2 = arm_tmp; sr_n = arm_tmp[31]; sr_z = (arm_tmp == 32'd0);        mealy_state = 2;
 end
    // 00000018: bne 0x10 <loop>
      2 : begin     mealy_state <= 3;
if((!sr_z)) begin mealy_state <= 1;   end end
    // 0000001C: str r1, [r0]
      3 : begin     mealy_state <= 4;
if(!valid) begin arm_ea = r0; addr = arm_ea; valid <= 1; write <= 1; size <= 2; wdata <= r1; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; end end
    // 00000020: mov r3, #119
      4 : begin arm_op2 = 32'h00000077; arm_shc = sr_c; arm_tmp = arm_op2; r3 = arm_tmp;      // 00000024: cmp r1, r1
arm_op1 = r1; arm_op2 = r1; arm_shc = sr_c; arm_wide = {1'b0, arm_op1} - {1'b0, arm_op2}; arm_tmp = arm_wide[31:0]; sr_c = (arm_wide[32] == 1'b0); sr_v = (arm_op1[31] != arm_op2[31]) && (arm_tmp[31] != arm_op1[31]); sr_n = arm_tmp[31]; sr_z = (arm_tmp == 32'd0);        mealy_state = 5;
 end
    // 00000028: beq 0x30 <loop+0x20>
      5 : begin     mealy_state <= 6;
if(sr_z) begin mealy_state <= 7;   end end
    // 0000002C: mov r3, #153
      6 : begin arm_op2 = 32'h00000099; arm_shc = sr_c; arm_tmp = arm_op2; r3 = arm_tmp;        mealy_state = 7;
 end
    // 00000030: str r3, [r0, #4]
      7 : begin     mealy_state <= 8;
if(!valid) begin arm_ea = r0 + 4; addr = arm_ea; valid <= 1; write <= 1; size <= 2; wdata <= r3; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; end end
    // 00000034: mov r3, #17
      8 : begin arm_op2 = 32'h00000011; arm_shc = sr_c; arm_tmp = arm_op2; r3 = arm_tmp;      // 00000038: cmp r1, r1
arm_op1 = r1; arm_op2 = r1; arm_shc = sr_c; arm_wide = {1'b0, arm_op1} - {1'b0, arm_op2}; arm_tmp = arm_wide[31:0]; sr_c = (arm_wide[32] == 1'b0); sr_v = (arm_op1[31] != arm_op2[31]) && (arm_tmp[31] != arm_op1[31]); sr_n = arm_tmp[31]; sr_z = (arm_tmp == 32'd0);        mealy_state = 9;
 end
    // 0000003C: bne 0x44 <loop+0x34>
      9 : begin     mealy_state <= 10;
if((!sr_z)) begin mealy_state <= 11;   end end
    // 00000040: mov r3, #34
      10 : begin arm_op2 = 32'h00000022; arm_shc = sr_c; arm_tmp = arm_op2; r3 = arm_tmp;        mealy_state = 11;
 end
    // 00000044: str r3, [r0, #8]
      11 : begin     mealy_state <= 12;
if(!valid) begin arm_ea = r0 + 8; addr = arm_ea; valid <= 1; write <= 1; size <= 2; wdata <= r3; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; end end
    // 00000048: ldr r4, [pc, #104]
      12 : begin r4 = 32'h00000058;        mealy_state = 13;
 end
    // 0000004C: mov pc, r4
      13 : begin     mealy_state <= 14;
arm_op2 = r4; arm_shc = sr_c; arm_tmp = arm_op2; mealy_state <= mealy_arch_state(arm_tmp);   end
    // 00000050: mov r3, #153
      14 : begin arm_op2 = 32'h00000099; arm_shc = sr_c; arm_tmp = arm_op2; r3 = arm_tmp;        mealy_state = 15;
 end
    // 00000054: b 0x98 <skip>
      15 : begin     mealy_state <= 16;
mealy_state <= 29;   end
    // 00000058: mov r3, #51
      16 : begin arm_op2 = 32'h00000033; arm_shc = sr_c; arm_tmp = arm_op2; r3 = arm_tmp;        mealy_state = 17;
 end
    // 0000005C: str r3, [r0, #12]
      17 : begin     mealy_state <= 18;
if(!valid) begin arm_ea = r0 + 12; addr = arm_ea; valid <= 1; write <= 1; size <= 2; wdata <= r3; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; end end
    // 00000060: add r5, r0, #64
      18 : begin arm_op1 = r0; arm_op2 = 32'h00000040; arm_shc = sr_c; arm_wide = {1'b0, arm_op1} + {1'b0, arm_op2}; arm_tmp = arm_wide[31:0]; r5 = arm_tmp;      // 00000064: mov sp, r5
arm_op2 = r5; arm_shc = sr_c; arm_tmp = arm_op2; r13 = arm_tmp;      // 00000068: ldr r6, [pc, #76]
r6 = 32'h00000078;        mealy_state = 19;
 end
    // 0000006C: push {r6}
      19 : begin     mealy_state <= 20;
if(!valid) begin arm_ea = r13 - 4; arm_wb = r13 - 4; addr = arm_ea; valid <= 1; write <= 1; size <= 2; wdata <= r6; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; r13 <= arm_wb; mealy_state <= 20;  end end
    // 00000070: pop {pc}
      20 : begin     mealy_state <= 21;
if(!valid) begin arm_ea = r13 + 0; arm_wb = r13 + 4; addr = arm_ea; valid <= 1; write <= 0; size <= 2; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; mealy_state <= mealy_arch_state(rdata_w);  r13 <= arm_wb; end end
    // 00000074: b 0x98 <skip>
      21 : begin     mealy_state <= 22;
mealy_state <= 29;   end
    // 00000078: mov r3, #85
      22 : begin arm_op2 = 32'h00000055; arm_shc = sr_c; arm_tmp = arm_op2; r3 = arm_tmp;        mealy_state = 23;
 end
    // 0000007C: str r3, [r0, #20]
      23 : begin     mealy_state <= 24;
if(!valid) begin arm_ea = r0 + 20; addr = arm_ea; valid <= 1; write <= 1; size <= 2; wdata <= r3; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; end end
    // 00000080: ldr r7, [pc, #56]
      24 : begin r7 = 32'h000000A8;      // 00000084: mov r1, #21
arm_op2 = 32'h00000015; arm_shc = sr_c; arm_tmp = arm_op2; r1 = arm_tmp;        mealy_state = 25;
 end
    // 00000088: mov lr, pc
      25 : begin     mealy_state <= 26;
arm_op2 = (pc + 8); arm_shc = sr_c; arm_tmp = arm_op2; r14 <= arm_tmp;  end
    // 0000008C: bx r7
      26 : begin     mealy_state <= 27;
mealy_state <= mealy_arch_state(r7);   end
    // 00000090: str r1, [r0, #24]
      27 : begin     mealy_state <= 28;
if(!valid) begin arm_ea = r0 + 24; addr = arm_ea; valid <= 1; write <= 1; size <= 2; wdata <= r1; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; end end
    // 00000094: b 0xb0 <done>
      28 : begin     mealy_state <= 29;
mealy_state <= 34;   end
    // 00000098: mov r3, #56832
      29 : begin arm_op2 = 32'h0000DE00; arm_shc = 1'b0; arm_tmp = arm_op2; r3 = arm_tmp;      // 0000009C: orr r3, r3, #173
arm_op1 = r3; arm_op2 = 32'h000000AD; arm_shc = sr_c; arm_tmp = arm_op1 | arm_op2; r3 = arm_tmp;        mealy_state = 30;
 end
    // 000000A0: str r3, [r0, #12]
      30 : begin     mealy_state <= 31;
if(!valid) begin arm_ea = r0 + 12; addr = arm_ea; valid <= 1; write <= 1; size <= 2; wdata <= r3; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; end end
    // 000000A4: b 0x98 <skip>
      31 : begin     mealy_state <= 32;
mealy_state <= 29;   end
    // 000000A8: add r1, r1, r1
      32 : begin arm_op1 = r1; arm_op2 = r1; arm_shc = sr_c; arm_wide = {1'b0, arm_op1} + {1'b0, arm_op2}; arm_tmp = arm_wide[31:0]; r1 = arm_tmp;        mealy_state = 33;
 end
    // 000000AC: bx lr
      33 : begin     mealy_state <= 34;
mealy_state <= mealy_arch_state(r14);   end
    // 000000B0: mov lr, fp
      34 : begin arm_op2 = r11; arm_shc = sr_c; arm_tmp = arm_op2; r14 = arm_tmp;        mealy_state = 35;
 end
    // 000000B4: bx lr
      35 : begin     mealy_state <= MEALY_SENTINEL;
mealy_state <= mealy_arch_state(r14);   end
        default : mealy_state <= mealy_state;
      endcase
    end
  end
end
endmodule
