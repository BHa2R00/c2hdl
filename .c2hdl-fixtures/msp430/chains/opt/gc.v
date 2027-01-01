module fx (clk, rstb, setb, idle, pc, pc0, addr, size, valid, write, wdata, rdata, ready, r5_init, r11_init, r12_init, r13_init, r14_init, r15_init, msp_tmp_init, msp_entry_init);
input clk, rstb;
input setb;
output reg idle;
output wire [5:0] pc;
input [5:0] pc0;
output reg [15:0] addr;
output reg [2:0] size;
output reg valid, write;
output reg [15:0] wdata;
input [15:0] rdata;
input ready;
input [15:0] r5_init, r11_init, r12_init, r13_init, r14_init, r15_init, msp_tmp_init, msp_entry_init;
wire [31:0] rdata_w = rdata;
wire [15:0] rdata_h = rdata;
wire [ 7:0] rdata_b = rdata;
reg [15:0] zero, r5, r11, r12, r13, r14, r15, msp_tmp, msp_entry;
reg sr_n, sr_z, sr_c, sr_v;
reg [3:0] msp_step;
localparam integer MEALY_STATE_BITS = 4;
localparam [MEALY_STATE_BITS-1:0] MEALY_SENTINEL = 11;
localparam [MEALY_STATE_BITS-1:0] MEALY_RETURN = 12;
reg [MEALY_STATE_BITS-1:0] mealy_state;
function [5:0] mealy_state_arch;
  input [MEALY_STATE_BITS-1:0] value;
  begin
    case(value)
      0: mealy_state_arch = 'h0;
      1: mealy_state_arch = 'hC;
      2: mealy_state_arch = 'h10;
      3: mealy_state_arch = 'h16;
      4: mealy_state_arch = 'h1A;
      5: mealy_state_arch = 'h22;
      6: mealy_state_arch = 'h26;
      7: mealy_state_arch = 'h2E;
      8: mealy_state_arch = 'h32;
      9: mealy_state_arch = 'h38;
      10: mealy_state_arch = 'h3C;
      MEALY_SENTINEL: mealy_state_arch = 'h3E;
      MEALY_RETURN: mealy_state_arch = msp_entry_init;
      default: mealy_state_arch = 'h3E;
    endcase
  end
endfunction
assign pc = mealy_state_arch(mealy_state);
function [MEALY_STATE_BITS-1:0] mealy_arch_state;
  input [5:0] value;
  begin
    case(value)
      'h0: mealy_arch_state = 0;
      'hC: mealy_arch_state = 1;
      'h10: mealy_arch_state = 2;
      'h16: mealy_arch_state = 3;
      'h1A: mealy_arch_state = 4;
      'h22: mealy_arch_state = 5;
      'h26: mealy_arch_state = 6;
      'h2E: mealy_arch_state = 7;
      'h32: mealy_arch_state = 8;
      'h38: mealy_arch_state = 9;
      'h3C: mealy_arch_state = 10;
      'h3E: mealy_arch_state = MEALY_SENTINEL;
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
      mealy_state <= (pc0 == msp_entry_init) ? MEALY_RETURN : (pc0 > 'h3C) ? MEALY_SENTINEL : mealy_arch_state(pc0);
      r5 <= r5_init;
      r11 <= r11_init;
      r12 <= r12_init;
      r13 <= r13_init;
      r14 <= r14_init;
      r15 <= r15_init;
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
      0 : begin r5 = 16'h1010;     // 00000004: mov
r11 = 16'h1234;     // 00000008: mov
r12 = r11;     // 0000000A: mov
r13 = r12;       mealy_state = 1;
 end
    // 0000000C: mov
      1 : begin     mealy_state <= 2;
if(!valid) begin addr = $signed(0) + $signed(r5); valid <= 1; write <= 1; size <= 2; wdata <= r13; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; end end
    // 00000010: mov
      2 : begin r11 = 16'h0001;     // 00000012: mov
r12 = r11;     // 00000014: mov
r13 = r12;       mealy_state = 3;
 end
    // 00000016: mov
      3 : begin     mealy_state <= 4;
if(!valid) begin addr = $signed(2) + $signed(r5); valid <= 1; write <= 1; size <= 2; wdata <= r13; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; end end
    // 0000001A: mov
      4 : begin r11 = 16'h7FFF;     // 0000001E: inc
msp_tmp = r11 + 1; sr_n = msp_tmp[15]; sr_z = (msp_tmp == 16'd0); sr_c = 1'b1; sr_v = (!r11[15] && msp_tmp[15]); r11 = msp_tmp;      // 00000020: mov
r12 = r11;       mealy_state = 5;
 end
    // 00000022: mov
      5 : begin     mealy_state <= 6;
if(!valid) begin addr = $signed(4) + $signed(r5); valid <= 1; write <= 1; size <= 2; wdata <= r12; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; end end
    // 00000026: mov
      6 : begin r14 = 16'h00AB;     // 0000002A: mov
r15 = r14;     // 0000002C: mov
r13 = r15;       mealy_state = 7;
 end
    // 0000002E: mov
      7 : begin     mealy_state <= 8;
if(!valid) begin addr = $signed(6) + $signed(r5); valid <= 1; write <= 1; size <= 2; wdata <= r13; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; end end
    // 00000032: mov
      8 : begin r11 = 16'h55AA;     // 00000036: mov
r12 = r11;       mealy_state = 9;
 end
    // 00000038: mov
      9 : begin     mealy_state <= 10;
if(!valid) begin addr = $signed(8) + $signed(r5); valid <= 1; write <= 1; size <= 2; wdata <= r12; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; end end
    // 0000003C: mov
      10 : begin     mealy_state <= MEALY_SENTINEL;
if(!valid) begin addr = $signed(10) + $signed(r5); valid <= 1; write <= 1; size <= 2; wdata <= r12; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; end end
        default : mealy_state <= mealy_state;
      endcase
    end
  end
end
endmodule
