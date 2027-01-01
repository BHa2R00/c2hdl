module fx (clk, rstb, setb, idle, pc, pc0, addr, size, valid, write, wdata, rdata, ready, r0_init, r1_init, r2_init, r3_init, r4_init, r5_init, r6_init, r7_init, r14_init);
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
localparam integer MEALY_STATE_BITS = 6;
localparam [MEALY_STATE_BITS-1:0] MEALY_SENTINEL = 44;
localparam [MEALY_STATE_BITS-1:0] MEALY_RETURN = 45;
reg [MEALY_STATE_BITS-1:0] mealy_state;
function [7:0] mealy_state_arch;
  input [MEALY_STATE_BITS-1:0] value;
  begin
    case(value)
      0: mealy_state_arch = 'h0;
      1: mealy_state_arch = 'hC;
      2: mealy_state_arch = 'h10;
      3: mealy_state_arch = 'h14;
      4: mealy_state_arch = 'h18;
      5: mealy_state_arch = 'h1C;
      6: mealy_state_arch = 'h20;
      7: mealy_state_arch = 'h24;
      8: mealy_state_arch = 'h28;
      9: mealy_state_arch = 'h30;
      10: mealy_state_arch = 'h34;
      11: mealy_state_arch = 'h3C;
      12: mealy_state_arch = 'h40;
      13: mealy_state_arch = 'h44;
      14: mealy_state_arch = 'h48;
      15: mealy_state_arch = 'h4C;
      16: mealy_state_arch = 'h50;
      17: mealy_state_arch = 'h58;
      18: mealy_state_arch = 'h5C;
      19: mealy_state_arch = 'h60;
      20: mealy_state_arch = 'h64;
      21: mealy_state_arch = 'h6C;
      22: mealy_state_arch = 'h70;
      23: mealy_state_arch = 'h74;
      24: mealy_state_arch = 'h78;
      25: mealy_state_arch = 'h80;
      26: mealy_state_arch = 'h84;
      27: mealy_state_arch = 'h8C;
      28: mealy_state_arch = 'h90;
      29: mealy_state_arch = 'h98;
      30: mealy_state_arch = 'h9C;
      31: mealy_state_arch = 'hA4;
      32: mealy_state_arch = 'hA8;
      33: mealy_state_arch = 'hAC;
      34: mealy_state_arch = 'hB4;
      35: mealy_state_arch = 'hB8;
      36: mealy_state_arch = 'hBC;
      37: mealy_state_arch = 'hC4;
      38: mealy_state_arch = 'hC8;
      39: mealy_state_arch = 'hCC;
      40: mealy_state_arch = 'hD0;
      41: mealy_state_arch = 'hD4;
      42: mealy_state_arch = 'hDC;
      43: mealy_state_arch = 'hE0;
      MEALY_SENTINEL: mealy_state_arch = 'hE4;
      MEALY_RETURN: mealy_state_arch = r14_init;
      default: mealy_state_arch = 'hE4;
    endcase
  end
endfunction
assign pc = mealy_state_arch(mealy_state);
function [MEALY_STATE_BITS-1:0] mealy_arch_state;
  input [7:0] value;
  begin
    case(value)
      'h0: mealy_arch_state = 0;
      'hC: mealy_arch_state = 1;
      'h10: mealy_arch_state = 2;
      'h14: mealy_arch_state = 3;
      'h18: mealy_arch_state = 4;
      'h1C: mealy_arch_state = 5;
      'h20: mealy_arch_state = 6;
      'h24: mealy_arch_state = 7;
      'h28: mealy_arch_state = 8;
      'h30: mealy_arch_state = 9;
      'h34: mealy_arch_state = 10;
      'h3C: mealy_arch_state = 11;
      'h40: mealy_arch_state = 12;
      'h44: mealy_arch_state = 13;
      'h48: mealy_arch_state = 14;
      'h4C: mealy_arch_state = 15;
      'h50: mealy_arch_state = 16;
      'h58: mealy_arch_state = 17;
      'h5C: mealy_arch_state = 18;
      'h60: mealy_arch_state = 19;
      'h64: mealy_arch_state = 20;
      'h6C: mealy_arch_state = 21;
      'h70: mealy_arch_state = 22;
      'h74: mealy_arch_state = 23;
      'h78: mealy_arch_state = 24;
      'h80: mealy_arch_state = 25;
      'h84: mealy_arch_state = 26;
      'h8C: mealy_arch_state = 27;
      'h90: mealy_arch_state = 28;
      'h98: mealy_arch_state = 29;
      'h9C: mealy_arch_state = 30;
      'hA4: mealy_arch_state = 31;
      'hA8: mealy_arch_state = 32;
      'hAC: mealy_arch_state = 33;
      'hB4: mealy_arch_state = 34;
      'hB8: mealy_arch_state = 35;
      'hBC: mealy_arch_state = 36;
      'hC4: mealy_arch_state = 37;
      'hC8: mealy_arch_state = 38;
      'hCC: mealy_arch_state = 39;
      'hD0: mealy_arch_state = 40;
      'hD4: mealy_arch_state = 41;
      'hDC: mealy_arch_state = 42;
      'hE0: mealy_arch_state = 43;
      'hE4: mealy_arch_state = MEALY_SENTINEL;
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
      mealy_state <= (pc0 == r14_init) ? MEALY_RETURN : (pc0 > 'hE0) ? MEALY_SENTINEL : mealy_arch_state(pc0);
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
      // c2hdl: every optimized superstate assigns its successor explicitly
      if(pc == r14_init) idle <= 1;
      case(mealy_state)
    // 00000000: mov r0, #4096
      0 : begin arm_op2 = 32'h00001000; arm_shc = 1'b0; arm_tmp = arm_op2; r0 = arm_tmp;      // 00000004: mov r1, #12
arm_op2 = 32'h0000000C; arm_shc = sr_c; arm_tmp = arm_op2; r1 = arm_tmp;      // 00000008: add r2, r1, #5
arm_op1 = r1; arm_op2 = 32'h00000005; arm_shc = sr_c; arm_wide = {1'b0, arm_op1} + {1'b0, arm_op2}; arm_tmp = arm_wide[31:0]; r2 = arm_tmp;        mealy_state = 1;
 end
    // 0000000C: str r2, [r0]
      1 : begin     mealy_state <= 2;
if(!valid) begin arm_ea = r0; addr = arm_ea; valid <= 1; write <= 1; size <= 2; wdata <= r2; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; end end
    // 00000010: sub r2, r1, #5
      2 : begin arm_op1 = r1; arm_op2 = 32'h00000005; arm_shc = sr_c; arm_wide = {1'b0, arm_op1} - {1'b0, arm_op2}; arm_tmp = arm_wide[31:0]; r2 = arm_tmp;        mealy_state = 3;
 end
    // 00000014: str r2, [r0, #4]
      3 : begin     mealy_state <= 4;
if(!valid) begin arm_ea = r0 + 4; addr = arm_ea; valid <= 1; write <= 1; size <= 2; wdata <= r2; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; end end
    // 00000018: bic r2, r1, #4
      4 : begin arm_op1 = r1; arm_op2 = 32'h00000004; arm_shc = sr_c; arm_tmp = arm_op1 & ~arm_op2; r2 = arm_tmp;        mealy_state = 5;
 end
    // 0000001C: str r2, [r0, #8]
      5 : begin     mealy_state <= 6;
if(!valid) begin arm_ea = r0 + 8; addr = arm_ea; valid <= 1; write <= 1; size <= 2; wdata <= r2; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; end end
    // 00000020: orr r2, r1, #3
      6 : begin arm_op1 = r1; arm_op2 = 32'h00000003; arm_shc = sr_c; arm_tmp = arm_op1 | arm_op2; r2 = arm_tmp;        mealy_state = 7;
 end
    // 00000024: str r2, [r0, #12]
      7 : begin     mealy_state <= 8;
if(!valid) begin arm_ea = r0 + 12; addr = arm_ea; valid <= 1; write <= 1; size <= 2; wdata <= r2; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; end end
    // 00000028: mov r3, #1
      8 : begin arm_op2 = 32'h00000001; arm_shc = sr_c; arm_tmp = arm_op2; r3 = arm_tmp;      // 0000002C: lsl r2, r1, r3
{arm_shc, arm_op2} = arm_shift_fn(r1, 3'd0, r3[7:0], sr_c); arm_tmp = arm_op2; r2 = arm_tmp;        mealy_state = 9;
 end
    // 00000030: str r2, [r0, #16]
      9 : begin     mealy_state <= 10;
if(!valid) begin arm_ea = r0 + 16; addr = arm_ea; valid <= 1; write <= 1; size <= 2; wdata <= r2; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; end end
    // 00000034: mov r3, #65536
      10 : begin arm_op2 = 32'h00010000; arm_shc = 1'b0; arm_tmp = arm_op2; r3 = arm_tmp;      // 00000038: lsl r3, r3, #4
{arm_shc, arm_op2} = arm_shift_fn(r3, 3'd0, 8'd4, sr_c); arm_tmp = arm_op2; r3 = arm_tmp;        mealy_state = 11;
 end
    // 0000003C: str r3, [r0, #20]
      11 : begin     mealy_state <= 12;
if(!valid) begin arm_ea = r0 + 20; addr = arm_ea; valid <= 1; write <= 1; size <= 2; wdata <= r3; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; end end
    // 00000040: mvn r2, r1
      12 : begin arm_op2 = r1; arm_shc = sr_c; arm_tmp = ~arm_op2; r2 = arm_tmp;        mealy_state = 13;
 end
    // 00000044: str r2, [r0, #24]
      13 : begin     mealy_state <= 14;
if(!valid) begin arm_ea = r0 + 24; addr = arm_ea; valid <= 1; write <= 1; size <= 2; wdata <= r2; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; end end
    // 00000048: rsb r2, r1, #30
      14 : begin arm_op1 = r1; arm_op2 = 32'h0000001E; arm_shc = sr_c; arm_wide = {1'b0, arm_op2} - {1'b0, arm_op1}; arm_tmp = arm_wide[31:0]; r2 = arm_tmp;        mealy_state = 15;
 end
    // 0000004C: str r2, [r0, #28]
      15 : begin     mealy_state <= 16;
if(!valid) begin arm_ea = r0 + 28; addr = arm_ea; valid <= 1; write <= 1; size <= 2; wdata <= r2; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; end end
    // 00000050: mov r4, #7
      16 : begin arm_op2 = 32'h00000007; arm_shc = sr_c; arm_tmp = arm_op2; r4 = arm_tmp;      // 00000054: mul r2, r1, r4
arm_tmp = r1 * r4; r2 = arm_tmp;        mealy_state = 17;
 end
    // 00000058: str r2, [r0, #32]
      17 : begin     mealy_state <= 18;
if(!valid) begin arm_ea = r0 + 32; addr = arm_ea; valid <= 1; write <= 1; size <= 2; wdata <= r2; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; end end
    // 0000005C: mla r2, r1, r4, r2
      18 : begin arm_tmp = r1 * r4 + r2; r2 = arm_tmp;        mealy_state = 19;
 end
    // 00000060: str r2, [r0, #36]
      19 : begin     mealy_state <= 20;
if(!valid) begin arm_ea = r0 + 36; addr = arm_ea; valid <= 1; write <= 1; size <= 2; wdata <= r2; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; end end
    // 00000064: mvn r5, #0
      20 : begin arm_op2 = 32'h00000000; arm_shc = sr_c; arm_tmp = ~arm_op2; r5 = arm_tmp;      // 00000068: adds r6, r5, #1
arm_op1 = r5; arm_op2 = 32'h00000001; arm_shc = sr_c; arm_wide = {1'b0, arm_op1} + {1'b0, arm_op2}; arm_tmp = arm_wide[31:0]; sr_c = arm_wide[32]; sr_v = (arm_op1[31] == arm_op2[31]) && (arm_tmp[31] != arm_op1[31]); r6 = arm_tmp; sr_n = arm_tmp[31]; sr_z = (arm_tmp == 32'd0);        mealy_state = 21;
 end
    // 0000006C: str r6, [r0, #40]
      21 : begin     mealy_state <= 22;
if(!valid) begin arm_ea = r0 + 40; addr = arm_ea; valid <= 1; write <= 1; size <= 2; wdata <= r6; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; end end
    // 00000070: adc r7, r6, #0
      22 : begin arm_op1 = r6; arm_op2 = 32'h00000000; arm_shc = sr_c; arm_wide = {1'b0, arm_op1} + {1'b0, arm_op2} + {32'd0, sr_c}; arm_tmp = arm_wide[31:0]; r7 = arm_tmp;        mealy_state = 23;
 end
    // 00000074: str r7, [r0, #44]
      23 : begin     mealy_state <= 24;
if(!valid) begin arm_ea = r0 + 44; addr = arm_ea; valid <= 1; write <= 1; size <= 2; wdata <= r7; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; end end
    // 00000078: mov r5, #240
      24 : begin arm_op2 = 32'h000000F0; arm_shc = sr_c; arm_tmp = arm_op2; r5 = arm_tmp;      // 0000007C: eor r2, r5, #15
arm_op1 = r5; arm_op2 = 32'h0000000F; arm_shc = sr_c; arm_tmp = arm_op1 ^ arm_op2; r2 = arm_tmp;        mealy_state = 25;
 end
    // 00000080: str r2, [r0, #48]
      25 : begin     mealy_state <= 26;
if(!valid) begin arm_ea = r0 + 48; addr = arm_ea; valid <= 1; write <= 1; size <= 2; wdata <= r2; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; end end
    // 00000084: mvn r5, #255
      26 : begin arm_op2 = 32'h000000FF; arm_shc = sr_c; arm_tmp = ~arm_op2; r5 = arm_tmp;      // 00000088: asr r2, r5, #4
{arm_shc, arm_op2} = arm_shift_fn(r5, 3'd2, 8'd4, sr_c); arm_tmp = arm_op2; r2 = arm_tmp;        mealy_state = 27;
 end
    // 0000008C: str r2, [r0, #52]
      27 : begin     mealy_state <= 28;
if(!valid) begin arm_ea = r0 + 52; addr = arm_ea; valid <= 1; write <= 1; size <= 2; wdata <= r2; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; end end
    // 00000090: mvn r5, #255
      28 : begin arm_op2 = 32'h000000FF; arm_shc = sr_c; arm_tmp = ~arm_op2; r5 = arm_tmp;      // 00000094: lsr r2, r5, #4
{arm_shc, arm_op2} = arm_shift_fn(r5, 3'd1, 8'd4, sr_c); arm_tmp = arm_op2; r2 = arm_tmp;        mealy_state = 29;
 end
    // 00000098: str r2, [r0, #56]
      29 : begin     mealy_state <= 30;
if(!valid) begin arm_ea = r0 + 56; addr = arm_ea; valid <= 1; write <= 1; size <= 2; wdata <= r2; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; end end
    // 0000009C: mov r1, #0
      30 : begin arm_op2 = 32'h00000000; arm_shc = sr_c; arm_tmp = arm_op2; r1 = arm_tmp;      // 000000A0: tst r5, #15
arm_op1 = r5; arm_op2 = 32'h0000000F; arm_shc = sr_c; arm_tmp = arm_op1 & arm_op2; sr_n = arm_tmp[31]; sr_z = (arm_tmp == 32'd0); sr_c = arm_shc;        mealy_state = 31;
 end
    // 000000A4: beq 0xac <_start+0xac>
      31 : begin     mealy_state <= 32;
if(sr_z) begin mealy_state <= 33;   end end
    // 000000A8: b 0xd4 <fail>
      32 : begin     mealy_state <= 33;
mealy_state <= 41;   end
    // 000000AC: mov r5, #16
      33 : begin arm_op2 = 32'h00000010; arm_shc = sr_c; arm_tmp = arm_op2; r5 = arm_tmp;      // 000000B0: teq r5, #16
arm_op1 = r5; arm_op2 = 32'h00000010; arm_shc = sr_c; arm_tmp = arm_op1 ^ arm_op2; sr_n = arm_tmp[31]; sr_z = (arm_tmp == 32'd0); sr_c = arm_shc;        mealy_state = 34;
 end
    // 000000B4: beq 0xbc <_start+0xbc>
      34 : begin     mealy_state <= 35;
if(sr_z) begin mealy_state <= 36;   end end
    // 000000B8: b 0xd4 <fail>
      35 : begin     mealy_state <= 36;
mealy_state <= 41;   end
    // 000000BC: mov r5, #5
      36 : begin arm_op2 = 32'h00000005; arm_shc = sr_c; arm_tmp = arm_op2; r5 = arm_tmp;      // 000000C0: cmn r5, #1
arm_op1 = r5; arm_op2 = 32'h00000001; arm_shc = sr_c; arm_wide = {1'b0, arm_op1} + {1'b0, arm_op2}; arm_tmp = arm_wide[31:0]; sr_c = arm_wide[32]; sr_v = (arm_op1[31] == arm_op2[31]) && (arm_tmp[31] != arm_op1[31]); sr_n = arm_tmp[31]; sr_z = (arm_tmp == 32'd0);        mealy_state = 37;
 end
    // 000000C4: bmi 0xd4 <fail>
      37 : begin     mealy_state <= 38;
if(sr_n) begin mealy_state <= 41;   end end
    // 000000C8: mov r5, #8
      38 : begin arm_op2 = 32'h00000008; arm_shc = sr_c; arm_tmp = arm_op2; r5 = arm_tmp;        mealy_state = 39;
 end
    // 000000CC: str r5, [r0, #60]
      39 : begin     mealy_state <= 40;
if(!valid) begin arm_ea = r0 + 60; addr = arm_ea; valid <= 1; write <= 1; size <= 2; wdata <= r5; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; end end
    // 000000D0: bx lr
      40 : begin     mealy_state <= 41;
mealy_state <= mealy_arch_state(r14);   end
    // 000000D4: mov r5, #56832
      41 : begin arm_op2 = 32'h0000DE00; arm_shc = 1'b0; arm_tmp = arm_op2; r5 = arm_tmp;      // 000000D8: orr r5, r5, #173
arm_op1 = r5; arm_op2 = 32'h000000AD; arm_shc = sr_c; arm_tmp = arm_op1 | arm_op2; r5 = arm_tmp;        mealy_state = 42;
 end
    // 000000DC: str r5, [r0, #60]
      42 : begin     mealy_state <= 43;
if(!valid) begin arm_ea = r0 + 60; addr = arm_ea; valid <= 1; write <= 1; size <= 2; wdata <= r5; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; end end
    // 000000E0: bx lr
      43 : begin     mealy_state <= MEALY_SENTINEL;
mealy_state <= mealy_arch_state(r14);   end
        default : mealy_state <= mealy_state;
      endcase
    end
  end
end
endmodule
