module fx (clk, rstb, setb, idle, pc, pc0, addr, size, valid, write, wdata, rdata, ready, r0_init, r1_init, r2_init, r6_init, r14_init);
input clk, rstb;
input setb;
output reg idle;
output wire [8:0] pc;
input [8:0] pc0;
output reg [31:0] addr;
output reg [2:0] size;
output reg valid, write;
output reg [31:0] wdata;
input [31:0] rdata;
input ready;
input [31:0] r0_init, r1_init, r2_init, r6_init, r14_init;
wire [31:0] rdata_w = rdata;
wire [15:0] rdata_h = rdata;
wire [ 7:0] rdata_b = rdata;
reg [31:0] zero, r0, r1, r2, r6, r14;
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
localparam [MEALY_STATE_BITS-1:0] MEALY_SENTINEL = 49;
localparam [MEALY_STATE_BITS-1:0] MEALY_RETURN = 50;
reg [MEALY_STATE_BITS-1:0] mealy_state;
function [8:0] mealy_state_arch;
  input [MEALY_STATE_BITS-1:0] value;
  begin
    case(value)
      0: mealy_state_arch = 'h0;
      1: mealy_state_arch = 'h10;
      2: mealy_state_arch = 'h14;
      3: mealy_state_arch = 'h18;
      4: mealy_state_arch = 'h1C;
      5: mealy_state_arch = 'h28;
      6: mealy_state_arch = 'h2C;
      7: mealy_state_arch = 'h30;
      8: mealy_state_arch = 'h34;
      9: mealy_state_arch = 'h40;
      10: mealy_state_arch = 'h44;
      11: mealy_state_arch = 'h48;
      12: mealy_state_arch = 'h4C;
      13: mealy_state_arch = 'h58;
      14: mealy_state_arch = 'h5C;
      15: mealy_state_arch = 'h60;
      16: mealy_state_arch = 'h64;
      17: mealy_state_arch = 'h74;
      18: mealy_state_arch = 'h78;
      19: mealy_state_arch = 'h7C;
      20: mealy_state_arch = 'h80;
      21: mealy_state_arch = 'h8C;
      22: mealy_state_arch = 'h90;
      23: mealy_state_arch = 'h94;
      24: mealy_state_arch = 'h98;
      25: mealy_state_arch = 'hA4;
      26: mealy_state_arch = 'hA8;
      27: mealy_state_arch = 'hAC;
      28: mealy_state_arch = 'hB0;
      29: mealy_state_arch = 'hC0;
      30: mealy_state_arch = 'hC4;
      31: mealy_state_arch = 'hC8;
      32: mealy_state_arch = 'hCC;
      33: mealy_state_arch = 'hE0;
      34: mealy_state_arch = 'hE4;
      35: mealy_state_arch = 'hE8;
      36: mealy_state_arch = 'hEC;
      37: mealy_state_arch = 'hF8;
      38: mealy_state_arch = 'hFC;
      39: mealy_state_arch = 'h100;
      40: mealy_state_arch = 'h104;
      41: mealy_state_arch = 'h108;
      42: mealy_state_arch = 'h10C;
      43: mealy_state_arch = 'h110;
      44: mealy_state_arch = 'h114;
      45: mealy_state_arch = 'h118;
      46: mealy_state_arch = 'h11C;
      47: mealy_state_arch = 'h124;
      48: mealy_state_arch = 'h128;
      MEALY_SENTINEL: mealy_state_arch = 'h12C;
      MEALY_RETURN: mealy_state_arch = r14_init;
      default: mealy_state_arch = 'h12C;
    endcase
  end
endfunction
assign pc = mealy_state_arch(mealy_state);
function [MEALY_STATE_BITS-1:0] mealy_arch_state;
  input [8:0] value;
  begin
    case(value)
      'h0: mealy_arch_state = 0;
      'h10: mealy_arch_state = 1;
      'h14: mealy_arch_state = 2;
      'h18: mealy_arch_state = 3;
      'h1C: mealy_arch_state = 4;
      'h28: mealy_arch_state = 5;
      'h2C: mealy_arch_state = 6;
      'h30: mealy_arch_state = 7;
      'h34: mealy_arch_state = 8;
      'h40: mealy_arch_state = 9;
      'h44: mealy_arch_state = 10;
      'h48: mealy_arch_state = 11;
      'h4C: mealy_arch_state = 12;
      'h58: mealy_arch_state = 13;
      'h5C: mealy_arch_state = 14;
      'h60: mealy_arch_state = 15;
      'h64: mealy_arch_state = 16;
      'h74: mealy_arch_state = 17;
      'h78: mealy_arch_state = 18;
      'h7C: mealy_arch_state = 19;
      'h80: mealy_arch_state = 20;
      'h8C: mealy_arch_state = 21;
      'h90: mealy_arch_state = 22;
      'h94: mealy_arch_state = 23;
      'h98: mealy_arch_state = 24;
      'hA4: mealy_arch_state = 25;
      'hA8: mealy_arch_state = 26;
      'hAC: mealy_arch_state = 27;
      'hB0: mealy_arch_state = 28;
      'hC0: mealy_arch_state = 29;
      'hC4: mealy_arch_state = 30;
      'hC8: mealy_arch_state = 31;
      'hCC: mealy_arch_state = 32;
      'hE0: mealy_arch_state = 33;
      'hE4: mealy_arch_state = 34;
      'hE8: mealy_arch_state = 35;
      'hEC: mealy_arch_state = 36;
      'hF8: mealy_arch_state = 37;
      'hFC: mealy_arch_state = 38;
      'h100: mealy_arch_state = 39;
      'h104: mealy_arch_state = 40;
      'h108: mealy_arch_state = 41;
      'h10C: mealy_arch_state = 42;
      'h110: mealy_arch_state = 43;
      'h114: mealy_arch_state = 44;
      'h118: mealy_arch_state = 45;
      'h11C: mealy_arch_state = 46;
      'h124: mealy_arch_state = 47;
      'h128: mealy_arch_state = 48;
      'h12C: mealy_arch_state = MEALY_SENTINEL;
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
      mealy_state <= (pc0 == r14_init) ? MEALY_RETURN : (pc0 > 'h128) ? MEALY_SENTINEL : mealy_arch_state(pc0);
      r0 <= r0_init;
      r1 <= r1_init;
      r2 <= r2_init;
      r6 <= r6_init;
      r14 <= r14_init;
      msp_step <= 4'd0;
      idle <= 0;
    end
    else if(!idle) begin
      // c2hdl: every optimized superstate assigns its successor explicitly
      if(pc == r14_init) idle <= 1;
      case(mealy_state)
    // 00000000: mov r0, #4096
      0 : begin arm_op2 = 32'h00001000; arm_shc = 1'b0; arm_tmp = arm_op2; r0 = arm_tmp;      // 00000004: mov r6, #0
arm_op2 = 32'h00000000; arm_shc = sr_c; arm_tmp = arm_op2; r6 = arm_tmp;      // 00000008: mov r1, #5
arm_op2 = 32'h00000005; arm_shc = sr_c; arm_tmp = arm_op2; r1 = arm_tmp;      // 0000000C: cmp r1, #5
arm_op1 = r1; arm_op2 = 32'h00000005; arm_shc = sr_c; arm_wide = {1'b0, arm_op1} - {1'b0, arm_op2}; arm_tmp = arm_wide[31:0]; sr_c = (arm_wide[32] == 1'b0); sr_v = (arm_op1[31] != arm_op2[31]) && (arm_tmp[31] != arm_op1[31]); sr_n = arm_tmp[31]; sr_z = (arm_tmp == 32'd0);        mealy_state = 1;
 end
    // 00000010: bne 0x11c <fail>
      1 : begin     mealy_state <= 2;
if((!sr_z)) begin mealy_state <= 46;   end end
    // 00000014: beq 0x1c <_start+0x1c>
      2 : begin     mealy_state <= 3;
if(sr_z) begin mealy_state <= 4;   end end
    // 00000018: b 0x11c <fail>
      3 : begin     mealy_state <= 4;
mealy_state <= 46;   end
    // 0000001C: add r6, r6, #1
      4 : begin arm_op1 = r6; arm_op2 = 32'h00000001; arm_shc = sr_c; arm_wide = {1'b0, arm_op1} + {1'b0, arm_op2}; arm_tmp = arm_wide[31:0]; r6 = arm_tmp;      // 00000020: mov r1, #0
arm_op2 = 32'h00000000; arm_shc = sr_c; arm_tmp = arm_op2; r1 = arm_tmp;      // 00000024: cmp r1, #1
arm_op1 = r1; arm_op2 = 32'h00000001; arm_shc = sr_c; arm_wide = {1'b0, arm_op1} - {1'b0, arm_op2}; arm_tmp = arm_wide[31:0]; sr_c = (arm_wide[32] == 1'b0); sr_v = (arm_op1[31] != arm_op2[31]) && (arm_tmp[31] != arm_op1[31]); sr_n = arm_tmp[31]; sr_z = (arm_tmp == 32'd0);        mealy_state = 5;
 end
    // 00000028: bpl 0x11c <fail>
      5 : begin     mealy_state <= 6;
if((!sr_n)) begin mealy_state <= 46;   end end
    // 0000002C: bmi 0x34 <_start+0x34>
      6 : begin     mealy_state <= 7;
if(sr_n) begin mealy_state <= 8;   end end
    // 00000030: b 0x11c <fail>
      7 : begin     mealy_state <= 8;
mealy_state <= 46;   end
    // 00000034: add r6, r6, #1
      8 : begin arm_op1 = r6; arm_op2 = 32'h00000001; arm_shc = sr_c; arm_wide = {1'b0, arm_op1} + {1'b0, arm_op2}; arm_tmp = arm_wide[31:0]; r6 = arm_tmp;      // 00000038: mov r1, #5
arm_op2 = 32'h00000005; arm_shc = sr_c; arm_tmp = arm_op2; r1 = arm_tmp;      // 0000003C: cmp r1, #10
arm_op1 = r1; arm_op2 = 32'h0000000A; arm_shc = sr_c; arm_wide = {1'b0, arm_op1} - {1'b0, arm_op2}; arm_tmp = arm_wide[31:0]; sr_c = (arm_wide[32] == 1'b0); sr_v = (arm_op1[31] != arm_op2[31]) && (arm_tmp[31] != arm_op1[31]); sr_n = arm_tmp[31]; sr_z = (arm_tmp == 32'd0);        mealy_state = 9;
 end
    // 00000040: bcs 0x11c <fail>
      9 : begin     mealy_state <= 10;
if(sr_c) begin mealy_state <= 46;   end end
    // 00000044: bcc 0x4c <_start+0x4c>
      10 : begin     mealy_state <= 11;
if((!sr_c)) begin mealy_state <= 12;   end end
    // 00000048: b 0x11c <fail>
      11 : begin     mealy_state <= 12;
mealy_state <= 46;   end
    // 0000004C: add r6, r6, #1
      12 : begin arm_op1 = r6; arm_op2 = 32'h00000001; arm_shc = sr_c; arm_wide = {1'b0, arm_op1} + {1'b0, arm_op2}; arm_tmp = arm_wide[31:0]; r6 = arm_tmp;      // 00000050: mov r1, #10
arm_op2 = 32'h0000000A; arm_shc = sr_c; arm_tmp = arm_op2; r1 = arm_tmp;      // 00000054: cmp r1, #5
arm_op1 = r1; arm_op2 = 32'h00000005; arm_shc = sr_c; arm_wide = {1'b0, arm_op1} - {1'b0, arm_op2}; arm_tmp = arm_wide[31:0]; sr_c = (arm_wide[32] == 1'b0); sr_v = (arm_op1[31] != arm_op2[31]) && (arm_tmp[31] != arm_op1[31]); sr_n = arm_tmp[31]; sr_z = (arm_tmp == 32'd0);        mealy_state = 13;
 end
    // 00000058: bcc 0x11c <fail>
      13 : begin     mealy_state <= 14;
if((!sr_c)) begin mealy_state <= 46;   end end
    // 0000005C: bcs 0x64 <_start+0x64>
      14 : begin     mealy_state <= 15;
if(sr_c) begin mealy_state <= 16;   end end
    // 00000060: b 0x11c <fail>
      15 : begin     mealy_state <= 16;
mealy_state <= 46;   end
    // 00000064: add r6, r6, #1
      16 : begin arm_op1 = r6; arm_op2 = 32'h00000001; arm_shc = sr_c; arm_wide = {1'b0, arm_op1} + {1'b0, arm_op2}; arm_tmp = arm_wide[31:0]; r6 = arm_tmp;      // 00000068: mov r1, #-2147483648
arm_op2 = 32'h80000000; arm_shc = 1'b1; arm_tmp = arm_op2; r1 = arm_tmp;      // 0000006C: sub r1, r1, #1
arm_op1 = r1; arm_op2 = 32'h00000001; arm_shc = sr_c; arm_wide = {1'b0, arm_op1} - {1'b0, arm_op2}; arm_tmp = arm_wide[31:0]; r1 = arm_tmp;      // 00000070: adds r1, r1, #1
arm_op1 = r1; arm_op2 = 32'h00000001; arm_shc = sr_c; arm_wide = {1'b0, arm_op1} + {1'b0, arm_op2}; arm_tmp = arm_wide[31:0]; sr_c = arm_wide[32]; sr_v = (arm_op1[31] == arm_op2[31]) && (arm_tmp[31] != arm_op1[31]); r1 = arm_tmp; sr_n = arm_tmp[31]; sr_z = (arm_tmp == 32'd0);        mealy_state = 17;
 end
    // 00000074: bvc 0x11c <fail>
      17 : begin     mealy_state <= 18;
if((!sr_v)) begin mealy_state <= 46;   end end
    // 00000078: bvs 0x80 <_start+0x80>
      18 : begin     mealy_state <= 19;
if(sr_v) begin mealy_state <= 20;   end end
    // 0000007C: b 0x11c <fail>
      19 : begin     mealy_state <= 20;
mealy_state <= 46;   end
    // 00000080: add r6, r6, #1
      20 : begin arm_op1 = r6; arm_op2 = 32'h00000001; arm_shc = sr_c; arm_wide = {1'b0, arm_op1} + {1'b0, arm_op2}; arm_tmp = arm_wide[31:0]; r6 = arm_tmp;      // 00000084: mov r1, #5
arm_op2 = 32'h00000005; arm_shc = sr_c; arm_tmp = arm_op2; r1 = arm_tmp;      // 00000088: cmp r1, #2
arm_op1 = r1; arm_op2 = 32'h00000002; arm_shc = sr_c; arm_wide = {1'b0, arm_op1} - {1'b0, arm_op2}; arm_tmp = arm_wide[31:0]; sr_c = (arm_wide[32] == 1'b0); sr_v = (arm_op1[31] != arm_op2[31]) && (arm_tmp[31] != arm_op1[31]); sr_n = arm_tmp[31]; sr_z = (arm_tmp == 32'd0);        mealy_state = 21;
 end
    // 0000008C: bls 0x11c <fail>
      21 : begin     mealy_state <= 22;
if(((!sr_c) || sr_z)) begin mealy_state <= 46;   end end
    // 00000090: bhi 0x98 <_start+0x98>
      22 : begin     mealy_state <= 23;
if((sr_c && !sr_z)) begin mealy_state <= 24;   end end
    // 00000094: b 0x11c <fail>
      23 : begin     mealy_state <= 24;
mealy_state <= 46;   end
    // 00000098: add r6, r6, #1
      24 : begin arm_op1 = r6; arm_op2 = 32'h00000001; arm_shc = sr_c; arm_wide = {1'b0, arm_op1} + {1'b0, arm_op2}; arm_tmp = arm_wide[31:0]; r6 = arm_tmp;      // 0000009C: mov r1, #5
arm_op2 = 32'h00000005; arm_shc = sr_c; arm_tmp = arm_op2; r1 = arm_tmp;      // 000000A0: cmp r1, #5
arm_op1 = r1; arm_op2 = 32'h00000005; arm_shc = sr_c; arm_wide = {1'b0, arm_op1} - {1'b0, arm_op2}; arm_tmp = arm_wide[31:0]; sr_c = (arm_wide[32] == 1'b0); sr_v = (arm_op1[31] != arm_op2[31]) && (arm_tmp[31] != arm_op1[31]); sr_n = arm_tmp[31]; sr_z = (arm_tmp == 32'd0);        mealy_state = 25;
 end
    // 000000A4: bhi 0x11c <fail>
      25 : begin     mealy_state <= 26;
if((sr_c && !sr_z)) begin mealy_state <= 46;   end end
    // 000000A8: bls 0xb0 <_start+0xb0>
      26 : begin     mealy_state <= 27;
if(((!sr_c) || sr_z)) begin mealy_state <= 28;   end end
    // 000000AC: b 0x11c <fail>
      27 : begin     mealy_state <= 28;
mealy_state <= 46;   end
    // 000000B0: add r6, r6, #1
      28 : begin arm_op1 = r6; arm_op2 = 32'h00000001; arm_shc = sr_c; arm_wide = {1'b0, arm_op1} + {1'b0, arm_op2}; arm_tmp = arm_wide[31:0]; r6 = arm_tmp;      // 000000B4: mov r1, #0
arm_op2 = 32'h00000000; arm_shc = sr_c; arm_tmp = arm_op2; r1 = arm_tmp;      // 000000B8: sub r1, r1, #1
arm_op1 = r1; arm_op2 = 32'h00000001; arm_shc = sr_c; arm_wide = {1'b0, arm_op1} - {1'b0, arm_op2}; arm_tmp = arm_wide[31:0]; r1 = arm_tmp;      // 000000BC: cmp r1, #1
arm_op1 = r1; arm_op2 = 32'h00000001; arm_shc = sr_c; arm_wide = {1'b0, arm_op1} - {1'b0, arm_op2}; arm_tmp = arm_wide[31:0]; sr_c = (arm_wide[32] == 1'b0); sr_v = (arm_op1[31] != arm_op2[31]) && (arm_tmp[31] != arm_op1[31]); sr_n = arm_tmp[31]; sr_z = (arm_tmp == 32'd0);        mealy_state = 29;
 end
    // 000000C0: bge 0x11c <fail>
      29 : begin     mealy_state <= 30;
if((sr_n == sr_v)) begin mealy_state <= 46;   end end
    // 000000C4: blt 0xcc <_start+0xcc>
      30 : begin     mealy_state <= 31;
if((sr_n != sr_v)) begin mealy_state <= 32;   end end
    // 000000C8: b 0x11c <fail>
      31 : begin     mealy_state <= 32;
mealy_state <= 46;   end
    // 000000CC: add r6, r6, #1
      32 : begin arm_op1 = r6; arm_op2 = 32'h00000001; arm_shc = sr_c; arm_wide = {1'b0, arm_op1} + {1'b0, arm_op2}; arm_tmp = arm_wide[31:0]; r6 = arm_tmp;      // 000000D0: mov r1, #1
arm_op2 = 32'h00000001; arm_shc = sr_c; arm_tmp = arm_op2; r1 = arm_tmp;      // 000000D4: mov r2, #0
arm_op2 = 32'h00000000; arm_shc = sr_c; arm_tmp = arm_op2; r2 = arm_tmp;      // 000000D8: sub r2, r2, #1
arm_op1 = r2; arm_op2 = 32'h00000001; arm_shc = sr_c; arm_wide = {1'b0, arm_op1} - {1'b0, arm_op2}; arm_tmp = arm_wide[31:0]; r2 = arm_tmp;      // 000000DC: cmp r1, r2
arm_op1 = r1; arm_op2 = r2; arm_shc = sr_c; arm_wide = {1'b0, arm_op1} - {1'b0, arm_op2}; arm_tmp = arm_wide[31:0]; sr_c = (arm_wide[32] == 1'b0); sr_v = (arm_op1[31] != arm_op2[31]) && (arm_tmp[31] != arm_op1[31]); sr_n = arm_tmp[31]; sr_z = (arm_tmp == 32'd0);        mealy_state = 33;
 end
    // 000000E0: ble 0x11c <fail>
      33 : begin     mealy_state <= 34;
if((sr_z || (sr_n != sr_v))) begin mealy_state <= 46;   end end
    // 000000E4: bgt 0xec <_start+0xec>
      34 : begin     mealy_state <= 35;
if(((!sr_z) && (sr_n == sr_v))) begin mealy_state <= 36;   end end
    // 000000E8: b 0x11c <fail>
      35 : begin     mealy_state <= 36;
mealy_state <= 46;   end
    // 000000EC: add r6, r6, #1
      36 : begin arm_op1 = r6; arm_op2 = 32'h00000001; arm_shc = sr_c; arm_wide = {1'b0, arm_op1} + {1'b0, arm_op2}; arm_tmp = arm_wide[31:0]; r6 = arm_tmp;      // 000000F0: mov r1, #5
arm_op2 = 32'h00000005; arm_shc = sr_c; arm_tmp = arm_op2; r1 = arm_tmp;      // 000000F4: cmp r1, #5
arm_op1 = r1; arm_op2 = 32'h00000005; arm_shc = sr_c; arm_wide = {1'b0, arm_op1} - {1'b0, arm_op2}; arm_tmp = arm_wide[31:0]; sr_c = (arm_wide[32] == 1'b0); sr_v = (arm_op1[31] != arm_op2[31]) && (arm_tmp[31] != arm_op1[31]); sr_n = arm_tmp[31]; sr_z = (arm_tmp == 32'd0);        mealy_state = 37;
 end
    // 000000F8: bgt 0x11c <fail>
      37 : begin     mealy_state <= 38;
if(((!sr_z) && (sr_n == sr_v))) begin mealy_state <= 46;   end end
    // 000000FC: ble 0x104 <_start+0x104>
      38 : begin     mealy_state <= 39;
if((sr_z || (sr_n != sr_v))) begin mealy_state <= 40;   end end
    // 00000100: b 0x11c <fail>
      39 : begin     mealy_state <= 40;
mealy_state <= 46;   end
    // 00000104: add r6, r6, #1
      40 : begin arm_op1 = r6; arm_op2 = 32'h00000001; arm_shc = sr_c; arm_wide = {1'b0, arm_op1} + {1'b0, arm_op2}; arm_tmp = arm_wide[31:0]; r6 = arm_tmp;        mealy_state = 41;
 end
    // 00000108: b 0x110 <_start+0x110>
      41 : begin     mealy_state <= 42;
mealy_state <= 43;   end
    // 0000010C: b 0x11c <fail>
      42 : begin     mealy_state <= 43;
mealy_state <= 46;   end
    // 00000110: add r6, r6, #1
      43 : begin arm_op1 = r6; arm_op2 = 32'h00000001; arm_shc = sr_c; arm_wide = {1'b0, arm_op1} + {1'b0, arm_op2}; arm_tmp = arm_wide[31:0]; r6 = arm_tmp;        mealy_state = 44;
 end
    // 00000114: str r6, [r0]
      44 : begin     mealy_state <= 45;
if(!valid) begin arm_ea = r0; addr = arm_ea; valid <= 1; write <= 1; size <= 2; wdata <= r6; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; end end
    // 00000118: bx lr
      45 : begin     mealy_state <= 46;
mealy_state <= mealy_arch_state(r14);   end
    // 0000011C: mov r6, #56832
      46 : begin arm_op2 = 32'h0000DE00; arm_shc = 1'b0; arm_tmp = arm_op2; r6 = arm_tmp;      // 00000120: orr r6, r6, #173
arm_op1 = r6; arm_op2 = 32'h000000AD; arm_shc = sr_c; arm_tmp = arm_op1 | arm_op2; r6 = arm_tmp;        mealy_state = 47;
 end
    // 00000124: str r6, [r0]
      47 : begin     mealy_state <= 48;
if(!valid) begin arm_ea = r0; addr = arm_ea; valid <= 1; write <= 1; size <= 2; wdata <= r6; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; end end
    // 00000128: bx lr
      48 : begin     mealy_state <= MEALY_SENTINEL;
mealy_state <= mealy_arch_state(r14);   end
        default : mealy_state <= mealy_state;
      endcase
    end
  end
end
endmodule
