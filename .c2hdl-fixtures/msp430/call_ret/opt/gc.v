module fx (clk, rstb, setb, idle, pc, pc0, addr, size, valid, write, wdata, rdata, ready, r1_init, r4_init, r5_init, r12_init, r13_init, r14_init, r15_init, msp_ret_init, msp_tmp_init, msp_entry_init);
input clk, rstb;
input setb;
output reg idle;
output wire [7:0] pc;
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
localparam integer MEALY_STATE_BITS = 6;
localparam [MEALY_STATE_BITS-1:0] MEALY_SENTINEL = 43;
localparam [MEALY_STATE_BITS-1:0] MEALY_RETURN = 44;
reg [MEALY_STATE_BITS-1:0] mealy_state;
function [7:0] mealy_state_arch;
  input [MEALY_STATE_BITS-1:0] value;
  begin
    case(value)
      0: mealy_state_arch = 'h0;
      1: mealy_state_arch = 'hA;
      2: mealy_state_arch = 'hE;
      3: mealy_state_arch = 'h12;
      4: mealy_state_arch = 'h1A;
      5: mealy_state_arch = 'h1E;
      6: mealy_state_arch = 'h22;
      7: mealy_state_arch = 'h26;
      8: mealy_state_arch = 'h2A;
      9: mealy_state_arch = 'h2E;
      10: mealy_state_arch = 'h32;
      11: mealy_state_arch = 'h34;
      12: mealy_state_arch = 'h36;
      13: mealy_state_arch = 'h38;
      14: mealy_state_arch = 'h3A;
      15: mealy_state_arch = 'h3C;
      16: mealy_state_arch = 'h40;
      17: mealy_state_arch = 'h42;
      18: mealy_state_arch = 'h46;
      19: mealy_state_arch = 'h48;
      20: mealy_state_arch = 'h4A;
      21: mealy_state_arch = 'h4C;
      22: mealy_state_arch = 'h50;
      23: mealy_state_arch = 'h52;
      24: mealy_state_arch = 'h54;
      25: mealy_state_arch = 'h58;
      26: mealy_state_arch = 'h5A;
      27: mealy_state_arch = 'h5C;
      28: mealy_state_arch = 'h5E;
      29: mealy_state_arch = 'h60;
      30: mealy_state_arch = 'h64;
      31: mealy_state_arch = 'h66;
      32: mealy_state_arch = 'h68;
      33: mealy_state_arch = 'h6C;
      34: mealy_state_arch = 'h6E;
      35: mealy_state_arch = 'h70;
      36: mealy_state_arch = 'h72;
      37: mealy_state_arch = 'h74;
      38: mealy_state_arch = 'h76;
      39: mealy_state_arch = 'h7A;
      40: mealy_state_arch = 'h7C;
      41: mealy_state_arch = 'h7E;
      42: mealy_state_arch = 'h82;
      MEALY_SENTINEL: mealy_state_arch = 'h84;
      MEALY_RETURN: mealy_state_arch = msp_entry_init;
      default: mealy_state_arch = 'h84;
    endcase
  end
endfunction
assign pc = mealy_state_arch(mealy_state);
function [MEALY_STATE_BITS-1:0] mealy_arch_state;
  input [7:0] value;
  begin
    case(value)
      'h0: mealy_arch_state = 0;
      'hA: mealy_arch_state = 1;
      'hE: mealy_arch_state = 2;
      'h12: mealy_arch_state = 3;
      'h1A: mealy_arch_state = 4;
      'h1E: mealy_arch_state = 5;
      'h22: mealy_arch_state = 6;
      'h26: mealy_arch_state = 7;
      'h2A: mealy_arch_state = 8;
      'h2E: mealy_arch_state = 9;
      'h32: mealy_arch_state = 10;
      'h34: mealy_arch_state = 11;
      'h36: mealy_arch_state = 12;
      'h38: mealy_arch_state = 13;
      'h3A: mealy_arch_state = 14;
      'h3C: mealy_arch_state = 15;
      'h40: mealy_arch_state = 16;
      'h42: mealy_arch_state = 17;
      'h46: mealy_arch_state = 18;
      'h48: mealy_arch_state = 19;
      'h4A: mealy_arch_state = 20;
      'h4C: mealy_arch_state = 21;
      'h50: mealy_arch_state = 22;
      'h52: mealy_arch_state = 23;
      'h54: mealy_arch_state = 24;
      'h58: mealy_arch_state = 25;
      'h5A: mealy_arch_state = 26;
      'h5C: mealy_arch_state = 27;
      'h5E: mealy_arch_state = 28;
      'h60: mealy_arch_state = 29;
      'h64: mealy_arch_state = 30;
      'h66: mealy_arch_state = 31;
      'h68: mealy_arch_state = 32;
      'h6C: mealy_arch_state = 33;
      'h6E: mealy_arch_state = 34;
      'h70: mealy_arch_state = 35;
      'h72: mealy_arch_state = 36;
      'h74: mealy_arch_state = 37;
      'h76: mealy_arch_state = 38;
      'h7A: mealy_arch_state = 39;
      'h7C: mealy_arch_state = 40;
      'h7E: mealy_arch_state = 41;
      'h82: mealy_arch_state = 42;
      'h84: mealy_arch_state = MEALY_SENTINEL;
      default: mealy_arch_state = MEALY_SENTINEL;
    endcase
  end
endfunction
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
    mealy_state <= 0;
  end
  else begin
    zero <= 16'd0;
    if(!setb) begin
      mealy_state <= (pc0 == msp_entry_init) ? MEALY_RETURN : (pc0 > 'h82) ? MEALY_SENTINEL : mealy_arch_state(pc0);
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
      // c2hdl: every optimized superstate assigns its successor explicitly
      if(pc == msp_entry_init) idle <= 1;
      case(mealy_state)
    // 00000000: mov
      0 : begin r15 = r1;     // 00000002: mov
r5 = 16'h1010;     // 00000006: mov
r12 = 16'h0006;       mealy_state = 1;
 end
    // 0000000A: call
      1 : begin     mealy_state <= 2;
if(!valid) begin r1 <= r1 - 2; addr = $signed(r1) - $signed(2); valid <= 1; write <= 1; size <= 2; wdata <= pc + 4; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; mealy_state <= 11;  end end
    // 0000000E: mov
      2 : begin     mealy_state <= 3;
if(!valid) begin addr = $signed(0) + $signed(r5); valid <= 1; write <= 1; size <= 2; wdata <= r12; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; end end
    // 00000012: mov
      3 : begin r13 = 16'h1010;     // 00000016: mov
r12 = 16'h0006;       mealy_state = 4;
 end
    // 0000001A: call
      4 : begin     mealy_state <= 5;
if(!valid) begin r1 <= r1 - 2; addr = $signed(r1) - $signed(2); valid <= 1; write <= 1; size <= 2; wdata <= pc + 4; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; mealy_state <= 27;  end end
    // 0000001E: mov
      5 : begin     mealy_state <= 6;
if(!valid) begin addr = $signed(2) + $signed(r5); valid <= 1; write <= 1; size <= 2; wdata <= r12; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; end end
    // 00000022: call
      6 : begin     mealy_state <= 7;
if(!valid) begin r1 <= r1 - 2; addr = $signed(r1) - $signed(2); valid <= 1; write <= 1; size <= 2; wdata <= pc + 4; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; mealy_state <= 38;  end end
    // 00000026: mov
      7 : begin     mealy_state <= 8;
if(!valid) begin addr = $signed(4) + $signed(r5); valid <= 1; write <= 1; size <= 2; wdata <= r12; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; end end
    // 0000002A: mov
      8 : begin r14 = r1;     // 0000002C: sub
msp_tmp = (r14 - r15); sr_n = msp_tmp[15]; sr_z = (msp_tmp == 16'd0); sr_c = ({1'b0, r14} + {1'b0, ~r15} + 1'b1) > 17'h0ffff; sr_v = (r14[15] != r15[15]) && (r14[15] != msp_tmp[15]); r14 = msp_tmp;        mealy_state = 9;
 end
    // 0000002E: mov
      9 : begin     mealy_state <= 10;
if(!valid) begin addr = $signed(6) + $signed(r5); valid <= 1; write <= 1; size <= 2; wdata <= r14; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; end end
    // 00000032: ret
      10 : begin     mealy_state <= 11;
if(!valid) begin addr = $signed(r1) + $signed(0); valid <= 1; write <= 0; size <= 2; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; msp_ret = rdata_w; r1 <= r1 + 2; mealy_state <= mealy_arch_state(msp_ret);  end end
    // 00000034: cmp
      11 : begin msp_tmp = (r12 - 16'h0002); sr_n = msp_tmp[15]; sr_z = (msp_tmp == 16'd0); sr_c = ({1'b0, r12} + {1'b0, ~16'h0002} + 1'b1) > 17'h0ffff; sr_v = (r12[15] != 1'b0) && (r12[15] != msp_tmp[15]);        mealy_state = 12;
 end
    // 00000036: jl
      12 : begin     mealy_state <= 13;
if(sr_n != sr_v) mealy_state <= 19;  end
    // 00000038: push
      13 : begin     mealy_state <= 14;
if(!valid) begin r1 <= r1 - 2; addr = $signed(r1) - $signed(2); valid <= 1; write <= 1; size <= 2; wdata <= r12; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; end end
    // 0000003A: dec
      14 : begin msp_tmp = r12 - 1; sr_n = msp_tmp[15]; sr_z = (msp_tmp == 16'd0); sr_c = ($unsigned(r12) > 16'd1); sr_v = (r12[15] && !msp_tmp[15]); r12 = msp_tmp;        mealy_state = 15;
 end
    // 0000003C: call
      15 : begin     mealy_state <= 16;
if(!valid) begin r1 <= r1 - 2; addr = $signed(r1) - $signed(2); valid <= 1; write <= 1; size <= 2; wdata <= pc + 4; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; mealy_state <= 11;  end end
    // 00000040: pop
      16 : begin     mealy_state <= 17;
if(!valid) begin addr = $signed(r1); valid <= 1; write <= 0; size <= 2; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; r13 <= rdata_w; r1 <= r1 + 2; end end
    // 00000042: call
      17 : begin     mealy_state <= 18;
if(!valid) begin r1 <= r1 - 2; addr = $signed(r1) - $signed(2); valid <= 1; write <= 1; size <= 2; wdata <= pc + 4; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; mealy_state <= 21;  end end
    // 00000046: ret
      18 : begin     mealy_state <= 19;
if(!valid) begin addr = $signed(r1) + $signed(0); valid <= 1; write <= 0; size <= 2; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; msp_ret = rdata_w; r1 <= r1 + 2; mealy_state <= mealy_arch_state(msp_ret);  end end
    // 00000048: mov
      19 : begin r12 = 16'h0001;       mealy_state = 20;
 end
    // 0000004A: ret
      20 : begin     mealy_state <= 21;
if(!valid) begin addr = $signed(r1) + $signed(0); valid <= 1; write <= 0; size <= 2; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; msp_ret = rdata_w; r1 <= r1 + 2; mealy_state <= mealy_arch_state(msp_ret);  end end
    // 0000004C: mov
      21 : begin r14 = r12;     // 0000004E: clr
r12 = 16'd0;       mealy_state = 22;
 end
    // 00000050: cmp
      22 : begin msp_tmp = (r14 - 16'h0000); sr_n = msp_tmp[15]; sr_z = (msp_tmp == 16'd0); sr_c = ({1'b0, r14} + {1'b0, ~16'h0000} + 1'b1) > 17'h0ffff; sr_v = (r14[15] != 1'b0) && (r14[15] != msp_tmp[15]);        mealy_state = 23;
 end
    // 00000052: jz
      23 : begin     mealy_state <= 24;
if(sr_z) mealy_state <= 26;  end
    // 00000054: add
      24 : begin msp_tmp = (r12 + r13); sr_n = msp_tmp[15]; sr_z = (msp_tmp == 16'd0); sr_c = ({1'b0, r12} + {1'b0, r13} + 1'b0) > 17'h0ffff; sr_v = (r12[15] == r13[15]) && (r12[15] != msp_tmp[15]); r12 = msp_tmp;      // 00000056: dec
msp_tmp = r14 - 1; sr_n = msp_tmp[15]; sr_z = (msp_tmp == 16'd0); sr_c = ($unsigned(r14) > 16'd1); sr_v = (r14[15] && !msp_tmp[15]); r14 = msp_tmp;        mealy_state = 25;
 end
    // 00000058: jmp
      25 : begin     mealy_state <= 26;
mealy_state <= 22;  end
    // 0000005A: ret
      26 : begin     mealy_state <= 27;
if(!valid) begin addr = $signed(r1) + $signed(0); valid <= 1; write <= 0; size <= 2; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; msp_ret = rdata_w; r1 <= r1 + 2; mealy_state <= mealy_arch_state(msp_ret);  end end
    // 0000005C: push
      27 : begin     mealy_state <= 28;
if(!valid) begin r1 <= r1 - 2; addr = $signed(r1) - $signed(2); valid <= 1; write <= 1; size <= 2; wdata <= r4; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; end end
    // 0000005E: push
      28 : begin     mealy_state <= 29;
if(!valid) begin r1 <= r1 - 2; addr = $signed(r1) - $signed(2); valid <= 1; write <= 1; size <= 2; wdata <= r5; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; end end
    // 00000060: clr
      29 : begin r4 = 16'd0;     // 00000062: mov
r5 = r12;       mealy_state = 30;
 end
    // 00000064: cmp
      30 : begin msp_tmp = (r5 - 16'h0000); sr_n = msp_tmp[15]; sr_z = (msp_tmp == 16'd0); sr_c = ({1'b0, r5} + {1'b0, ~16'h0000} + 1'b1) > 17'h0ffff; sr_v = (r5[15] != 1'b0) && (r5[15] != msp_tmp[15]);        mealy_state = 31;
 end
    // 00000066: jz
      31 : begin     mealy_state <= 32;
if(sr_z) mealy_state <= 34;  end
    // 00000068: add
      32 : begin msp_tmp = (r4 + r5); sr_n = msp_tmp[15]; sr_z = (msp_tmp == 16'd0); sr_c = ({1'b0, r4} + {1'b0, r5} + 1'b0) > 17'h0ffff; sr_v = (r4[15] == r5[15]) && (r4[15] != msp_tmp[15]); r4 = msp_tmp;      // 0000006A: dec
msp_tmp = r5 - 1; sr_n = msp_tmp[15]; sr_z = (msp_tmp == 16'd0); sr_c = ($unsigned(r5) > 16'd1); sr_v = (r5[15] && !msp_tmp[15]); r5 = msp_tmp;        mealy_state = 33;
 end
    // 0000006C: jmp
      33 : begin     mealy_state <= 34;
mealy_state <= 30;  end
    // 0000006E: mov
      34 : begin r12 = r4;       mealy_state = 35;
 end
    // 00000070: pop
      35 : begin     mealy_state <= 36;
if(!valid) begin addr = $signed(r1); valid <= 1; write <= 0; size <= 2; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; r5 <= rdata_w; r1 <= r1 + 2; end end
    // 00000072: pop
      36 : begin     mealy_state <= 37;
if(!valid) begin addr = $signed(r1); valid <= 1; write <= 0; size <= 2; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; r4 <= rdata_w; r1 <= r1 + 2; end end
    // 00000074: ret
      37 : begin     mealy_state <= 38;
if(!valid) begin addr = $signed(r1) + $signed(0); valid <= 1; write <= 0; size <= 2; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; msp_ret = rdata_w; r1 <= r1 + 2; mealy_state <= mealy_arch_state(msp_ret);  end end
    // 00000076: mov
      38 : begin r13 = 16'h007E;       mealy_state = 39;
 end
    // 0000007A: call
      39 : begin     mealy_state <= 40;
if(!valid) begin r1 <= r1 - 2; addr = $signed(r1) - $signed(2); valid <= 1; write <= 1; size <= 2; wdata <= pc + 2; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; mealy_state <= mealy_arch_state(r13);  end end
    // 0000007C: ret
      40 : begin     mealy_state <= 41;
if(!valid) begin addr = $signed(r1) + $signed(0); valid <= 1; write <= 0; size <= 2; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; msp_ret = rdata_w; r1 <= r1 + 2; mealy_state <= mealy_arch_state(msp_ret);  end end
    // 0000007E: mov
      41 : begin r12 = 16'h1234;       mealy_state = 42;
 end
    // 00000082: ret
      42 : begin     mealy_state <= MEALY_SENTINEL;
if(!valid) begin addr = $signed(r1) + $signed(0); valid <= 1; write <= 0; size <= 2; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; msp_ret = rdata_w; r1 <= r1 + 2; mealy_state <= mealy_arch_state(msp_ret);  end end
        default : mealy_state <= mealy_state;
      endcase
    end
  end
end
endmodule
