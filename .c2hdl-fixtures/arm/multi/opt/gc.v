module fx (clk, rstb, setb, idle, pc, pc0, addr, size, valid, write, wdata, rdata, ready, r0_init, r1_init, r2_init, r3_init, r4_init, r5_init, r6_init, r7_init, r9_init, r10_init, r13_init, r14_init);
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
localparam integer MEALY_STATE_BITS = 6;
localparam [MEALY_STATE_BITS-1:0] MEALY_SENTINEL = 53;
localparam [MEALY_STATE_BITS-1:0] MEALY_RETURN = 54;
reg [MEALY_STATE_BITS-1:0] mealy_state;
function [8:0] mealy_state_arch;
  input [MEALY_STATE_BITS-1:0] value;
  begin
    case(value)
      0: mealy_state_arch = 'h0;
      1: mealy_state_arch = 'h18;
      2: mealy_state_arch = 'h1C;
      3: mealy_state_arch = 'h20;
      4: mealy_state_arch = 'h24;
      5: mealy_state_arch = 'h28;
      6: mealy_state_arch = 'h2C;
      7: mealy_state_arch = 'h30;
      8: mealy_state_arch = 'h34;
      9: mealy_state_arch = 'h40;
      10: mealy_state_arch = 'h44;
      11: mealy_state_arch = 'h48;
      12: mealy_state_arch = 'h4C;
      13: mealy_state_arch = 'h50;
      14: mealy_state_arch = 'h54;
      15: mealy_state_arch = 'h58;
      16: mealy_state_arch = 'h64;
      17: mealy_state_arch = 'h68;
      18: mealy_state_arch = 'h6C;
      19: mealy_state_arch = 'h70;
      20: mealy_state_arch = 'h74;
      21: mealy_state_arch = 'h78;
      22: mealy_state_arch = 'h80;
      23: mealy_state_arch = 'h84;
      24: mealy_state_arch = 'h88;
      25: mealy_state_arch = 'h8C;
      26: mealy_state_arch = 'h90;
      27: mealy_state_arch = 'h94;
      28: mealy_state_arch = 'h98;
      29: mealy_state_arch = 'h9C;
      30: mealy_state_arch = 'hA0;
      31: mealy_state_arch = 'hA4;
      32: mealy_state_arch = 'hAC;
      33: mealy_state_arch = 'hB0;
      34: mealy_state_arch = 'hB4;
      35: mealy_state_arch = 'hB8;
      36: mealy_state_arch = 'hBC;
      37: mealy_state_arch = 'hC0;
      38: mealy_state_arch = 'hC4;
      39: mealy_state_arch = 'hC8;
      40: mealy_state_arch = 'hCC;
      41: mealy_state_arch = 'hD0;
      42: mealy_state_arch = 'hD4;
      43: mealy_state_arch = 'hD8;
      44: mealy_state_arch = 'hDC;
      45: mealy_state_arch = 'hE0;
      46: mealy_state_arch = 'hE4;
      47: mealy_state_arch = 'hE8;
      48: mealy_state_arch = 'hEC;
      49: mealy_state_arch = 'hF0;
      50: mealy_state_arch = 'hF4;
      51: mealy_state_arch = 'hF8;
      52: mealy_state_arch = 'hFC;
      MEALY_SENTINEL: mealy_state_arch = 'h100;
      MEALY_RETURN: mealy_state_arch = r14_init;
      default: mealy_state_arch = 'h100;
    endcase
  end
endfunction
assign pc = mealy_state_arch(mealy_state);
function [MEALY_STATE_BITS-1:0] mealy_arch_state;
  input [8:0] value;
  begin
    case(value)
      'h0: mealy_arch_state = 0;
      'h18: mealy_arch_state = 1;
      'h1C: mealy_arch_state = 2;
      'h20: mealy_arch_state = 3;
      'h24: mealy_arch_state = 4;
      'h28: mealy_arch_state = 5;
      'h2C: mealy_arch_state = 6;
      'h30: mealy_arch_state = 7;
      'h34: mealy_arch_state = 8;
      'h40: mealy_arch_state = 9;
      'h44: mealy_arch_state = 10;
      'h48: mealy_arch_state = 11;
      'h4C: mealy_arch_state = 12;
      'h50: mealy_arch_state = 13;
      'h54: mealy_arch_state = 14;
      'h58: mealy_arch_state = 15;
      'h64: mealy_arch_state = 16;
      'h68: mealy_arch_state = 17;
      'h6C: mealy_arch_state = 18;
      'h70: mealy_arch_state = 19;
      'h74: mealy_arch_state = 20;
      'h78: mealy_arch_state = 21;
      'h80: mealy_arch_state = 22;
      'h84: mealy_arch_state = 23;
      'h88: mealy_arch_state = 24;
      'h8C: mealy_arch_state = 25;
      'h90: mealy_arch_state = 26;
      'h94: mealy_arch_state = 27;
      'h98: mealy_arch_state = 28;
      'h9C: mealy_arch_state = 29;
      'hA0: mealy_arch_state = 30;
      'hA4: mealy_arch_state = 31;
      'hAC: mealy_arch_state = 32;
      'hB0: mealy_arch_state = 33;
      'hB4: mealy_arch_state = 34;
      'hB8: mealy_arch_state = 35;
      'hBC: mealy_arch_state = 36;
      'hC0: mealy_arch_state = 37;
      'hC4: mealy_arch_state = 38;
      'hC8: mealy_arch_state = 39;
      'hCC: mealy_arch_state = 40;
      'hD0: mealy_arch_state = 41;
      'hD4: mealy_arch_state = 42;
      'hD8: mealy_arch_state = 43;
      'hDC: mealy_arch_state = 44;
      'hE0: mealy_arch_state = 45;
      'hE4: mealy_arch_state = 46;
      'hE8: mealy_arch_state = 47;
      'hEC: mealy_arch_state = 48;
      'hF0: mealy_arch_state = 49;
      'hF4: mealy_arch_state = 50;
      'hF8: mealy_arch_state = 51;
      'hFC: mealy_arch_state = 52;
      'h100: mealy_arch_state = MEALY_SENTINEL;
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
      mealy_state <= (pc0 == r14_init) ? MEALY_RETURN : (pc0 > 'hFC) ? MEALY_SENTINEL : mealy_arch_state(pc0);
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
      // c2hdl: every optimized superstate assigns its successor explicitly
      if(pc == r14_init) idle <= 1;
      case(mealy_state)
    // 00000000: mov sl, lr
      0 : begin arm_op2 = r14; arm_shc = sr_c; arm_tmp = arm_op2; r10 = arm_tmp;      // 00000004: mov r0, #4096
arm_op2 = 32'h00001000; arm_shc = 1'b0; arm_tmp = arm_op2; r0 = arm_tmp;      // 00000008: add r1, r0, #32
arm_op1 = r0; arm_op2 = 32'h00000020; arm_shc = sr_c; arm_wide = {1'b0, arm_op1} + {1'b0, arm_op2}; arm_tmp = arm_wide[31:0]; r1 = arm_tmp;      // 0000000C: mov r2, #1
arm_op2 = 32'h00000001; arm_shc = sr_c; arm_tmp = arm_op2; r2 = arm_tmp;      // 00000010: mov r3, #2
arm_op2 = 32'h00000002; arm_shc = sr_c; arm_tmp = arm_op2; r3 = arm_tmp;      // 00000014: mov r4, #3
arm_op2 = 32'h00000003; arm_shc = sr_c; arm_tmp = arm_op2; r4 = arm_tmp;        mealy_state = 1;
 end
    // 00000018: stmia r1!, {r2, r3, r4}
      1 : begin case(msp_step)
  0: begin mealy_state <= mealy_state; if(!valid) begin arm_ea = r1 + 0; arm_wb = r1 + 12; addr = arm_ea; valid <= 1; write <= 1; size <= 2; wdata <= r2; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; msp_step <= 4'd1; mealy_state <= mealy_state;  end end
  1: begin mealy_state <= mealy_state; if(!valid) begin addr = arm_ea + 4; valid <= 1; write <= 1; size <= 2; wdata <= r3; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; msp_step <= 4'd2; mealy_state <= mealy_state;  end end
  2: begin mealy_state <= mealy_state; if(!valid) begin addr = arm_ea + 8; valid <= 1; write <= 1; size <= 2; wdata <= r4; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; r1 <= arm_wb; msp_step <= 4'd0; mealy_state <= 2;  end end
  default: begin mealy_state <= mealy_state; end
 endcase end
    // 0000001C: str r1, [r0]
      2 : begin     mealy_state <= 3;
if(!valid) begin arm_ea = r0; addr = arm_ea; valid <= 1; write <= 1; size <= 2; wdata <= r1; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; end end
    // 00000020: sub r1, r1, #12
      3 : begin arm_op1 = r1; arm_op2 = 32'h0000000C; arm_shc = sr_c; arm_wide = {1'b0, arm_op1} - {1'b0, arm_op2}; arm_tmp = arm_wide[31:0]; r1 = arm_tmp;        mealy_state = 4;
 end
    // 00000024: ldm r1, {r5, r6, r7}
      4 : begin case(msp_step)
  0: begin mealy_state <= mealy_state; if(!valid) begin arm_ea = r1 + 0; arm_wb = r1 + 12; addr = arm_ea; valid <= 1; write <= 0; size <= 2; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; r5 <= rdata_w; msp_step <= 4'd1; mealy_state <= mealy_state;  end end
  1: begin mealy_state <= mealy_state; if(!valid) begin addr = arm_ea + 4; valid <= 1; write <= 0; size <= 2; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; r6 <= rdata_w; msp_step <= 4'd2; mealy_state <= mealy_state;  end end
  2: begin mealy_state <= mealy_state; if(!valid) begin addr = arm_ea + 8; valid <= 1; write <= 0; size <= 2; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; r7 <= rdata_w; msp_step <= 4'd0; mealy_state <= 5;  end end
  default: begin mealy_state <= mealy_state; end
 endcase end
    // 00000028: str r5, [r0, #4]
      5 : begin     mealy_state <= 6;
if(!valid) begin arm_ea = r0 + 4; addr = arm_ea; valid <= 1; write <= 1; size <= 2; wdata <= r5; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; end end
    // 0000002C: str r6, [r0, #8]
      6 : begin     mealy_state <= 7;
if(!valid) begin arm_ea = r0 + 8; addr = arm_ea; valid <= 1; write <= 1; size <= 2; wdata <= r6; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; end end
    // 00000030: str r7, [r0, #12]
      7 : begin     mealy_state <= 8;
if(!valid) begin arm_ea = r0 + 12; addr = arm_ea; valid <= 1; write <= 1; size <= 2; wdata <= r7; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; end end
    // 00000034: add r1, r0, #96
      8 : begin arm_op1 = r0; arm_op2 = 32'h00000060; arm_shc = sr_c; arm_wide = {1'b0, arm_op1} + {1'b0, arm_op2}; arm_tmp = arm_wide[31:0]; r1 = arm_tmp;      // 00000038: mov r2, #170
arm_op2 = 32'h000000AA; arm_shc = sr_c; arm_tmp = arm_op2; r2 = arm_tmp;      // 0000003C: mov r3, #187
arm_op2 = 32'h000000BB; arm_shc = sr_c; arm_tmp = arm_op2; r3 = arm_tmp;        mealy_state = 9;
 end
    // 00000040: stmdb r1!, {r2, r3}
      9 : begin case(msp_step)
  0: begin mealy_state <= mealy_state; if(!valid) begin arm_ea = r1 - 8; arm_wb = r1 - 8; addr = arm_ea; valid <= 1; write <= 1; size <= 2; wdata <= r2; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; msp_step <= 4'd1; mealy_state <= mealy_state;  end end
  1: begin mealy_state <= mealy_state; if(!valid) begin addr = arm_ea + 4; valid <= 1; write <= 1; size <= 2; wdata <= r3; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; r1 <= arm_wb; msp_step <= 4'd0; mealy_state <= 10;  end end
  default: begin mealy_state <= mealy_state; end
 endcase end
    // 00000044: str r1, [r0, #16]
      10 : begin     mealy_state <= 11;
if(!valid) begin arm_ea = r0 + 16; addr = arm_ea; valid <= 1; write <= 1; size <= 2; wdata <= r1; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; end end
    // 00000048: ldr r5, [r0, #88]
      11 : begin     mealy_state <= 12;
if(!valid) begin arm_ea = r0 + 88; addr = arm_ea; valid <= 1; write <= 0; size <= 2; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; r5 <= rdata_w; end end
    // 0000004C: str r5, [r0, #20]
      12 : begin     mealy_state <= 13;
if(!valid) begin arm_ea = r0 + 20; addr = arm_ea; valid <= 1; write <= 1; size <= 2; wdata <= r5; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; end end
    // 00000050: ldr r5, [r0, #92]
      13 : begin     mealy_state <= 14;
if(!valid) begin arm_ea = r0 + 92; addr = arm_ea; valid <= 1; write <= 0; size <= 2; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; r5 <= rdata_w; end end
    // 00000054: str r5, [r0, #24]
      14 : begin     mealy_state <= 15;
if(!valid) begin arm_ea = r0 + 24; addr = arm_ea; valid <= 1; write <= 1; size <= 2; wdata <= r5; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; end end
    // 00000058: add r9, r0, #256
      15 : begin arm_op1 = r0; arm_op2 = 32'h00000100; arm_shc = 1'b0; arm_wide = {1'b0, arm_op1} + {1'b0, arm_op2}; arm_tmp = arm_wide[31:0]; r9 = arm_tmp;      // 0000005C: mov sp, r9
arm_op2 = r9; arm_shc = sr_c; arm_tmp = arm_op2; r13 = arm_tmp;      // 00000060: mov r2, #85
arm_op2 = 32'h00000055; arm_shc = sr_c; arm_tmp = arm_op2; r2 = arm_tmp;        mealy_state = 16;
 end
    // 00000064: push {r2, lr}
      16 : begin case(msp_step)
  0: begin mealy_state <= mealy_state; if(!valid) begin arm_ea = r13 - 8; arm_wb = r13 - 8; addr = arm_ea; valid <= 1; write <= 1; size <= 2; wdata <= r2; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; msp_step <= 4'd1; mealy_state <= mealy_state;  end end
  1: begin mealy_state <= mealy_state; if(!valid) begin addr = arm_ea + 4; valid <= 1; write <= 1; size <= 2; wdata <= r14; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; r13 <= arm_wb; msp_step <= 4'd0; mealy_state <= 17;  end end
  default: begin mealy_state <= mealy_state; end
 endcase end
    // 00000068: pop {r5, r6}
      17 : begin case(msp_step)
  0: begin mealy_state <= mealy_state; if(!valid) begin arm_ea = r13 + 0; arm_wb = r13 + 8; addr = arm_ea; valid <= 1; write <= 0; size <= 2; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; r5 <= rdata_w; msp_step <= 4'd1; mealy_state <= mealy_state;  end end
  1: begin mealy_state <= mealy_state; if(!valid) begin addr = arm_ea + 4; valid <= 1; write <= 0; size <= 2; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; r6 <= rdata_w; r13 <= arm_wb; msp_step <= 4'd0; mealy_state <= 18;  end end
  default: begin mealy_state <= mealy_state; end
 endcase end
    // 0000006C: str r5, [r0, #28]
      18 : begin     mealy_state <= 19;
if(!valid) begin arm_ea = r0 + 28; addr = arm_ea; valid <= 1; write <= 1; size <= 2; wdata <= r5; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; end end
    // 00000070: sub r5, sp, r9
      19 : begin arm_op1 = r13; arm_op2 = r9; arm_shc = sr_c; arm_wide = {1'b0, arm_op1} - {1'b0, arm_op2}; arm_tmp = arm_wide[31:0]; r5 = arm_tmp;        mealy_state = 20;
 end
    // 00000074: str r5, [r0, #32]
      20 : begin     mealy_state <= 21;
if(!valid) begin arm_ea = r0 + 32; addr = arm_ea; valid <= 1; write <= 1; size <= 2; wdata <= r5; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; end end
    // 00000078: mov r1, #0
      21 : begin arm_op2 = 32'h00000000; arm_shc = sr_c; arm_tmp = arm_op2; r1 = arm_tmp;      // 0000007C: mov r2, #3
arm_op2 = 32'h00000003; arm_shc = sr_c; arm_tmp = arm_op2; r2 = arm_tmp;        mealy_state = 22;
 end
    // 00000080: bl 0xb8 <outer>
      22 : begin     mealy_state <= 23;
mealy_state <= 35;  r14 <= pc + 4;  end
    // 00000084: str r1, [r0, #36]
      23 : begin     mealy_state <= 24;
if(!valid) begin arm_ea = r0 + 36; addr = arm_ea; valid <= 1; write <= 1; size <= 2; wdata <= r1; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; end end
    // 00000088: mov r2, #5
      24 : begin arm_op2 = 32'h00000005; arm_shc = sr_c; arm_tmp = arm_op2; r2 = arm_tmp;        mealy_state = 25;
 end
    // 0000008C: bl 0xd0 <fact>
      25 : begin     mealy_state <= 26;
mealy_state <= 41;  r14 <= pc + 4;  end
    // 00000090: str r2, [r0, #40]
      26 : begin     mealy_state <= 27;
if(!valid) begin arm_ea = r0 + 40; addr = arm_ea; valid <= 1; write <= 1; size <= 2; wdata <= r2; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; end end
    // 00000094: mov r1, #7
      27 : begin arm_op2 = 32'h00000007; arm_shc = sr_c; arm_tmp = arm_op2; r1 = arm_tmp;        mealy_state = 28;
 end
    // 00000098: bl 0xf8 <via_reg>
      28 : begin     mealy_state <= 29;
mealy_state <= 51;  r14 <= pc + 4;  end
    // 0000009C: str r1, [r0, #44]
      29 : begin     mealy_state <= 30;
if(!valid) begin arm_ea = r0 + 44; addr = arm_ea; valid <= 1; write <= 1; size <= 2; wdata <= r1; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; end end
    // 000000A0: mov r3, pc
      30 : begin     mealy_state <= 31;
arm_op2 = (pc + 8); arm_shc = sr_c; arm_tmp = arm_op2; r3 <= arm_tmp;  end
    // 000000A4: ldr r4, [pc, #84]
      31 : begin r4 = 32'h000000A0;      // 000000A8: sub r3, r3, r4
arm_op1 = r3; arm_op2 = r4; arm_shc = sr_c; arm_wide = {1'b0, arm_op1} - {1'b0, arm_op2}; arm_tmp = arm_wide[31:0]; r3 = arm_tmp;        mealy_state = 32;
 end
    // 000000AC: str r3, [r0, #48]
      32 : begin     mealy_state <= 33;
if(!valid) begin arm_ea = r0 + 48; addr = arm_ea; valid <= 1; write <= 1; size <= 2; wdata <= r3; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; end end
    // 000000B0: mov lr, sl
      33 : begin arm_op2 = r10; arm_shc = sr_c; arm_tmp = arm_op2; r14 = arm_tmp;        mealy_state = 34;
 end
    // 000000B4: bx lr
      34 : begin     mealy_state <= 35;
mealy_state <= mealy_arch_state(r14);   end
    // 000000B8: push {lr}
      35 : begin     mealy_state <= 36;
if(!valid) begin arm_ea = r13 - 4; arm_wb = r13 - 4; addr = arm_ea; valid <= 1; write <= 1; size <= 2; wdata <= r14; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; r13 <= arm_wb; mealy_state <= 36;  end end
    // 000000BC: add r1, r1, #1
      36 : begin arm_op1 = r1; arm_op2 = 32'h00000001; arm_shc = sr_c; arm_wide = {1'b0, arm_op1} + {1'b0, arm_op2}; arm_tmp = arm_wide[31:0]; r1 = arm_tmp;        mealy_state = 37;
 end
    // 000000C0: bl 0xc8 <inner>
      37 : begin     mealy_state <= 38;
mealy_state <= 39;  r14 <= pc + 4;  end
    // 000000C4: pop {pc}
      38 : begin     mealy_state <= 39;
if(!valid) begin arm_ea = r13 + 0; arm_wb = r13 + 4; addr = arm_ea; valid <= 1; write <= 0; size <= 2; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; mealy_state <= mealy_arch_state(rdata_w);  r13 <= arm_wb; end end
    // 000000C8: add r1, r1, r2
      39 : begin arm_op1 = r1; arm_op2 = r2; arm_shc = sr_c; arm_wide = {1'b0, arm_op1} + {1'b0, arm_op2}; arm_tmp = arm_wide[31:0]; r1 = arm_tmp;        mealy_state = 40;
 end
    // 000000CC: bx lr
      40 : begin     mealy_state <= 41;
mealy_state <= mealy_arch_state(r14);   end
    // 000000D0: cmp r2, #1
      41 : begin arm_op1 = r2; arm_op2 = 32'h00000001; arm_shc = sr_c; arm_wide = {1'b0, arm_op1} - {1'b0, arm_op2}; arm_tmp = arm_wide[31:0]; sr_c = (arm_wide[32] == 1'b0); sr_v = (arm_op1[31] != arm_op2[31]) && (arm_tmp[31] != arm_op1[31]); sr_n = arm_tmp[31]; sr_z = (arm_tmp == 32'd0);        mealy_state = 42;
 end
    // 000000D4: ble 0xf0 <fact_done>
      42 : begin     mealy_state <= 43;
if((sr_z || (sr_n != sr_v))) begin mealy_state <= 49;   end end
    // 000000D8: push {r2, lr}
      43 : begin case(msp_step)
  0: begin mealy_state <= mealy_state; if(!valid) begin arm_ea = r13 - 8; arm_wb = r13 - 8; addr = arm_ea; valid <= 1; write <= 1; size <= 2; wdata <= r2; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; msp_step <= 4'd1; mealy_state <= mealy_state;  end end
  1: begin mealy_state <= mealy_state; if(!valid) begin addr = arm_ea + 4; valid <= 1; write <= 1; size <= 2; wdata <= r14; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; r13 <= arm_wb; msp_step <= 4'd0; mealy_state <= 44;  end end
  default: begin mealy_state <= mealy_state; end
 endcase end
    // 000000DC: sub r2, r2, #1
      44 : begin arm_op1 = r2; arm_op2 = 32'h00000001; arm_shc = sr_c; arm_wide = {1'b0, arm_op1} - {1'b0, arm_op2}; arm_tmp = arm_wide[31:0]; r2 = arm_tmp;        mealy_state = 45;
 end
    // 000000E0: bl 0xd0 <fact>
      45 : begin     mealy_state <= 46;
mealy_state <= 41;  r14 <= pc + 4;  end
    // 000000E4: pop {r3, lr}
      46 : begin case(msp_step)
  0: begin mealy_state <= mealy_state; if(!valid) begin arm_ea = r13 + 0; arm_wb = r13 + 8; addr = arm_ea; valid <= 1; write <= 0; size <= 2; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; r3 <= rdata_w; msp_step <= 4'd1; mealy_state <= mealy_state;  end end
  1: begin mealy_state <= mealy_state; if(!valid) begin addr = arm_ea + 4; valid <= 1; write <= 0; size <= 2; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; r14 <= rdata_w; r13 <= arm_wb; msp_step <= 4'd0; mealy_state <= 47;  end end
  default: begin mealy_state <= mealy_state; end
 endcase end
    // 000000E8: mul r2, r3, r2
      47 : begin arm_tmp = r3 * r2; r2 = arm_tmp;        mealy_state = 48;
 end
    // 000000EC: bx lr
      48 : begin     mealy_state <= 49;
mealy_state <= mealy_arch_state(r14);   end
    // 000000F0: mov r2, #1
      49 : begin arm_op2 = 32'h00000001; arm_shc = sr_c; arm_tmp = arm_op2; r2 = arm_tmp;        mealy_state = 50;
 end
    // 000000F4: bx lr
      50 : begin     mealy_state <= 51;
mealy_state <= mealy_arch_state(r14);   end
    // 000000F8: add r1, r1, r1
      51 : begin arm_op1 = r1; arm_op2 = r1; arm_shc = sr_c; arm_wide = {1'b0, arm_op1} + {1'b0, arm_op2}; arm_tmp = arm_wide[31:0]; r1 = arm_tmp;        mealy_state = 52;
 end
    // 000000FC: bx lr
      52 : begin     mealy_state <= MEALY_SENTINEL;
mealy_state <= mealy_arch_state(r14);   end
        default : mealy_state <= mealy_state;
      endcase
    end
  end
end
endmodule
