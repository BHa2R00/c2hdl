module fx (clk, rstb, setb, idle, pc, pc0, addr, size, valid, write, wdata, rdata, ready, r0_init, r1_init, r12_init, r13_init, r14_init, r15_init, msp_ret_init, msp_tmp_init, msp_ld_init, msp_entry_init);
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
input [15:0] r0_init, r1_init, r12_init, r13_init, r14_init, r15_init, msp_ret_init, msp_tmp_init, msp_ld_init, msp_entry_init;
wire [31:0] rdata_w = rdata;
wire [15:0] rdata_h = rdata;
wire [ 7:0] rdata_b = rdata;
reg [15:0] zero, r0, r1, r12, r13, r14, r15, msp_ret, msp_tmp, msp_ld, msp_entry;
reg sr_n, sr_z, sr_c, sr_v;
reg [3:0] msp_step;
localparam integer MEALY_STATE_BITS = 5;
localparam [MEALY_STATE_BITS-1:0] MEALY_SENTINEL = 27;
localparam [MEALY_STATE_BITS-1:0] MEALY_RETURN = 28;
reg [MEALY_STATE_BITS-1:0] mealy_state;
function [6:0] mealy_state_arch;
  input [MEALY_STATE_BITS-1:0] value;
  begin
    case(value)
      0: mealy_state_arch = 'h0;
      1: mealy_state_arch = 'h6;
      2: mealy_state_arch = 'hC;
      3: mealy_state_arch = 'h12;
      4: mealy_state_arch = 'h18;
      5: mealy_state_arch = 'h1A;
      6: mealy_state_arch = 'h1E;
      7: mealy_state_arch = 'h22;
      8: mealy_state_arch = 'h26;
      9: mealy_state_arch = 'h2A;
      10: mealy_state_arch = 'h2E;
      11: mealy_state_arch = 'h32;
      12: mealy_state_arch = 'h34;
      13: mealy_state_arch = 'h38;
      14: mealy_state_arch = 'h3C;
      15: mealy_state_arch = 'h42;
      16: mealy_state_arch = 'h46;
      17: mealy_state_arch = 'h4A;
      18: mealy_state_arch = 'h4E;
      19: mealy_state_arch = 'h54;
      20: mealy_state_arch = 'h58;
      21: mealy_state_arch = 'h5C;
      22: mealy_state_arch = 'h60;
      23: mealy_state_arch = 'h62;
      24: mealy_state_arch = 'h66;
      25: mealy_state_arch = 'h68;
      26: mealy_state_arch = 'h6C;
      MEALY_SENTINEL: mealy_state_arch = 'h6E;
      MEALY_RETURN: mealy_state_arch = msp_entry_init;
      default: mealy_state_arch = 'h6E;
    endcase
  end
endfunction
assign pc = mealy_state_arch(mealy_state);
function [MEALY_STATE_BITS-1:0] mealy_arch_state;
  input [6:0] value;
  begin
    case(value)
      'h0: mealy_arch_state = 0;
      'h6: mealy_arch_state = 1;
      'hC: mealy_arch_state = 2;
      'h12: mealy_arch_state = 3;
      'h18: mealy_arch_state = 4;
      'h1A: mealy_arch_state = 5;
      'h1E: mealy_arch_state = 6;
      'h22: mealy_arch_state = 7;
      'h26: mealy_arch_state = 8;
      'h2A: mealy_arch_state = 9;
      'h2E: mealy_arch_state = 10;
      'h32: mealy_arch_state = 11;
      'h34: mealy_arch_state = 12;
      'h38: mealy_arch_state = 13;
      'h3C: mealy_arch_state = 14;
      'h42: mealy_arch_state = 15;
      'h46: mealy_arch_state = 16;
      'h4A: mealy_arch_state = 17;
      'h4E: mealy_arch_state = 18;
      'h54: mealy_arch_state = 19;
      'h58: mealy_arch_state = 20;
      'h5C: mealy_arch_state = 21;
      'h60: mealy_arch_state = 22;
      'h62: mealy_arch_state = 23;
      'h66: mealy_arch_state = 24;
      'h68: mealy_arch_state = 25;
      'h6C: mealy_arch_state = 26;
      'h6E: mealy_arch_state = MEALY_SENTINEL;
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
      mealy_state <= (pc0 == msp_entry_init) ? MEALY_RETURN : (pc0 > 'h6C) ? MEALY_SENTINEL : mealy_arch_state(pc0);
      r0 <= r0_init;
      r1 <= r1_init;
      r12 <= r12_init;
      r13 <= r13_init;
      r14 <= r14_init;
      r15 <= r15_init;
      msp_ret <= msp_ret_init;
      msp_tmp <= msp_tmp_init;
      msp_ld <= msp_ld_init;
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
r13 = 16'h1010;       mealy_state = 1;
 end
    // 00000006: mov
      1 : begin     mealy_state <= 2;
if(!valid) begin addr = $signed(0) + $signed(r13); valid <= 1; write <= 1; size <= 2; wdata <= 16'h0062; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; end end
    // 0000000C: mov
      2 : begin     mealy_state <= 3;
if(!valid) begin addr = $signed(2) + $signed(r13); valid <= 1; write <= 1; size <= 2; wdata <= 16'h0068; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; end end
    // 00000012: mov
      3 : begin     mealy_state <= 4;
if(!valid) begin addr = $signed(4) + $signed(r13); valid <= 1; write <= 1; size <= 2; wdata <= 16'h0062; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; end end
    // 00000018: call
      4 : begin case(msp_step)
  0: begin mealy_state <= mealy_state; if(!valid) begin r1 <= r1 - 2; addr = $signed(r1) - $signed(2); valid <= 1; write <= 1; size <= 2; wdata <= pc + 2; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; msp_step <= 2'd1; mealy_state <= mealy_state;  end end
  1: begin mealy_state <= mealy_state; if(!valid) begin addr = $signed(0) + $signed(r13); valid <= 1; write <= 0; size <= 2; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; msp_ret = rdata_w;  msp_step <= 2'd0; mealy_state <= mealy_arch_state(msp_ret);  end end
  default: begin mealy_state <= mealy_state; end
 endcase end
    // 0000001A: mov
      5 : begin     mealy_state <= 6;
if(!valid) begin addr = $signed(16) + $signed(r13); valid <= 1; write <= 1; size <= 2; wdata <= r12; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; end end
    // 0000001E: call
      6 : begin case(msp_step)
  0: begin mealy_state <= mealy_state; if(!valid) begin r1 <= r1 - 2; addr = $signed(r1) - $signed(2); valid <= 1; write <= 1; size <= 2; wdata <= pc + 4; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; msp_step <= 2'd1; mealy_state <= mealy_state;  end end
  1: begin mealy_state <= mealy_state; if(!valid) begin addr = $signed(2) + $signed(r13); valid <= 1; write <= 0; size <= 2; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; msp_ret = rdata_w;  msp_step <= 2'd0; mealy_state <= mealy_arch_state(msp_ret);  end end
  default: begin mealy_state <= mealy_state; end
 endcase end
    // 00000022: mov
      7 : begin     mealy_state <= 8;
if(!valid) begin addr = $signed(18) + $signed(r13); valid <= 1; write <= 1; size <= 2; wdata <= r12; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; end end
    // 00000026: call
      8 : begin case(msp_step)
  0: begin mealy_state <= mealy_state; if(!valid) begin r1 <= r1 - 2; addr = $signed(r1) - $signed(2); valid <= 1; write <= 1; size <= 2; wdata <= pc + 4; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; msp_step <= 2'd1; mealy_state <= mealy_state;  end end
  1: begin mealy_state <= mealy_state; if(!valid) begin addr = $signed(4112) + $signed(0); valid <= 1; write <= 0; size <= 2; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; msp_ret = rdata_w;  msp_step <= 2'd0; mealy_state <= mealy_arch_state(msp_ret);  end end
  default: begin mealy_state <= mealy_state; end
 endcase end
    // 0000002A: mov
      9 : begin     mealy_state <= 10;
if(!valid) begin addr = $signed(20) + $signed(r13); valid <= 1; write <= 1; size <= 2; wdata <= r12; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; end end
    // 0000002E: mov
      10 : begin r14 = 16'h1014;       mealy_state = 11;
 end
    // 00000032: call
      11 : begin case(msp_step)
  0: begin mealy_state <= mealy_state; if(!valid) begin r1 <= r1 - 2; addr = $signed(r1) - $signed(2); valid <= 1; write <= 1; size <= 2; wdata <= pc + 2; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; msp_step <= 2'd1; mealy_state <= mealy_state;  end end
  1: begin mealy_state <= mealy_state; if(!valid) begin addr = $signed(0) + $signed(r14); valid <= 1; write <= 0; size <= 2; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; msp_ret = rdata_w; r14 <= r14 + 2;  msp_step <= 2'd0; mealy_state <= mealy_arch_state(msp_ret);  end end
  default: begin mealy_state <= mealy_state; end
 endcase end
    // 00000034: mov
      12 : begin     mealy_state <= 13;
if(!valid) begin addr = $signed(22) + $signed(r13); valid <= 1; write <= 1; size <= 2; wdata <= r12; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; end end
    // 00000038: mov
      13 : begin     mealy_state <= 14;
if(!valid) begin addr = $signed(24) + $signed(r13); valid <= 1; write <= 1; size <= 2; wdata <= r14; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; end end
    // 0000003C: mov
      14 : begin     mealy_state <= 15;
if(!valid) begin addr = $signed(4144) + $signed(0); valid <= 1; write <= 1; size <= 2; wdata <= 16'h0068; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; end end
    // 00000042: call
      15 : begin case(msp_step)
  0: begin mealy_state <= mealy_state; if(!valid) begin r1 <= r1 - 2; addr = $signed(r1) - $signed(2); valid <= 1; write <= 1; size <= 2; wdata <= pc + 4; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; msp_step <= 2'd1; mealy_state <= mealy_state;  end end
  1: begin mealy_state <= mealy_state; if(!valid) begin addr = $signed(4144) + $signed(0); valid <= 1; write <= 0; size <= 2; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; msp_ret = rdata_w;  msp_step <= 2'd0; mealy_state <= mealy_arch_state(msp_ret);  end end
  default: begin mealy_state <= mealy_state; end
 endcase end
    // 00000046: mov
      16 : begin     mealy_state <= 17;
if(!valid) begin addr = $signed(28) + $signed(r13); valid <= 1; write <= 1; size <= 2; wdata <= r12; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; end end
    // 0000004A: mov
      17 : begin     mealy_state <= 18;
if(!valid) begin addr = $signed(4144) + $signed(0); valid <= 1; write <= 0; size <= 2; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; r12 <= rdata_w; end end
    // 0000004E: mov
      18 : begin r14 = 16'h0068;     // 00000052: sub
msp_tmp = (r14 - r12); sr_n = msp_tmp[15]; sr_z = (msp_tmp == 16'd0); sr_c = ({1'b0, r14} + {1'b0, ~r12} + 1'b1) > 17'h0ffff; sr_v = (r14[15] != r12[15]) && (r14[15] != msp_tmp[15]); r14 = msp_tmp;        mealy_state = 19;
 end
    // 00000054: mov
      19 : begin     mealy_state <= 20;
if(!valid) begin addr = $signed(30) + $signed(r13); valid <= 1; write <= 1; size <= 2; wdata <= r14; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; end end
    // 00000058: mov
      20 : begin r14 = r1;     // 0000005A: sub
msp_tmp = (r14 - r15); sr_n = msp_tmp[15]; sr_z = (msp_tmp == 16'd0); sr_c = ({1'b0, r14} + {1'b0, ~r15} + 1'b1) > 17'h0ffff; sr_v = (r14[15] != r15[15]) && (r14[15] != msp_tmp[15]); r14 = msp_tmp;        mealy_state = 21;
 end
    // 0000005C: mov
      21 : begin     mealy_state <= 22;
if(!valid) begin addr = $signed(26) + $signed(r13); valid <= 1; write <= 1; size <= 2; wdata <= r14; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; end end
    // 00000060: ret
      22 : begin     mealy_state <= 23;
if(!valid) begin addr = $signed(r1) + $signed(0); valid <= 1; write <= 0; size <= 2; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; msp_ret = rdata_w; r1 <= r1 + 2; mealy_state <= mealy_arch_state(msp_ret);  end end
    // 00000062: mov
      23 : begin r12 = 16'h1111;       mealy_state = 24;
 end
    // 00000066: ret
      24 : begin     mealy_state <= 25;
if(!valid) begin addr = $signed(r1) + $signed(0); valid <= 1; write <= 0; size <= 2; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; msp_ret = rdata_w; r1 <= r1 + 2; mealy_state <= mealy_arch_state(msp_ret);  end end
    // 00000068: mov
      25 : begin r12 = 16'h2222;       mealy_state = 26;
 end
    // 0000006C: ret
      26 : begin     mealy_state <= MEALY_SENTINEL;
if(!valid) begin addr = $signed(r1) + $signed(0); valid <= 1; write <= 0; size <= 2; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; msp_ret = rdata_w; r1 <= r1 + 2; mealy_state <= mealy_arch_state(msp_ret);  end end
        default : mealy_state <= mealy_state;
      endcase
    end
  end
end
endmodule
