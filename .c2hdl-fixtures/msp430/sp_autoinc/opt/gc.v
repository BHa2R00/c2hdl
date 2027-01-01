module fx (clk, rstb, setb, idle, pc, pc0, addr, size, valid, write, wdata, rdata, ready, r0_init, r1_init, r5_init, r6_init, r7_init, r8_init, r9_init, msp_entry_init);
input clk, rstb;
input setb;
output reg idle;
output reg [5:0] pc;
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
  end
  else begin
    zero <= 16'd0;
    if(!setb) begin
      pc <= (pc0 > 'h34) ? 'h34 + 2 : pc0;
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
      pc <= (pc > 'h34) ? 'h34 + 2 : pc + 2;
      if(pc == msp_entry_init) idle <= 1;
      case(pc)
    // 00000000: mov
'h00000000 : begin pc <= pc + 4; r1 <= 16'h1100; end
    // 00000004: mov
'h00000004 : begin pc <= pc + 6; if(!valid) begin addr = $signed(0) + $signed(r1); valid <= 1; write <= 1; size <= 2; wdata <= 16'h1121; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; end end
    // 0000000A: mov
'h0000000A : begin pc <= pc + 6; if(!valid) begin addr = $signed(2) + $signed(r1); valid <= 1; write <= 1; size <= 2; wdata <= 16'h3322; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; end end
    // 00000010: pop
'h00000010 : begin pc <= pc + 2; if(!valid) begin addr = $signed(r1); valid <= 1; write <= 0; size <= 2; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; r5 <= rdata_w; r1 <= r1 + 2; end end
    // 00000012: mov
'h00000012 : begin pc <= pc + 2; r6 <= r1; end
    // 00000014: pop.b
'h00000014 : begin pc <= pc + 2; if(!valid) begin addr = $signed(r1); valid <= 1; write <= 0; size <= 1; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; r7 <= {{8{1'b0}},rdata_b}; r1 <= r1 + 2; end end
    // 00000016: mov
'h00000016 : begin pc <= pc + 2; r8 <= r1; end
    // 00000018: mov.b
'h00000018 : begin pc <= pc + 4; if(!valid) begin addr = $signed(0) + $signed(r1); valid <= 1; write <= 1; size <= 1; wdata <= r7; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; end end
    // 0000001C: mov
'h0000001C : begin pc <= pc + 4; if(!valid) begin addr = $signed(2) + $signed(r1); valid <= 1; write <= 1; size <= 2; wdata <= r7; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; end end
    // 00000020: mov
'h00000020 : begin pc <= pc + 4; r9 <= 16'h1010; end
    // 00000024: mov
'h00000024 : begin pc <= pc + 4; if(!valid) begin addr = $signed(0) + $signed(r9); valid <= 1; write <= 1; size <= 2; wdata <= r5; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; end end
    // 00000028: mov
'h00000028 : begin pc <= pc + 4; if(!valid) begin addr = $signed(2) + $signed(r9); valid <= 1; write <= 1; size <= 2; wdata <= r6; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; end end
    // 0000002C: mov
'h0000002C : begin pc <= pc + 4; if(!valid) begin addr = $signed(4) + $signed(r9); valid <= 1; write <= 1; size <= 2; wdata <= r7; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; end end
    // 00000030: mov
'h00000030 : begin pc <= pc + 4; if(!valid) begin addr = $signed(6) + $signed(r9); valid <= 1; write <= 1; size <= 2; wdata <= r8; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; end end
    // 00000034: mov
'h00000034 : begin pc <= pc + 2; if(!valid) begin addr = $signed(8) + $signed(r9); valid <= 1; write <= 1; size <= 2; wdata <= r7; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; end end
        default : pc <= pc;
      endcase
    end
  end
end
endmodule
