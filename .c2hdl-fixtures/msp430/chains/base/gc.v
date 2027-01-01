module fx (clk, rstb, setb, idle, pc, pc0, addr, size, valid, write, wdata, rdata, ready, r5_init, r11_init, r12_init, r13_init, r14_init, r15_init, msp_tmp_init, msp_entry_init);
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
input [15:0] r5_init, r11_init, r12_init, r13_init, r14_init, r15_init, msp_tmp_init, msp_entry_init;
wire [31:0] rdata_w = rdata;
wire [15:0] rdata_h = rdata;
wire [ 7:0] rdata_b = rdata;
reg [15:0] zero, r5, r11, r12, r13, r14, r15, msp_tmp, msp_entry;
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
      pc <= (pc0 > 'h3C) ? 'h3C + 2 : pc0;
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
      pc <= (pc > 'h3C) ? 'h3C + 2 : pc + 2;
      if(pc == msp_entry_init) idle <= 1;
      case(pc)
    // 00000000: mov
'h00000000 : begin pc <= pc + 4; r5 <= 16'h1010; end
    // 00000004: mov
'h00000004 : begin pc <= pc + 4; r11 <= 16'h1234; end
    // 00000008: mov
'h00000008 : begin pc <= pc + 2; r12 <= r11; end
    // 0000000A: mov
'h0000000A : begin pc <= pc + 2; r13 <= r12; end
    // 0000000C: mov
'h0000000C : begin pc <= pc + 4; if(!valid) begin addr = $signed(0) + $signed(r5); valid <= 1; write <= 1; size <= 2; wdata <= r13; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; end end
    // 00000010: mov
'h00000010 : begin pc <= pc + 2; r11 <= 16'h0001; end
    // 00000012: mov
'h00000012 : begin pc <= pc + 2; r12 <= r11; end
    // 00000014: mov
'h00000014 : begin pc <= pc + 2; r13 <= r12; end
    // 00000016: mov
'h00000016 : begin pc <= pc + 4; if(!valid) begin addr = $signed(2) + $signed(r5); valid <= 1; write <= 1; size <= 2; wdata <= r13; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; end end
    // 0000001A: mov
'h0000001A : begin pc <= pc + 4; r11 <= 16'h7FFF; end
    // 0000001E: inc
'h0000001E : begin pc <= pc + 2; msp_tmp = r11 + 1; sr_n <= msp_tmp[15]; sr_z <= (msp_tmp == 16'd0); sr_c <= 1'b1; sr_v <= (!r11[15] && msp_tmp[15]); r11 <= msp_tmp;  end
    // 00000020: mov
'h00000020 : begin pc <= pc + 2; r12 <= r11; end
    // 00000022: mov
'h00000022 : begin pc <= pc + 4; if(!valid) begin addr = $signed(4) + $signed(r5); valid <= 1; write <= 1; size <= 2; wdata <= r12; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; end end
    // 00000026: mov
'h00000026 : begin pc <= pc + 4; r14 <= 16'h00AB; end
    // 0000002A: mov
'h0000002A : begin pc <= pc + 2; r15 <= r14; end
    // 0000002C: mov
'h0000002C : begin pc <= pc + 2; r13 <= r15; end
    // 0000002E: mov
'h0000002E : begin pc <= pc + 4; if(!valid) begin addr = $signed(6) + $signed(r5); valid <= 1; write <= 1; size <= 2; wdata <= r13; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; end end
    // 00000032: mov
'h00000032 : begin pc <= pc + 4; r11 <= 16'h55AA; end
    // 00000036: mov
'h00000036 : begin pc <= pc + 2; r12 <= r11; end
    // 00000038: mov
'h00000038 : begin pc <= pc + 4; if(!valid) begin addr = $signed(8) + $signed(r5); valid <= 1; write <= 1; size <= 2; wdata <= r12; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; end end
    // 0000003C: mov
'h0000003C : begin pc <= pc + 2; if(!valid) begin addr = $signed(10) + $signed(r5); valid <= 1; write <= 1; size <= 2; wdata <= r12; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; end end
        default : pc <= pc;
      endcase
    end
  end
end
endmodule
