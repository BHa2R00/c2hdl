module fx (clk, rstb, setb, idle, pc, pc0, addr, size, valid, write, wdata, rdata, ready, r0_init, r1_init, r5_init, r6_init, r7_init, r8_init, r9_init, msp_entry_init);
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
input [15:0] r0_init, r1_init, r5_init, r6_init, r7_init, r8_init, r9_init, msp_entry_init;
wire [31:0] rdata_w = rdata;
wire [15:0] rdata_h = rdata;
wire [ 7:0] rdata_b = rdata;
reg [15:0] zero, r0, r1, r5, r6, r7, r8, r9, msp_entry;
reg sr_n, sr_z, sr_c, sr_v;
reg [3:0] msp_step;
localparam integer MEALY_STATE_BITS = 5;
localparam [MEALY_STATE_BITS-1:0] MEALY_SENTINEL = 15;
localparam [MEALY_STATE_BITS-1:0] MEALY_RETURN = 16;
reg [MEALY_STATE_BITS-1:0] mealy_state;
function [5:0] mealy_state_arch;
  input [MEALY_STATE_BITS-1:0] value;
  begin
    case(value)
      0: mealy_state_arch = 'h0;
      1: mealy_state_arch = 'h4;
      2: mealy_state_arch = 'hA;
      3: mealy_state_arch = 'h10;
      4: mealy_state_arch = 'h12;
      5: mealy_state_arch = 'h14;
      6: mealy_state_arch = 'h16;
      7: mealy_state_arch = 'h18;
      8: mealy_state_arch = 'h1C;
      9: mealy_state_arch = 'h20;
      10: mealy_state_arch = 'h24;
      11: mealy_state_arch = 'h28;
      12: mealy_state_arch = 'h2C;
      13: mealy_state_arch = 'h30;
      14: mealy_state_arch = 'h34;
      MEALY_SENTINEL: mealy_state_arch = 'h36;
      MEALY_RETURN: mealy_state_arch = msp_entry_init;
      default: mealy_state_arch = 'h36;
    endcase
  end
endfunction
assign pc = mealy_state_arch(mealy_state);
function [MEALY_STATE_BITS-1:0] mealy_arch_state;
  input [5:0] value;
  begin
    case(value)
      'h0: mealy_arch_state = 0;
      'h4: mealy_arch_state = 1;
      'hA: mealy_arch_state = 2;
      'h10: mealy_arch_state = 3;
      'h12: mealy_arch_state = 4;
      'h14: mealy_arch_state = 5;
      'h16: mealy_arch_state = 6;
      'h18: mealy_arch_state = 7;
      'h1C: mealy_arch_state = 8;
      'h20: mealy_arch_state = 9;
      'h24: mealy_arch_state = 10;
      'h28: mealy_arch_state = 11;
      'h2C: mealy_arch_state = 12;
      'h30: mealy_arch_state = 13;
      'h34: mealy_arch_state = 14;
      'h36: mealy_arch_state = MEALY_SENTINEL;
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
      mealy_state <= (pc0 == msp_entry_init) ? MEALY_RETURN : (pc0 > 'h34) ? MEALY_SENTINEL : mealy_arch_state(pc0);
      r0 <= r0_init;
      r1 <= r1_init;
      r5 <= r5_init;
      r6 <= r6_init;
      r7 <= r7_init;
      r8 <= r8_init;
      r9 <= r9_init;
      msp_entry <= msp_entry_init;
      msp_step <= 4'd0;
      idle <= 0;
    end
    else if(!idle) begin
      // c2hdl: every optimized superstate assigns its successor explicitly
      if(pc == msp_entry_init) idle <= 1;
      case(mealy_state)
    // 00000000: mov
      0 : begin r1 = 16'h1100;       mealy_state = 1;
 end
    // 00000004: mov
      1 : begin     mealy_state <= 2;
if(!valid) begin addr = $signed(0) + $signed(r1); valid <= 1; write <= 1; size <= 2; wdata <= 16'h1121; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; end end
    // 0000000A: mov
      2 : begin     mealy_state <= 3;
if(!valid) begin addr = $signed(2) + $signed(r1); valid <= 1; write <= 1; size <= 2; wdata <= 16'h3322; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; end end
    // 00000010: pop
      3 : begin     mealy_state <= 4;
if(!valid) begin addr = $signed(r1); valid <= 1; write <= 0; size <= 2; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; r5 <= rdata_w; r1 <= r1 + 2; end end
    // 00000012: mov
      4 : begin r6 = r1;       mealy_state = 5;
 end
    // 00000014: pop.b
      5 : begin     mealy_state <= 6;
if(!valid) begin addr = $signed(r1); valid <= 1; write <= 0; size <= 1; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; r7 <= {{8{1'b0}},rdata_b}; r1 <= r1 + 2; end end
    // 00000016: mov
      6 : begin r8 = r1;       mealy_state = 7;
 end
    // 00000018: mov.b
      7 : begin     mealy_state <= 8;
if(!valid) begin addr = $signed(0) + $signed(r1); valid <= 1; write <= 1; size <= 1; wdata <= r7; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; end end
    // 0000001C: mov
      8 : begin     mealy_state <= 9;
if(!valid) begin addr = $signed(2) + $signed(r1); valid <= 1; write <= 1; size <= 2; wdata <= r7; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; end end
    // 00000020: mov
      9 : begin r9 = 16'h1010;       mealy_state = 10;
 end
    // 00000024: mov
      10 : begin     mealy_state <= 11;
if(!valid) begin addr = $signed(0) + $signed(r9); valid <= 1; write <= 1; size <= 2; wdata <= r5; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; end end
    // 00000028: mov
      11 : begin     mealy_state <= 12;
if(!valid) begin addr = $signed(2) + $signed(r9); valid <= 1; write <= 1; size <= 2; wdata <= r6; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; end end
    // 0000002C: mov
      12 : begin     mealy_state <= 13;
if(!valid) begin addr = $signed(4) + $signed(r9); valid <= 1; write <= 1; size <= 2; wdata <= r7; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; end end
    // 00000030: mov
      13 : begin     mealy_state <= 14;
if(!valid) begin addr = $signed(6) + $signed(r9); valid <= 1; write <= 1; size <= 2; wdata <= r8; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; end end
    // 00000034: mov
      14 : begin     mealy_state <= MEALY_SENTINEL;
if(!valid) begin addr = $signed(8) + $signed(r9); valid <= 1; write <= 1; size <= 2; wdata <= r7; mealy_state <= mealy_state;  end else if(valid && !ready) begin mealy_state <= mealy_state;  end else if(valid && ready) begin valid <= 0; end end
        default : mealy_state <= mealy_state;
      endcase
    end
  end
end
endmodule
