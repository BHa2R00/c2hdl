module fx (clk, rstb, setb, idle, pc, pc0, addr, size, valid, write, wdata, rdata, ready, r0_init, r1_init, r2_init, r3_init, r4_init, r5_init, r14_init);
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
localparam integer MEALY_STATE_BITS = 6;
localparam [MEALY_STATE_BITS-1:0] MEALY_SENTINEL = 51;
localparam [MEALY_STATE_BITS-1:0] MEALY_RETURN = 52;
reg [MEALY_STATE_BITS-1:0] mealy_state;
function [7:0] mealy_state_arch;
  input [MEALY_STATE_BITS-1:0] value;
  begin
    case(value)
      0: mealy_state_arch = 'h0;
      1: mealy_state_arch = 'h8;
      2: mealy_state_arch = 'hC;
      3: mealy_state_arch = 'h10;
      4: mealy_state_arch = 'h14;
      5: mealy_state_arch = 'h18;
      6: mealy_state_arch = 'h1C;
      7: mealy_state_arch = 'h20;
      8: mealy_state_arch = 'h24;
      9: mealy_state_arch = 'h28;
      10: mealy_state_arch = 'h2C;
      11: mealy_state_arch = 'h30;
      12: mealy_state_arch = 'h34;
      13: mealy_state_arch = 'h38;
      14: mealy_state_arch = 'h3C;
      15: mealy_state_arch = 'h40;
      16: mealy_state_arch = 'h44;
      17: mealy_state_arch = 'h48;
      18: mealy_state_arch = 'h4C;
      19: mealy_state_arch = 'h50;
      20: mealy_state_arch = 'h54;
      21: mealy_state_arch = 'h58;
      22: mealy_state_arch = 'h5C;
      23: mealy_state_arch = 'h60;
      24: mealy_state_arch = 'h64;
      25: mealy_state_arch = 'h68;
      26: mealy_state_arch = 'h6C;
      27: mealy_state_arch = 'h70;
      28: mealy_state_arch = 'h74;
      29: mealy_state_arch = 'h78;
      30: mealy_state_arch = 'h7C;
      31: mealy_state_arch = 'h80;
      32: mealy_state_arch = 'h84;
      33: mealy_state_arch = 'h88;
      34: mealy_state_arch = 'h8C;
      35: mealy_state_arch = 'h90;
      36: mealy_state_arch = 'h94;
      37: mealy_state_arch = 'h98;
      38: mealy_state_arch = 'h9C;
      39: mealy_state_arch = 'hA4;
      40: mealy_state_arch = 'hA8;
      41: mealy_state_arch = 'hAC;
      42: mealy_state_arch = 'hB0;
      43: mealy_state_arch = 'hB4;
      44: mealy_state_arch = 'hB8;
      45: mealy_state_arch = 'hBC;
      46: mealy_state_arch = 'hC0;
      47: mealy_state_arch = 'hC4;
      48: mealy_state_arch = 'hC8;
      49: mealy_state_arch = 'hCC;
      50: mealy_state_arch = 'hD0;
      MEALY_SENTINEL: mealy_state_arch = 'hD4;
      MEALY_RETURN: mealy_state_arch = r14_init;
      default: mealy_state_arch = 'hD4;
    endcase
  end
endfunction
assign pc = mealy_state_arch(mealy_state);
function [MEALY_STATE_BITS-1:0] mealy_arch_state;
  input [7:0] value;
  begin
    case(value)
      'h0: mealy_arch_state = 0;
      'h8: mealy_arch_state = 1;
      'hC: mealy_arch_state = 2;
      'h10: mealy_arch_state = 3;
      'h14: mealy_arch_state = 4;
      'h18: mealy_arch_state = 5;
      'h1C: mealy_arch_state = 6;
      'h20: mealy_arch_state = 7;
      'h24: mealy_arch_state = 8;
      'h28: mealy_arch_state = 9;
      'h2C: mealy_arch_state = 10;
      'h30: mealy_arch_state = 11;
      'h34: mealy_arch_state = 12;
      'h38: mealy_arch_state = 13;
      'h3C: mealy_arch_state = 14;
      'h40: mealy_arch_state = 15;
      'h44: mealy_arch_state = 16;
      'h48: mealy_arch_state = 17;
      'h4C: mealy_arch_state = 18;
      'h50: mealy_arch_state = 19;
      'h54: mealy_arch_state = 20;
      'h58: mealy_arch_state = 21;
      'h5C: mealy_arch_state = 22;
      'h60: mealy_arch_state = 23;
      'h64: mealy_arch_state = 24;
      'h68: mealy_arch_state = 25;
      'h6C: mealy_arch_state = 26;
      'h70: mealy_arch_state = 27;
      'h74: mealy_arch_state = 28;
      'h78: mealy_arch_state = 29;
      'h7C: mealy_arch_state = 30;
      'h80: mealy_arch_state = 31;
      'h84: mealy_arch_state = 32;
      'h88: mealy_arch_state = 33;
      'h8C: mealy_arch_state = 34;
      'h90: mealy_arch_state = 35;
      'h94: mealy_arch_state = 36;
      'h98: mealy_arch_state = 37;
      'h9C: mealy_arch_state = 38;
      'hA4: mealy_arch_state = 39;
      'hA8: mealy_arch_state = 40;
      'hAC: mealy_arch_state = 41;
      'hB0: mealy_arch_state = 42;
      'hB4: mealy_arch_state = 43;
      'hB8: mealy_arch_state = 44;
      'hBC: mealy_arch_state = 45;
      'hC0: mealy_arch_state = 46;
      'hC4: mealy_arch_state = 47;
      'hC8: mealy_arch_state = 48;
      'hCC: mealy_arch_state = 49;
      'hD0: mealy_arch_state = 50;
      'hD4: mealy_arch_state = MEALY_SENTINEL;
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
      mealy_state <= (pc0 == r14_init) ? MEALY_RETURN : (pc0 > 'hD0) ? MEALY_SENTINEL : mealy_arch_state(pc0);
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
      // c2hdl: every optimized superstate assigns its successor explicitly
      if(pc == r14_init) idle <= 1;
      case(mealy_state)
    // 00000000: mov r0, #4096
      0 : begin arm_op2 = 32'h00001000; arm_shc = 1'b0; arm_tmp = arm_op2; r0 = arm_tmp;      // 00000004: ldr r1, [pc, #200]
r1 = 32'h12345678;        mealy_state = 1;
 end
    // 00000008: str r1, [r0]
      1 : begin     mealy_state <= 2;
if(!valid) begin arm_ea = r0; addr = arm_ea; valid <= 1; write <= 1; size <= 2; wdata <= r1; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; end end
    // 0000000C: ldr r1, [pc, #196]
      2 : begin r1 = 32'h0000ABCD;        mealy_state = 3;
 end
    // 00000010: str r1, [r0, #4]
      3 : begin     mealy_state <= 4;
if(!valid) begin arm_ea = r0 + 4; addr = arm_ea; valid <= 1; write <= 1; size <= 2; wdata <= r1; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; end end
    // 00000014: ldr r1, [pc, #192]
      4 : begin r1 = 32'h0000FF80;        mealy_state = 5;
 end
    // 00000018: str r1, [r0, #8]
      5 : begin     mealy_state <= 6;
if(!valid) begin arm_ea = r0 + 8; addr = arm_ea; valid <= 1; write <= 1; size <= 2; wdata <= r1; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; end end
    // 0000001C: ldrb r2, [r0]
      6 : begin     mealy_state <= 7;
if(!valid) begin arm_ea = r0; addr = arm_ea; valid <= 1; write <= 0; size <= 0; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; r2 <= {24'b0, rdata_b}; end end
    // 00000020: str r2, [r0, #16]
      7 : begin     mealy_state <= 8;
if(!valid) begin arm_ea = r0 + 16; addr = arm_ea; valid <= 1; write <= 1; size <= 2; wdata <= r2; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; end end
    // 00000024: ldrb r2, [r0, #1]
      8 : begin     mealy_state <= 9;
if(!valid) begin arm_ea = r0 + 1; addr = arm_ea; valid <= 1; write <= 0; size <= 0; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; r2 <= {24'b0, rdata_b}; end end
    // 00000028: str r2, [r0, #20]
      9 : begin     mealy_state <= 10;
if(!valid) begin arm_ea = r0 + 20; addr = arm_ea; valid <= 1; write <= 1; size <= 2; wdata <= r2; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; end end
    // 0000002C: ldrsb r2, [r0, #4]
      10 : begin     mealy_state <= 11;
if(!valid) begin arm_ea = r0 + 4; addr = arm_ea; valid <= 1; write <= 0; size <= 0; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; r2 <= {{24{rdata_b[7]}}, rdata_b}; end end
    // 00000030: str r2, [r0, #24]
      11 : begin     mealy_state <= 12;
if(!valid) begin arm_ea = r0 + 24; addr = arm_ea; valid <= 1; write <= 1; size <= 2; wdata <= r2; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; end end
    // 00000034: ldrsb r2, [r0, #5]
      12 : begin     mealy_state <= 13;
if(!valid) begin arm_ea = r0 + 5; addr = arm_ea; valid <= 1; write <= 0; size <= 0; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; r2 <= {{24{rdata_b[7]}}, rdata_b}; end end
    // 00000038: str r2, [r0, #28]
      13 : begin     mealy_state <= 14;
if(!valid) begin arm_ea = r0 + 28; addr = arm_ea; valid <= 1; write <= 1; size <= 2; wdata <= r2; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; end end
    // 0000003C: ldrsb r2, [r0, #8]
      14 : begin     mealy_state <= 15;
if(!valid) begin arm_ea = r0 + 8; addr = arm_ea; valid <= 1; write <= 0; size <= 0; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; r2 <= {{24{rdata_b[7]}}, rdata_b}; end end
    // 00000040: str r2, [r0, #32]
      15 : begin     mealy_state <= 16;
if(!valid) begin arm_ea = r0 + 32; addr = arm_ea; valid <= 1; write <= 1; size <= 2; wdata <= r2; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; end end
    // 00000044: ldrsb r2, [r0, #9]
      16 : begin     mealy_state <= 17;
if(!valid) begin arm_ea = r0 + 9; addr = arm_ea; valid <= 1; write <= 0; size <= 0; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; r2 <= {{24{rdata_b[7]}}, rdata_b}; end end
    // 00000048: str r2, [r0, #36]
      17 : begin     mealy_state <= 18;
if(!valid) begin arm_ea = r0 + 36; addr = arm_ea; valid <= 1; write <= 1; size <= 2; wdata <= r2; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; end end
    // 0000004C: ldrh r2, [r0, #4]
      18 : begin     mealy_state <= 19;
if(!valid) begin arm_ea = r0 + 4; addr = arm_ea; valid <= 1; write <= 0; size <= 1; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; r2 <= {16'b0, rdata_h}; end end
    // 00000050: str r2, [r0, #40]
      19 : begin     mealy_state <= 20;
if(!valid) begin arm_ea = r0 + 40; addr = arm_ea; valid <= 1; write <= 1; size <= 2; wdata <= r2; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; end end
    // 00000054: ldrsh r2, [r0, #4]
      20 : begin     mealy_state <= 21;
if(!valid) begin arm_ea = r0 + 4; addr = arm_ea; valid <= 1; write <= 0; size <= 1; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; r2 <= {{16{rdata_h[15]}}, rdata_h}; end end
    // 00000058: str r2, [r0, #44]
      21 : begin     mealy_state <= 22;
if(!valid) begin arm_ea = r0 + 44; addr = arm_ea; valid <= 1; write <= 1; size <= 2; wdata <= r2; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; end end
    // 0000005C: ldrsh r2, [r0, #8]
      22 : begin     mealy_state <= 23;
if(!valid) begin arm_ea = r0 + 8; addr = arm_ea; valid <= 1; write <= 0; size <= 1; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; r2 <= {{16{rdata_h[15]}}, rdata_h}; end end
    // 00000060: str r2, [r0, #48]
      23 : begin     mealy_state <= 24;
if(!valid) begin arm_ea = r0 + 48; addr = arm_ea; valid <= 1; write <= 1; size <= 2; wdata <= r2; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; end end
    // 00000064: mov r3, #170
      24 : begin arm_op2 = 32'h000000AA; arm_shc = sr_c; arm_tmp = arm_op2; r3 = arm_tmp;        mealy_state = 25;
 end
    // 00000068: strb r3, [r0]
      25 : begin     mealy_state <= 26;
if(!valid) begin arm_ea = r0; addr = arm_ea; valid <= 1; write <= 1; size <= 0; wdata <= r3; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; end end
    // 0000006C: mov r3, #187
      26 : begin arm_op2 = 32'h000000BB; arm_shc = sr_c; arm_tmp = arm_op2; r3 = arm_tmp;        mealy_state = 27;
 end
    // 00000070: strh r3, [r0, #2]
      27 : begin     mealy_state <= 28;
if(!valid) begin arm_ea = r0 + 2; addr = arm_ea; valid <= 1; write <= 1; size <= 1; wdata <= r3; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; end end
    // 00000074: ldr r2, [r0]
      28 : begin     mealy_state <= 29;
if(!valid) begin arm_ea = r0; addr = arm_ea; valid <= 1; write <= 0; size <= 2; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; r2 <= rdata_w; end end
    // 00000078: str r2, [r0, #52]
      29 : begin     mealy_state <= 30;
if(!valid) begin arm_ea = r0 + 52; addr = arm_ea; valid <= 1; write <= 1; size <= 2; wdata <= r2; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; end end
    // 0000007C: add r4, r0, #0
      30 : begin arm_op1 = r0; arm_op2 = 32'h00000000; arm_shc = sr_c; arm_wide = {1'b0, arm_op1} + {1'b0, arm_op2}; arm_tmp = arm_wide[31:0]; r4 = arm_tmp;        mealy_state = 31;
 end
    // 00000080: ldr r2, [r4, #8]!
      31 : begin     mealy_state <= 32;
if(!valid) begin arm_ea = r4 + 8; addr = arm_ea; valid <= 1; write <= 0; size <= 2; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; r2 <= rdata_w; r4 <= arm_ea; end end
    // 00000084: str r2, [r0, #56]
      32 : begin     mealy_state <= 33;
if(!valid) begin arm_ea = r0 + 56; addr = arm_ea; valid <= 1; write <= 1; size <= 2; wdata <= r2; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; end end
    // 00000088: str r4, [r0, #60]
      33 : begin     mealy_state <= 34;
if(!valid) begin arm_ea = r0 + 60; addr = arm_ea; valid <= 1; write <= 1; size <= 2; wdata <= r4; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; end end
    // 0000008C: add r4, r0, #4
      34 : begin arm_op1 = r0; arm_op2 = 32'h00000004; arm_shc = sr_c; arm_wide = {1'b0, arm_op1} + {1'b0, arm_op2}; arm_tmp = arm_wide[31:0]; r4 = arm_tmp;        mealy_state = 35;
 end
    // 00000090: ldr r2, [r4], #4
      35 : begin     mealy_state <= 36;
if(!valid) begin arm_ea = r4; arm_wb = r4 + 4; addr = arm_ea; valid <= 1; write <= 0; size <= 2; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; r2 <= rdata_w; r4 <= arm_wb; end end
    // 00000094: str r2, [r0, #64]
      36 : begin     mealy_state <= 37;
if(!valid) begin arm_ea = r0 + 64; addr = arm_ea; valid <= 1; write <= 1; size <= 2; wdata <= r2; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; end end
    // 00000098: str r4, [r0, #68]
      37 : begin     mealy_state <= 38;
if(!valid) begin arm_ea = r0 + 68; addr = arm_ea; valid <= 1; write <= 1; size <= 2; wdata <= r4; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; end end
    // 0000009C: add r5, r0, #128
      38 : begin arm_op1 = r0; arm_op2 = 32'h00000080; arm_shc = sr_c; arm_wide = {1'b0, arm_op1} + {1'b0, arm_op2}; arm_tmp = arm_wide[31:0]; r5 = arm_tmp;      // 000000A0: mov r3, #17
arm_op2 = 32'h00000011; arm_shc = sr_c; arm_tmp = arm_op2; r3 = arm_tmp;        mealy_state = 39;
 end
    // 000000A4: strb r3, [r5], #1
      39 : begin     mealy_state <= 40;
if(!valid) begin arm_ea = r5; arm_wb = r5 + 1; addr = arm_ea; valid <= 1; write <= 1; size <= 0; wdata <= r3; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; r5 <= arm_wb; end end
    // 000000A8: mov r3, #34
      40 : begin arm_op2 = 32'h00000022; arm_shc = sr_c; arm_tmp = arm_op2; r3 = arm_tmp;        mealy_state = 41;
 end
    // 000000AC: strb r3, [r5], #1
      41 : begin     mealy_state <= 42;
if(!valid) begin arm_ea = r5; arm_wb = r5 + 1; addr = arm_ea; valid <= 1; write <= 1; size <= 0; wdata <= r3; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; r5 <= arm_wb; end end
    // 000000B0: mov r3, #51
      42 : begin arm_op2 = 32'h00000033; arm_shc = sr_c; arm_tmp = arm_op2; r3 = arm_tmp;        mealy_state = 43;
 end
    // 000000B4: strb r3, [r5], #1
      43 : begin     mealy_state <= 44;
if(!valid) begin arm_ea = r5; arm_wb = r5 + 1; addr = arm_ea; valid <= 1; write <= 1; size <= 0; wdata <= r3; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; r5 <= arm_wb; end end
    // 000000B8: mov r3, #68
      44 : begin arm_op2 = 32'h00000044; arm_shc = sr_c; arm_tmp = arm_op2; r3 = arm_tmp;        mealy_state = 45;
 end
    // 000000BC: strb r3, [r5], #1
      45 : begin     mealy_state <= 46;
if(!valid) begin arm_ea = r5; arm_wb = r5 + 1; addr = arm_ea; valid <= 1; write <= 1; size <= 0; wdata <= r3; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; r5 <= arm_wb; end end
    // 000000C0: ldr r2, [r0, #128]
      46 : begin     mealy_state <= 47;
if(!valid) begin arm_ea = r0 + 128; addr = arm_ea; valid <= 1; write <= 0; size <= 2; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; r2 <= rdata_w; end end
    // 000000C4: str r2, [r0, #72]
      47 : begin     mealy_state <= 48;
if(!valid) begin arm_ea = r0 + 72; addr = arm_ea; valid <= 1; write <= 1; size <= 2; wdata <= r2; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; end end
    // 000000C8: sub r2, r5, r0
      48 : begin arm_op1 = r5; arm_op2 = r0; arm_shc = sr_c; arm_wide = {1'b0, arm_op1} - {1'b0, arm_op2}; arm_tmp = arm_wide[31:0]; r2 = arm_tmp;        mealy_state = 49;
 end
    // 000000CC: str r2, [r0, #76]
      49 : begin     mealy_state <= 50;
if(!valid) begin arm_ea = r0 + 76; addr = arm_ea; valid <= 1; write <= 1; size <= 2; wdata <= r2; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; end end
    // 000000D0: bx lr
      50 : begin     mealy_state <= MEALY_SENTINEL;
mealy_state <= mealy_arch_state(r14);   end
        default : mealy_state <= mealy_state;
      endcase
    end
  end
end
endmodule
