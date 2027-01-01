module fx (clk, rstb, setb, idle, pc, pc0, addr, size, valid, write, wdata, rdata, ready, r4_init, r5_init, r6_init, msp_tmp_init, msp_entry_init);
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
input [15:0] r4_init, r5_init, r6_init, msp_tmp_init, msp_entry_init;
wire [31:0] rdata_w = rdata;
wire [15:0] rdata_h = rdata;
wire [ 7:0] rdata_b = rdata;
reg [15:0] zero, r4, r5, r6, msp_tmp, msp_entry;
reg sr_n, sr_z, sr_c, sr_v;
reg [3:0] msp_step;
localparam integer MEALY_STATE_BITS = 6;
localparam [MEALY_STATE_BITS-1:0] MEALY_SENTINEL = 36;
localparam [MEALY_STATE_BITS-1:0] MEALY_RETURN = 37;
reg [MEALY_STATE_BITS-1:0] mealy_state;
function [6:0] mealy_state_arch;
  input [MEALY_STATE_BITS-1:0] value;
  begin
    case(value)
      0: mealy_state_arch = 'h0;
      1: mealy_state_arch = 'hE;
      2: mealy_state_arch = 'h10;
      3: mealy_state_arch = 'h12;
      4: mealy_state_arch = 'h14;
      5: mealy_state_arch = 'h1A;
      6: mealy_state_arch = 'h1C;
      7: mealy_state_arch = 'h1E;
      8: mealy_state_arch = 'h24;
      9: mealy_state_arch = 'h26;
      10: mealy_state_arch = 'h28;
      11: mealy_state_arch = 'h2A;
      12: mealy_state_arch = 'h30;
      13: mealy_state_arch = 'h32;
      14: mealy_state_arch = 'h34;
      15: mealy_state_arch = 'h36;
      16: mealy_state_arch = 'h3C;
      17: mealy_state_arch = 'h3E;
      18: mealy_state_arch = 'h40;
      19: mealy_state_arch = 'h42;
      20: mealy_state_arch = 'h44;
      21: mealy_state_arch = 'h46;
      22: mealy_state_arch = 'h4A;
      23: mealy_state_arch = 'h4E;
      24: mealy_state_arch = 'h50;
      25: mealy_state_arch = 'h52;
      26: mealy_state_arch = 'h54;
      27: mealy_state_arch = 'h5C;
      28: mealy_state_arch = 'h5E;
      29: mealy_state_arch = 'h60;
      30: mealy_state_arch = 'h68;
      31: mealy_state_arch = 'h6A;
      32: mealy_state_arch = 'h6C;
      33: mealy_state_arch = 'h6E;
      34: mealy_state_arch = 'h70;
      35: mealy_state_arch = 'h74;
      MEALY_SENTINEL: mealy_state_arch = 'h76;
      MEALY_RETURN: mealy_state_arch = msp_entry_init;
      default: mealy_state_arch = 'h76;
    endcase
  end
endfunction
assign pc = mealy_state_arch(mealy_state);
function [MEALY_STATE_BITS-1:0] mealy_arch_state;
  input [6:0] value;
  begin
    case(value)
      'h0: mealy_arch_state = 0;
      'hE: mealy_arch_state = 1;
      'h10: mealy_arch_state = 2;
      'h12: mealy_arch_state = 3;
      'h14: mealy_arch_state = 4;
      'h1A: mealy_arch_state = 5;
      'h1C: mealy_arch_state = 6;
      'h1E: mealy_arch_state = 7;
      'h24: mealy_arch_state = 8;
      'h26: mealy_arch_state = 9;
      'h28: mealy_arch_state = 10;
      'h2A: mealy_arch_state = 11;
      'h30: mealy_arch_state = 12;
      'h32: mealy_arch_state = 13;
      'h34: mealy_arch_state = 14;
      'h36: mealy_arch_state = 15;
      'h3C: mealy_arch_state = 16;
      'h3E: mealy_arch_state = 17;
      'h40: mealy_arch_state = 18;
      'h42: mealy_arch_state = 19;
      'h44: mealy_arch_state = 20;
      'h46: mealy_arch_state = 21;
      'h4A: mealy_arch_state = 22;
      'h4E: mealy_arch_state = 23;
      'h50: mealy_arch_state = 24;
      'h52: mealy_arch_state = 25;
      'h54: mealy_arch_state = 26;
      'h5C: mealy_arch_state = 27;
      'h5E: mealy_arch_state = 28;
      'h60: mealy_arch_state = 29;
      'h68: mealy_arch_state = 30;
      'h6A: mealy_arch_state = 31;
      'h6C: mealy_arch_state = 32;
      'h6E: mealy_arch_state = 33;
      'h70: mealy_arch_state = 34;
      'h74: mealy_arch_state = 35;
      'h76: mealy_arch_state = MEALY_SENTINEL;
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
      mealy_state <= (pc0 == msp_entry_init) ? MEALY_RETURN : (pc0 > 'h74) ? MEALY_SENTINEL : mealy_arch_state(pc0);
      r4 <= r4_init;
      r5 <= r5_init;
      r6 <= r6_init;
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
      0 : begin r5 = 16'h1010;     // 00000004: clr
r6 = 16'd0;     // 00000006: mov
r4 = 16'h0005;     // 0000000A: cmp
msp_tmp = (r4 - 16'h0005); sr_n = msp_tmp[15]; sr_z = (msp_tmp == 16'd0); sr_c = ({1'b0, r4} + {1'b0, ~16'h0005} + 1'b1) > 17'h0ffff; sr_v = (r4[15] != 1'b0) && (r4[15] != msp_tmp[15]);        mealy_state = 1;
 end
    // 0000000E: jnz
      1 : begin     mealy_state <= 2;
if(!sr_z) mealy_state <= 34;  end
    // 00000010: jz
      2 : begin     mealy_state <= 3;
if(sr_z) mealy_state <= 4;  end
    // 00000012: jmp
      3 : begin     mealy_state <= 4;
mealy_state <= 34;  end
    // 00000014: inc
      4 : begin msp_tmp = r6 + 1; sr_n = msp_tmp[15]; sr_z = (msp_tmp == 16'd0); sr_c = 1'b1; sr_v = (!r6[15] && msp_tmp[15]); r6 = msp_tmp;      // 00000016: clr
r4 = 16'd0;     // 00000018: cmp
msp_tmp = (r4 - 16'h0001); sr_n = msp_tmp[15]; sr_z = (msp_tmp == 16'd0); sr_c = ({1'b0, r4} + {1'b0, ~16'h0001} + 1'b1) > 17'h0ffff; sr_v = (r4[15] != 1'b0) && (r4[15] != msp_tmp[15]);        mealy_state = 5;
 end
    // 0000001A: jn
      5 : begin     mealy_state <= 6;
if(sr_n) mealy_state <= 7;  end
    // 0000001C: jmp
      6 : begin     mealy_state <= 7;
mealy_state <= 34;  end
    // 0000001E: inc
      7 : begin msp_tmp = r6 + 1; sr_n = msp_tmp[15]; sr_z = (msp_tmp == 16'd0); sr_c = 1'b1; sr_v = (!r6[15] && msp_tmp[15]); r6 = msp_tmp;      // 00000020: mov
r4 = 16'hFFFF;     // 00000022: cmp
msp_tmp = (r4 - 16'h0001); sr_n = msp_tmp[15]; sr_z = (msp_tmp == 16'd0); sr_c = ({1'b0, r4} + {1'b0, ~16'h0001} + 1'b1) > 17'h0ffff; sr_v = (r4[15] != 1'b0) && (r4[15] != msp_tmp[15]);        mealy_state = 8;
 end
    // 00000024: jge
      8 : begin     mealy_state <= 9;
if(sr_n == sr_v) mealy_state <= 34;  end
    // 00000026: jl
      9 : begin     mealy_state <= 10;
if(sr_n != sr_v) mealy_state <= 11;  end
    // 00000028: jmp
      10 : begin     mealy_state <= 11;
mealy_state <= 34;  end
    // 0000002A: inc
      11 : begin msp_tmp = r6 + 1; sr_n = msp_tmp[15]; sr_z = (msp_tmp == 16'd0); sr_c = 1'b1; sr_v = (!r6[15] && msp_tmp[15]); r6 = msp_tmp;      // 0000002C: mov
r4 = 16'h0001;     // 0000002E: cmp
msp_tmp = (r4 - 16'hFFFF); sr_n = msp_tmp[15]; sr_z = (msp_tmp == 16'd0); sr_c = ({1'b0, r4} + {1'b0, ~16'hFFFF} + 1'b1) > 17'h0ffff; sr_v = (r4[15] != 1'b1) && (r4[15] != msp_tmp[15]);        mealy_state = 12;
 end
    // 00000030: jl
      12 : begin     mealy_state <= 13;
if(sr_n != sr_v) mealy_state <= 34;  end
    // 00000032: jge
      13 : begin     mealy_state <= 14;
if(sr_n == sr_v) mealy_state <= 15;  end
    // 00000034: jmp
      14 : begin     mealy_state <= 15;
mealy_state <= 34;  end
    // 00000036: inc
      15 : begin msp_tmp = r6 + 1; sr_n = msp_tmp[15]; sr_z = (msp_tmp == 16'd0); sr_c = 1'b1; sr_v = (!r6[15] && msp_tmp[15]); r6 = msp_tmp;      // 00000038: mov
r4 = 16'hFFFF;     // 0000003A: inc
msp_tmp = r4 + 1; sr_n = msp_tmp[15]; sr_z = (msp_tmp == 16'd0); sr_c = 1'b1; sr_v = (!r4[15] && msp_tmp[15]); r4 = msp_tmp;        mealy_state = 16;
 end
    // 0000003C: jnc
      16 : begin     mealy_state <= 17;
if(!sr_c) mealy_state <= 34;  end
    // 0000003E: jnz
      17 : begin     mealy_state <= 18;
if(!sr_z) mealy_state <= 34;  end
    // 00000040: jz
      18 : begin     mealy_state <= 19;
if(sr_z) mealy_state <= 20;  end
    // 00000042: jmp
      19 : begin     mealy_state <= 20;
mealy_state <= 34;  end
    // 00000044: inc
      20 : begin msp_tmp = r6 + 1; sr_n = msp_tmp[15]; sr_z = (msp_tmp == 16'd0); sr_c = 1'b1; sr_v = (!r6[15] && msp_tmp[15]); r6 = msp_tmp;        mealy_state = 21;
 end
    // 00000046: mov
      21 : begin     mealy_state <= 22;
if(!valid) begin addr = $signed(0) + $signed(r5); valid <= 1; write <= 1; size <= 2; wdata <= r4; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; end end
    // 0000004A: mov
      22 : begin r4 = 16'h0001;     // 0000004C: decd
msp_tmp = r4 - 2; sr_n = msp_tmp[15]; sr_z = (msp_tmp == 16'd0); sr_c = ($unsigned(r4) > 16'd2); sr_v = (r4[15] && !msp_tmp[15]); r4 = msp_tmp;        mealy_state = 23;
 end
    // 0000004E: jc
      23 : begin     mealy_state <= 24;
if(sr_c) mealy_state <= 34;  end
    // 00000050: jnc
      24 : begin     mealy_state <= 25;
if(!sr_c) mealy_state <= 26;  end
    // 00000052: jmp
      25 : begin     mealy_state <= 26;
mealy_state <= 34;  end
    // 00000054: inc
      26 : begin msp_tmp = r6 + 1; sr_n = msp_tmp[15]; sr_z = (msp_tmp == 16'd0); sr_c = 1'b1; sr_v = (!r6[15] && msp_tmp[15]); r6 = msp_tmp;      // 00000056: mov
r4 = 16'h7FFF;     // 0000005A: inc
msp_tmp = r4 + 1; sr_n = msp_tmp[15]; sr_z = (msp_tmp == 16'd0); sr_c = 1'b1; sr_v = (!r4[15] && msp_tmp[15]); r4 = msp_tmp;        mealy_state = 27;
 end
    // 0000005C: jge
      27 : begin     mealy_state <= 28;
if(sr_n == sr_v) mealy_state <= 29;  end
    // 0000005E: jmp
      28 : begin     mealy_state <= 29;
mealy_state <= 34;  end
    // 00000060: inc
      29 : begin msp_tmp = r6 + 1; sr_n = msp_tmp[15]; sr_z = (msp_tmp == 16'd0); sr_c = 1'b1; sr_v = (!r6[15] && msp_tmp[15]); r6 = msp_tmp;      // 00000062: mov
r4 = 16'h8000;     // 00000066: dec
msp_tmp = r4 - 1; sr_n = msp_tmp[15]; sr_z = (msp_tmp == 16'd0); sr_c = ($unsigned(r4) > 16'd1); sr_v = (r4[15] && !msp_tmp[15]); r4 = msp_tmp;        mealy_state = 30;
 end
    // 00000068: jl
      30 : begin     mealy_state <= 31;
if(sr_n != sr_v) mealy_state <= 32;  end
    // 0000006A: jmp
      31 : begin     mealy_state <= 32;
mealy_state <= 34;  end
    // 0000006C: inc
      32 : begin msp_tmp = r6 + 1; sr_n = msp_tmp[15]; sr_z = (msp_tmp == 16'd0); sr_c = 1'b1; sr_v = (!r6[15] && msp_tmp[15]); r6 = msp_tmp;        mealy_state = 33;
 end
    // 0000006E: jmp
      33 : begin     mealy_state <= 34;
mealy_state <= 35;  end
    // 00000070: mov
      34 : begin r6 = 16'hDEAD;       mealy_state = 35;
 end
    // 00000074: mov
      35 : begin     mealy_state <= MEALY_SENTINEL;
if(!valid) begin addr = $signed(2) + $signed(r5); valid <= 1; write <= 1; size <= 2; wdata <= r6; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; end end
        default : mealy_state <= mealy_state;
      endcase
    end
  end
end
endmodule
