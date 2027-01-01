module fx (clk, rstb, setb, idle, pc, pc0, addr, size, valid, write, wdata, rdata, ready, r0_init, r4_init, r5_init, r6_init, r7_init, msp_tmp_init, msp_ld_init, msp_entry_init, msp_sum_init);
input clk, rstb;
input setb;
output reg idle;
output wire [6:0] pc;
input [6:0] pc0;
output reg [15:0] addr;
output reg [2:0] size;
output reg valid, write;
output reg [15:0] wdata;
input [15:0] rdata;
input ready;
input [15:0] r0_init, r4_init, r5_init, r6_init, r7_init, msp_tmp_init, msp_ld_init, msp_entry_init, msp_sum_init;
wire [31:0] rdata_w = rdata;
wire [15:0] rdata_h = rdata;
wire [ 7:0] rdata_b = rdata;
reg [15:0] zero, r0, r4, r5, r6, r7, msp_tmp, msp_ld, msp_entry, msp_sum;
reg sr_n, sr_z, sr_c, sr_v;
reg [3:0] msp_step;
localparam integer MEALY_STATE_BITS = 6;
localparam [MEALY_STATE_BITS-1:0] MEALY_SENTINEL = 32;
localparam [MEALY_STATE_BITS-1:0] MEALY_RETURN = 33;
reg [MEALY_STATE_BITS-1:0] mealy_state;
function [6:0] mealy_state_arch;
  input [MEALY_STATE_BITS-1:0] value;
  begin
    case(value)
      0: mealy_state_arch = 'h0;
      1: mealy_state_arch = 'h4;
      2: mealy_state_arch = 'hA;
      3: mealy_state_arch = 'h10;
      4: mealy_state_arch = 'h16;
      5: mealy_state_arch = 'h1A;
      6: mealy_state_arch = 'h1C;
      7: mealy_state_arch = 'h20;
      8: mealy_state_arch = 'h24;
      9: mealy_state_arch = 'h28;
      10: mealy_state_arch = 'h2C;
      11: mealy_state_arch = 'h30;
      12: mealy_state_arch = 'h32;
      13: mealy_state_arch = 'h36;
      14: mealy_state_arch = 'h3A;
      15: mealy_state_arch = 'h3E;
      16: mealy_state_arch = 'h42;
      17: mealy_state_arch = 'h48;
      18: mealy_state_arch = 'h4C;
      19: mealy_state_arch = 'h52;
      20: mealy_state_arch = 'h54;
      21: mealy_state_arch = 'h58;
      22: mealy_state_arch = 'h5A;
      23: mealy_state_arch = 'h5E;
      24: mealy_state_arch = 'h62;
      25: mealy_state_arch = 'h68;
      26: mealy_state_arch = 'h6A;
      27: mealy_state_arch = 'h6C;
      28: mealy_state_arch = 'h70;
      29: mealy_state_arch = 'h74;
      30: mealy_state_arch = 'h78;
      31: mealy_state_arch = 'h7C;
      MEALY_SENTINEL: mealy_state_arch = 'h7E;
      MEALY_RETURN: mealy_state_arch = msp_entry_init;
      default: mealy_state_arch = 'h7E;
    endcase
  end
endfunction
assign pc = mealy_state_arch(mealy_state);
function [MEALY_STATE_BITS-1:0] mealy_arch_state;
  input [6:0] value;
  begin
    case(value)
      'h0: mealy_arch_state = 0;
      'h4: mealy_arch_state = 1;
      'hA: mealy_arch_state = 2;
      'h10: mealy_arch_state = 3;
      'h16: mealy_arch_state = 4;
      'h1A: mealy_arch_state = 5;
      'h1C: mealy_arch_state = 6;
      'h20: mealy_arch_state = 7;
      'h24: mealy_arch_state = 8;
      'h28: mealy_arch_state = 9;
      'h2C: mealy_arch_state = 10;
      'h30: mealy_arch_state = 11;
      'h32: mealy_arch_state = 12;
      'h36: mealy_arch_state = 13;
      'h3A: mealy_arch_state = 14;
      'h3E: mealy_arch_state = 15;
      'h42: mealy_arch_state = 16;
      'h48: mealy_arch_state = 17;
      'h4C: mealy_arch_state = 18;
      'h52: mealy_arch_state = 19;
      'h54: mealy_arch_state = 20;
      'h58: mealy_arch_state = 21;
      'h5A: mealy_arch_state = 22;
      'h5E: mealy_arch_state = 23;
      'h62: mealy_arch_state = 24;
      'h68: mealy_arch_state = 25;
      'h6A: mealy_arch_state = 26;
      'h6C: mealy_arch_state = 27;
      'h70: mealy_arch_state = 28;
      'h74: mealy_arch_state = 29;
      'h78: mealy_arch_state = 30;
      'h7C: mealy_arch_state = 31;
      'h7E: mealy_arch_state = MEALY_SENTINEL;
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
      mealy_state <= (pc0 == msp_entry_init) ? MEALY_RETURN : (pc0 > 'h7C) ? MEALY_SENTINEL : mealy_arch_state(pc0);
      r0 <= r0_init;
      r4 <= r4_init;
      r5 <= r5_init;
      r6 <= r6_init;
      r7 <= r7_init;
      msp_tmp <= msp_tmp_init;
      msp_ld <= msp_ld_init;
      msp_entry <= msp_entry_init;
      msp_sum <= msp_sum_init;
      msp_step <= 4'd0;
      idle <= 0;
    end
    else if(!idle) begin
      // c2hdl: every optimized superstate assigns its successor explicitly
      if(pc == msp_entry_init) idle <= 1;
      case(mealy_state)
    // 00000000: mov
      0 : begin r5 = 16'h1010;       mealy_state = 1;
 end
    // 00000004: mov
      1 : begin     mealy_state <= 2;
if(!valid) begin addr = $signed(0) + $signed(r5); valid <= 1; write <= 1; size <= 2; wdata <= 16'h0010; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; end end
    // 0000000A: mov
      2 : begin     mealy_state <= 3;
if(!valid) begin addr = $signed(2) + $signed(r5); valid <= 1; write <= 1; size <= 2; wdata <= 16'h0005; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; end end
    // 00000010: mov
      3 : begin     mealy_state <= 4;
if(!valid) begin addr = $signed(4) + $signed(r5); valid <= 1; write <= 1; size <= 2; wdata <= 16'h0100; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; end end
    // 00000016: mov
      4 : begin r4 = 16'h0003;       mealy_state = 5;
 end
    // 0000001A: add
      5 : begin     mealy_state <= 6;
if(!valid) begin addr = $signed(0) + $signed(r5); valid <= 1; write <= 0; size <= 2; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; msp_ld = rdata_w; msp_tmp = (r4 + msp_ld); sr_n <= msp_tmp[15]; sr_z <= (msp_tmp == 16'd0); sr_c <= ({1'b0, r4} + {1'b0, msp_ld} + 1'b0) > 17'h0ffff; sr_v <= (r4[15] == msp_ld[15]) && (r4[15] != msp_tmp[15]); r4 <= msp_tmp; end end
    // 0000001C: mov
      6 : begin     mealy_state <= 7;
if(!valid) begin addr = $signed(6) + $signed(r5); valid <= 1; write <= 1; size <= 2; wdata <= r4; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; end end
    // 00000020: mov
      7 : begin r4 = 16'h0005;       mealy_state = 8;
 end
    // 00000024: sub
      8 : begin     mealy_state <= 9;
if(!valid) begin addr = $signed(2) + $signed(r5); valid <= 1; write <= 0; size <= 2; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; msp_ld = rdata_w; msp_tmp = (r4 - msp_ld); sr_n <= msp_tmp[15]; sr_z <= (msp_tmp == 16'd0); sr_c <= ({1'b0, r4} + {1'b0, ~msp_ld} + 1'b1) > 17'h0ffff; sr_v <= (r4[15] != msp_ld[15]) && (r4[15] != msp_tmp[15]); r4 <= msp_tmp; end end
    // 00000028: mov
      9 : begin     mealy_state <= 10;
if(!valid) begin addr = $signed(8) + $signed(r5); valid <= 1; write <= 1; size <= 2; wdata <= r4; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; end end
    // 0000002C: mov
      10 : begin r4 = 16'h00FF;       mealy_state = 11;
 end
    // 00000030: and
      11 : begin     mealy_state <= 12;
if(!valid) begin addr = $signed(0) + $signed(r5); valid <= 1; write <= 0; size <= 2; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; msp_ld = rdata_w; msp_tmp = (r4 & msp_ld); sr_n <= msp_tmp[15]; sr_z <= (msp_tmp == 16'd0); sr_c <= (msp_tmp != 16'd0); sr_v <= 1'b0; r4 <= msp_tmp; end end
    // 00000032: mov
      12 : begin     mealy_state <= 13;
if(!valid) begin addr = $signed(10) + $signed(r5); valid <= 1; write <= 1; size <= 2; wdata <= r4; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; end end
    // 00000036: mov
      13 : begin r4 = 16'h0010;       mealy_state = 14;
 end
    // 0000003A: xor
      14 : begin     mealy_state <= 15;
if(!valid) begin addr = $signed(2) + $signed(r5); valid <= 1; write <= 0; size <= 2; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; msp_ld = rdata_w; msp_tmp = (r4 ^ msp_ld); sr_n <= msp_tmp[15]; sr_z <= (msp_tmp == 16'd0); sr_c <= (msp_tmp != 16'd0); sr_v <= 1'b0; r4 <= msp_tmp; end end
    // 0000003E: mov
      15 : begin     mealy_state <= 16;
if(!valid) begin addr = $signed(12) + $signed(r5); valid <= 1; write <= 1; size <= 2; wdata <= r4; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; end end
    // 00000042: add
      16 : begin case(msp_step)
  0: begin mealy_state <= mealy_state; if(!valid) begin addr = $signed(4) + $signed(r5); valid <= 1; write <= 0; size <= 2; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; msp_ld = rdata_w; msp_tmp = (msp_ld + 16'h0011); sr_n <= msp_tmp[15]; sr_z <= (msp_tmp == 16'd0); sr_c <= ({1'b0, msp_ld} + {1'b0, 16'h0011} + 1'b0) > 17'h0ffff; sr_v <= (msp_ld[15] == 1'b0) && (msp_ld[15] != msp_tmp[15]); msp_step <= 2'd1; end end
  1: begin mealy_state <= mealy_state; if(!valid) begin addr = $signed(4) + $signed(r5); valid <= 1; write <= 1; size <= 2; wdata <= msp_tmp; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0;  msp_step <= 2'd0; mealy_state <= 17;  end end
  default: begin mealy_state <= mealy_state; end
 endcase end
    // 00000048: dec
      17 : begin case(msp_step)
  0: begin mealy_state <= mealy_state; if(!valid) begin addr = $signed(4) + $signed(r5); valid <= 1; write <= 0; size <= 2; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; msp_ld = rdata_w; msp_tmp = msp_ld - 1; sr_n <= msp_tmp[15]; sr_z <= (msp_tmp == 16'd0); sr_c <= ($unsigned(msp_ld) > 16'd1); sr_v <= (msp_ld[15] && !msp_tmp[15]); msp_step <= 1; end end
  1: begin mealy_state <= mealy_state; if(!valid) begin addr = $signed(4) + $signed(r5); valid <= 1; write <= 1; size <= 2; wdata <= msp_tmp; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0;  msp_step <= 2'd0; mealy_state <= 18;  end end
  default: begin mealy_state <= mealy_state; end
 endcase end
    // 0000004C: mov
      18 : begin case(msp_step)
  0: begin mealy_state <= mealy_state; if(!valid) begin addr = $signed(4) + $signed(r5); valid <= 1; write <= 0; size <= 2; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; msp_ld = rdata_w; msp_step <= 2'd1; end end
  1: begin mealy_state <= mealy_state; if(!valid) begin addr = $signed(14) + $signed(r5); valid <= 1; write <= 1; size <= 2; wdata <= msp_ld; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0;  msp_step <= 2'd0; mealy_state <= 19;  end end
  default: begin mealy_state <= mealy_state; end
 endcase end
    // 00000052: mov
      19 : begin r4 = 16'h0001;       mealy_state = 20;
 end
    // 00000054: bit
      20 : begin     mealy_state <= 21;
if(!valid) begin addr = $signed(0) + $signed(r5); valid <= 1; write <= 0; size <= 2; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; msp_ld = rdata_w; msp_tmp = (msp_ld & 16'h0001); sr_n <= msp_tmp[15]; sr_z <= (msp_tmp == 16'd0); sr_c <= (msp_tmp != 16'd0); sr_v <= 1'b0; mealy_state <= 21;  end end
    // 00000058: jz
      21 : begin     mealy_state <= 22;
if(sr_z) mealy_state <= 23;  end
    // 0000005A: mov
      22 : begin r4 = 16'hDEAD;       mealy_state = 23;
 end
    // 0000005E: mov
      23 : begin     mealy_state <= 24;
if(!valid) begin addr = $signed(16) + $signed(r5); valid <= 1; write <= 1; size <= 2; wdata <= r4; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; end end
    // 00000062: mov
      24 : begin r6 = 16'h1010;     // 00000066: clr
r7 = 16'd0;       mealy_state = 25;
 end
    // 00000068: add
      25 : begin     mealy_state <= 26;
if(!valid) begin addr = $signed(0) + $signed(r6); valid <= 1; write <= 0; size <= 2; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; msp_ld = rdata_w; msp_tmp = (r7 + msp_ld); sr_n <= msp_tmp[15]; sr_z <= (msp_tmp == 16'd0); sr_c <= ({1'b0, r7} + {1'b0, msp_ld} + 1'b0) > 17'h0ffff; sr_v <= (r7[15] == msp_ld[15]) && (r7[15] != msp_tmp[15]); r7 <= msp_tmp;  r6 <= r6 + 2;end end
    // 0000006A: add
      26 : begin     mealy_state <= 27;
if(!valid) begin addr = $signed(0) + $signed(r6); valid <= 1; write <= 0; size <= 2; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; msp_ld = rdata_w; msp_tmp = (r7 + msp_ld); sr_n <= msp_tmp[15]; sr_z <= (msp_tmp == 16'd0); sr_c <= ({1'b0, r7} + {1'b0, msp_ld} + 1'b0) > 17'h0ffff; sr_v <= (r7[15] == msp_ld[15]) && (r7[15] != msp_tmp[15]); r7 <= msp_tmp;  r6 <= r6 + 2;end end
    // 0000006C: mov
      27 : begin     mealy_state <= 28;
if(!valid) begin addr = $signed(18) + $signed(r5); valid <= 1; write <= 1; size <= 2; wdata <= r7; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; end end
    // 00000070: mov
      28 : begin     mealy_state <= 29;
if(!valid) begin addr = $signed(20) + $signed(r5); valid <= 1; write <= 1; size <= 2; wdata <= r6; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; end end
    // 00000074: mov
      29 : begin     mealy_state <= 30;
if(!valid) begin addr = $signed(4136) + $signed(0); valid <= 1; write <= 1; size <= 2; wdata <= 16'h0004; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; end end
    // 00000078: add
      30 : begin case(msp_step)
  0: begin mealy_state <= mealy_state; if(!valid) begin addr = $signed(0) + $signed(r5); valid <= 1; write <= 0; size <= 2; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; msp_ld = rdata_w; msp_step <= 2'd1; end end
  1: begin mealy_state <= mealy_state; if(!valid) begin addr = $signed(4136) + $signed(0); valid <= 1; write <= 0; size <= 2; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; msp_sum = rdata_w; msp_tmp = (msp_sum + msp_ld); sr_n <= msp_tmp[15]; sr_z <= (msp_tmp == 16'd0); sr_c <= ({1'b0, msp_sum} + {1'b0, msp_ld} + 1'b0) > 17'h0ffff; sr_v <= (msp_sum[15] == msp_ld[15]) && (msp_sum[15] != msp_tmp[15]);  msp_step <= 2'd2; end end
  2: begin mealy_state <= mealy_state; if(!valid) begin addr = $signed(4136) + $signed(0); valid <= 1; write <= 1; size <= 2; wdata <= msp_tmp; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0;  msp_step <= 2'd0; mealy_state <= 31;  end end
  default: begin mealy_state <= mealy_state; end
 endcase end
    // 0000007C: add
      31 : begin case(msp_step)
  0: begin mealy_state <= mealy_state; if(!valid) begin addr = $signed(2) + $signed(r5); valid <= 1; write <= 0; size <= 2; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; msp_ld = rdata_w; msp_step <= 2'd1; end end
  1: begin mealy_state <= mealy_state; if(!valid) begin addr = $signed(4136) + $signed(0); valid <= 1; write <= 0; size <= 2; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; msp_sum = rdata_w; msp_tmp = (msp_sum + msp_ld); sr_n <= msp_tmp[15]; sr_z <= (msp_tmp == 16'd0); sr_c <= ({1'b0, msp_sum} + {1'b0, msp_ld} + 1'b0) > 17'h0ffff; sr_v <= (msp_sum[15] == msp_ld[15]) && (msp_sum[15] != msp_tmp[15]);  msp_step <= 2'd2; end end
  2: begin mealy_state <= mealy_state; if(!valid) begin addr = $signed(4136) + $signed(0); valid <= 1; write <= 1; size <= 2; wdata <= msp_tmp; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0;  msp_step <= 2'd0; mealy_state <= 32;  end end
  default: begin mealy_state <= mealy_state; end
 endcase end
        default : mealy_state <= mealy_state;
      endcase
    end
  end
end
endmodule
