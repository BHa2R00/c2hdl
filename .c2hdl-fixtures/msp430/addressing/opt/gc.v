module fx (clk, rstb, setb, idle, pc, pc0, addr, size, valid, write, wdata, rdata, ready, r0_init, r4_init, r5_init, r6_init, r7_init, r8_init, r9_init, r10_init, r11_init, r13_init, r14_init, r15_init, msp_tmp_init, msp_ld_init, msp_entry_init);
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
input [15:0] r0_init, r4_init, r5_init, r6_init, r7_init, r8_init, r9_init, r10_init, r11_init, r13_init, r14_init, r15_init, msp_tmp_init, msp_ld_init, msp_entry_init;
wire [31:0] rdata_w = rdata;
wire [15:0] rdata_h = rdata;
wire [ 7:0] rdata_b = rdata;
reg [15:0] zero, r0, r4, r5, r6, r7, r8, r9, r10, r11, r13, r14, r15, msp_tmp, msp_ld, msp_entry;
reg sr_n, sr_z, sr_c, sr_v;
reg [3:0] msp_step;
localparam integer MEALY_STATE_BITS = 5;
localparam [MEALY_STATE_BITS-1:0] MEALY_SENTINEL = 28;
localparam [MEALY_STATE_BITS-1:0] MEALY_RETURN = 29;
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
      5: mealy_state_arch = 'h18;
      6: mealy_state_arch = 'h1C;
      7: mealy_state_arch = 'h26;
      8: mealy_state_arch = 'h2A;
      9: mealy_state_arch = 'h2C;
      10: mealy_state_arch = 'h30;
      11: mealy_state_arch = 'h34;
      12: mealy_state_arch = 'h36;
      13: mealy_state_arch = 'h3A;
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
      26: mealy_state_arch = 'h6A;
      27: mealy_state_arch = 'h6E;
      MEALY_SENTINEL: mealy_state_arch = 'h70;
      MEALY_RETURN: mealy_state_arch = msp_entry_init;
      default: mealy_state_arch = 'h70;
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
      'h18: mealy_arch_state = 5;
      'h1C: mealy_arch_state = 6;
      'h26: mealy_arch_state = 7;
      'h2A: mealy_arch_state = 8;
      'h2C: mealy_arch_state = 9;
      'h30: mealy_arch_state = 10;
      'h34: mealy_arch_state = 11;
      'h36: mealy_arch_state = 12;
      'h3A: mealy_arch_state = 13;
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
      'h6A: mealy_arch_state = 26;
      'h6E: mealy_arch_state = 27;
      'h70: mealy_arch_state = MEALY_SENTINEL;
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
      mealy_state <= (pc0 == msp_entry_init) ? MEALY_RETURN : (pc0 > 'h6E) ? MEALY_SENTINEL : mealy_arch_state(pc0);
      r0 <= r0_init;
      r4 <= r4_init;
      r5 <= r5_init;
      r6 <= r6_init;
      r7 <= r7_init;
      r8 <= r8_init;
      r9 <= r9_init;
      r10 <= r10_init;
      r11 <= r11_init;
      r13 <= r13_init;
      r14 <= r14_init;
      r15 <= r15_init;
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
      0 : begin r5 = 16'h1010;       mealy_state = 1;
 end
    // 00000004: mov
      1 : begin     mealy_state <= 2;
if(!valid) begin addr = $signed(0) + $signed(r5); valid <= 1; write <= 1; size <= 2; wdata <= 16'h1234; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; end end
    // 0000000A: mov.b
      2 : begin     mealy_state <= 3;
if(!valid) begin addr = $signed(2) + $signed(r5); valid <= 1; write <= 1; size <= 1; wdata <= 16'h00AB; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; end end
    // 00000010: mov.b
      3 : begin     mealy_state <= 4;
if(!valid) begin addr = $signed(3) + $signed(r5); valid <= 1; write <= 1; size <= 1; wdata <= 16'h00CD; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; end end
    // 00000016: mov
      4 : begin     mealy_state <= 5;
if(!valid) begin addr = $signed(0) + $signed(r5); valid <= 1; write <= 0; size <= 2; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; r6 <= rdata_w; end end
    // 00000018: mov
      5 : begin     mealy_state <= 6;
if(!valid) begin addr = $signed(2) + $signed(r5); valid <= 1; write <= 0; size <= 2; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; r7 <= rdata_w; end end
    // 0000001C: mov
      6 : begin r8 = 16'hFFFF;     // 0000001E: inc
msp_tmp = r8 + 1; sr_n = msp_tmp[15]; sr_z = (msp_tmp == 16'd0); sr_c = 1'b1; sr_v = (!r8[15] && msp_tmp[15]); r8 = msp_tmp;      // 00000020: mov
r9 = 16'h7FFF;     // 00000024: inc
msp_tmp = r9 + 1; sr_n = msp_tmp[15]; sr_z = (msp_tmp == 16'd0); sr_c = 1'b1; sr_v = (!r9[15] && msp_tmp[15]); r9 = msp_tmp;        mealy_state = 7;
 end
    // 00000026: mov.b
      7 : begin     mealy_state <= 8;
if(!valid) begin addr = $signed(3) + $signed(r5); valid <= 1; write <= 0; size <= 1; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; r10 <= {8'd0, rdata_b}; end end
    // 0000002A: sxt
      8 : begin r10 = {{8{r10[7]}},r10[7:0]};       mealy_state = 9;
 end
    // 0000002C: mov
      9 : begin     mealy_state <= 10;
if(!valid) begin addr = $signed(4112) + $signed(0); valid <= 1; write <= 0; size <= 2; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; r11 <= rdata_w; end end
    // 00000030: mov
      10 : begin r13 = 16'h1012;       mealy_state = 11;
 end
    // 00000034: mov
      11 : begin     mealy_state <= 12;
if(!valid) begin addr = $signed(0) + $signed(r13); valid <= 1; write <= 0; size <= 2; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; r14 <= rdata_w; end end
    // 00000036: mov
      12 : begin r15 = 16'h1010;       mealy_state = 13;
 end
    // 0000003A: mov
      13 : begin     mealy_state <= 14;
if(!valid) begin addr = $signed(0) + $signed(r15); valid <= 1; write <= 0; size <= 2; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; r4 <= rdata_w; end if(ready) begin r15 <= r15 + 2; end end
    // 0000003C: mov
      14 : begin r5 = 16'h1020;       mealy_state = 15;
 end
    // 00000040: mov
      15 : begin     mealy_state <= 16;
if(!valid) begin addr = $signed(0) + $signed(r5); valid <= 1; write <= 1; size <= 2; wdata <= r6; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; end end
    // 00000044: mov
      16 : begin     mealy_state <= 17;
if(!valid) begin addr = $signed(2) + $signed(r5); valid <= 1; write <= 1; size <= 2; wdata <= r7; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; end end
    // 00000048: mov
      17 : begin     mealy_state <= 18;
if(!valid) begin addr = $signed(4) + $signed(r5); valid <= 1; write <= 1; size <= 2; wdata <= r8; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; end end
    // 0000004C: mov
      18 : begin     mealy_state <= 19;
if(!valid) begin addr = $signed(6) + $signed(r5); valid <= 1; write <= 1; size <= 2; wdata <= r9; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; end end
    // 00000050: mov
      19 : begin     mealy_state <= 20;
if(!valid) begin addr = $signed(8) + $signed(r5); valid <= 1; write <= 1; size <= 2; wdata <= r10; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; end end
    // 00000054: mov
      20 : begin     mealy_state <= 21;
if(!valid) begin addr = $signed(10) + $signed(r5); valid <= 1; write <= 1; size <= 2; wdata <= r11; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; end end
    // 00000058: mov
      21 : begin     mealy_state <= 22;
if(!valid) begin addr = $signed(12) + $signed(r5); valid <= 1; write <= 1; size <= 2; wdata <= r14; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; end end
    // 0000005C: mov
      22 : begin     mealy_state <= 23;
if(!valid) begin addr = $signed(14) + $signed(r5); valid <= 1; write <= 1; size <= 2; wdata <= r4; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; end end
    // 00000060: mov
      23 : begin     mealy_state <= 24;
if(!valid) begin addr = $signed(16) + $signed(r5); valid <= 1; write <= 1; size <= 2; wdata <= r15; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; end end
    // 00000064: mov
      24 : begin r15 = 16'h1010;       mealy_state = 25;
 end
    // 00000068: mov.b
      25 : begin     mealy_state <= 26;
if(!valid) begin addr = $signed(0) + $signed(r15); valid <= 1; write <= 0; size <= 1; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; r4 <= {8'd0, rdata_b}; end if(ready) begin r15 <= r15 + 1; end end
    // 0000006A: mov
      26 : begin     mealy_state <= 27;
if(!valid) begin addr = $signed(18) + $signed(r5); valid <= 1; write <= 1; size <= 2; wdata <= r4; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; end end
    // 0000006E: mov
      27 : begin     mealy_state <= MEALY_SENTINEL;
if(!valid) begin addr = $signed(20) + $signed(r5); valid <= 1; write <= 1; size <= 2; wdata <= r15; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; end end
        default : mealy_state <= mealy_state;
      endcase
    end
  end
end
endmodule
