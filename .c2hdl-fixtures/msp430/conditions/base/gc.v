module fx (clk, rstb, setb, idle, pc, pc0, addr, size, valid, write, wdata, rdata, ready, r4_init, r5_init, r6_init, msp_tmp_init, msp_entry_init);
input clk, rstb;
input setb;
output reg idle;
output reg [6:0] pc;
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
      pc <= (pc0 > 'h74) ? 'h74 + 2 : pc0;
      r4 <= r4_init;
      r5 <= r5_init;
      r6 <= r6_init;
      msp_tmp <= msp_tmp_init;
      msp_entry <= msp_entry_init;
      msp_step <= 4'd0;
      idle <= 0;
    end
    else if(!idle) begin
      pc <= (pc > 'h74) ? 'h74 + 2 : pc + 2;
      if(pc == msp_entry_init) idle <= 1;
      case(pc)
    // 00000000: mov
'h00000000 : begin pc <= pc + 4; r5 <= 16'h1010; end
    // 00000004: clr
'h00000004 : begin pc <= pc + 2; r6 <= 16'd0; end
    // 00000006: mov
'h00000006 : begin pc <= pc + 4; r4 <= 16'h0005; end
    // 0000000A: cmp
'h0000000A : begin pc <= pc + 4; msp_tmp = (r4 - 16'h0005); sr_n <= msp_tmp[15]; sr_z <= (msp_tmp == 16'd0); sr_c <= ({1'b0, r4} + {1'b0, ~16'h0005} + 1'b1) > 17'h0ffff; sr_v <= (r4[15] != 1'b0) && (r4[15] != msp_tmp[15]);  end
    // 0000000E: jnz
'h0000000E : begin pc <= pc + 2; if(!sr_z) pc <= 'h70; end
    // 00000010: jz
'h00000010 : begin pc <= pc + 2; if(sr_z) pc <= 'h14; end
    // 00000012: jmp
'h00000012 : begin pc <= pc + 2; pc <= 'h70; end
    // 00000014: inc
'h00000014 : begin pc <= pc + 2; msp_tmp = r6 + 1; sr_n <= msp_tmp[15]; sr_z <= (msp_tmp == 16'd0); sr_c <= 1'b1; sr_v <= (!r6[15] && msp_tmp[15]); r6 <= msp_tmp;  end
    // 00000016: clr
'h00000016 : begin pc <= pc + 2; r4 <= 16'd0; end
    // 00000018: cmp
'h00000018 : begin pc <= pc + 2; msp_tmp = (r4 - 16'h0001); sr_n <= msp_tmp[15]; sr_z <= (msp_tmp == 16'd0); sr_c <= ({1'b0, r4} + {1'b0, ~16'h0001} + 1'b1) > 17'h0ffff; sr_v <= (r4[15] != 1'b0) && (r4[15] != msp_tmp[15]);  end
    // 0000001A: jn
'h0000001A : begin pc <= pc + 2; if(sr_n) pc <= 'h1E; end
    // 0000001C: jmp
'h0000001C : begin pc <= pc + 2; pc <= 'h70; end
    // 0000001E: inc
'h0000001E : begin pc <= pc + 2; msp_tmp = r6 + 1; sr_n <= msp_tmp[15]; sr_z <= (msp_tmp == 16'd0); sr_c <= 1'b1; sr_v <= (!r6[15] && msp_tmp[15]); r6 <= msp_tmp;  end
    // 00000020: mov
'h00000020 : begin pc <= pc + 2; r4 <= 16'hFFFF; end
    // 00000022: cmp
'h00000022 : begin pc <= pc + 2; msp_tmp = (r4 - 16'h0001); sr_n <= msp_tmp[15]; sr_z <= (msp_tmp == 16'd0); sr_c <= ({1'b0, r4} + {1'b0, ~16'h0001} + 1'b1) > 17'h0ffff; sr_v <= (r4[15] != 1'b0) && (r4[15] != msp_tmp[15]);  end
    // 00000024: jge
'h00000024 : begin pc <= pc + 2; if(sr_n == sr_v) pc <= 'h70; end
    // 00000026: jl
'h00000026 : begin pc <= pc + 2; if(sr_n != sr_v) pc <= 'h2A; end
    // 00000028: jmp
'h00000028 : begin pc <= pc + 2; pc <= 'h70; end
    // 0000002A: inc
'h0000002A : begin pc <= pc + 2; msp_tmp = r6 + 1; sr_n <= msp_tmp[15]; sr_z <= (msp_tmp == 16'd0); sr_c <= 1'b1; sr_v <= (!r6[15] && msp_tmp[15]); r6 <= msp_tmp;  end
    // 0000002C: mov
'h0000002C : begin pc <= pc + 2; r4 <= 16'h0001; end
    // 0000002E: cmp
'h0000002E : begin pc <= pc + 2; msp_tmp = (r4 - 16'hFFFF); sr_n <= msp_tmp[15]; sr_z <= (msp_tmp == 16'd0); sr_c <= ({1'b0, r4} + {1'b0, ~16'hFFFF} + 1'b1) > 17'h0ffff; sr_v <= (r4[15] != 1'b1) && (r4[15] != msp_tmp[15]);  end
    // 00000030: jl
'h00000030 : begin pc <= pc + 2; if(sr_n != sr_v) pc <= 'h70; end
    // 00000032: jge
'h00000032 : begin pc <= pc + 2; if(sr_n == sr_v) pc <= 'h36; end
    // 00000034: jmp
'h00000034 : begin pc <= pc + 2; pc <= 'h70; end
    // 00000036: inc
'h00000036 : begin pc <= pc + 2; msp_tmp = r6 + 1; sr_n <= msp_tmp[15]; sr_z <= (msp_tmp == 16'd0); sr_c <= 1'b1; sr_v <= (!r6[15] && msp_tmp[15]); r6 <= msp_tmp;  end
    // 00000038: mov
'h00000038 : begin pc <= pc + 2; r4 <= 16'hFFFF; end
    // 0000003A: inc
'h0000003A : begin pc <= pc + 2; msp_tmp = r4 + 1; sr_n <= msp_tmp[15]; sr_z <= (msp_tmp == 16'd0); sr_c <= 1'b1; sr_v <= (!r4[15] && msp_tmp[15]); r4 <= msp_tmp;  end
    // 0000003C: jnc
'h0000003C : begin pc <= pc + 2; if(!sr_c) pc <= 'h70; end
    // 0000003E: jnz
'h0000003E : begin pc <= pc + 2; if(!sr_z) pc <= 'h70; end
    // 00000040: jz
'h00000040 : begin pc <= pc + 2; if(sr_z) pc <= 'h44; end
    // 00000042: jmp
'h00000042 : begin pc <= pc + 2; pc <= 'h70; end
    // 00000044: inc
'h00000044 : begin pc <= pc + 2; msp_tmp = r6 + 1; sr_n <= msp_tmp[15]; sr_z <= (msp_tmp == 16'd0); sr_c <= 1'b1; sr_v <= (!r6[15] && msp_tmp[15]); r6 <= msp_tmp;  end
    // 00000046: mov
'h00000046 : begin pc <= pc + 4; if(!valid) begin addr = $signed(0) + $signed(r5); valid <= 1; write <= 1; size <= 2; wdata <= r4; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; end end
    // 0000004A: mov
'h0000004A : begin pc <= pc + 2; r4 <= 16'h0001; end
    // 0000004C: decd
'h0000004C : begin pc <= pc + 2; msp_tmp = r4 - 2; sr_n <= msp_tmp[15]; sr_z <= (msp_tmp == 16'd0); sr_c <= ($unsigned(r4) > 16'd2); sr_v <= (r4[15] && !msp_tmp[15]); r4 <= msp_tmp;  end
    // 0000004E: jc
'h0000004E : begin pc <= pc + 2; if(sr_c) pc <= 'h70; end
    // 00000050: jnc
'h00000050 : begin pc <= pc + 2; if(!sr_c) pc <= 'h54; end
    // 00000052: jmp
'h00000052 : begin pc <= pc + 2; pc <= 'h70; end
    // 00000054: inc
'h00000054 : begin pc <= pc + 2; msp_tmp = r6 + 1; sr_n <= msp_tmp[15]; sr_z <= (msp_tmp == 16'd0); sr_c <= 1'b1; sr_v <= (!r6[15] && msp_tmp[15]); r6 <= msp_tmp;  end
    // 00000056: mov
'h00000056 : begin pc <= pc + 4; r4 <= 16'h7FFF; end
    // 0000005A: inc
'h0000005A : begin pc <= pc + 2; msp_tmp = r4 + 1; sr_n <= msp_tmp[15]; sr_z <= (msp_tmp == 16'd0); sr_c <= 1'b1; sr_v <= (!r4[15] && msp_tmp[15]); r4 <= msp_tmp;  end
    // 0000005C: jge
'h0000005C : begin pc <= pc + 2; if(sr_n == sr_v) pc <= 'h60; end
    // 0000005E: jmp
'h0000005E : begin pc <= pc + 2; pc <= 'h70; end
    // 00000060: inc
'h00000060 : begin pc <= pc + 2; msp_tmp = r6 + 1; sr_n <= msp_tmp[15]; sr_z <= (msp_tmp == 16'd0); sr_c <= 1'b1; sr_v <= (!r6[15] && msp_tmp[15]); r6 <= msp_tmp;  end
    // 00000062: mov
'h00000062 : begin pc <= pc + 4; r4 <= 16'h8000; end
    // 00000066: dec
'h00000066 : begin pc <= pc + 2; msp_tmp = r4 - 1; sr_n <= msp_tmp[15]; sr_z <= (msp_tmp == 16'd0); sr_c <= ($unsigned(r4) > 16'd1); sr_v <= (r4[15] && !msp_tmp[15]); r4 <= msp_tmp;  end
    // 00000068: jl
'h00000068 : begin pc <= pc + 2; if(sr_n != sr_v) pc <= 'h6C; end
    // 0000006A: jmp
'h0000006A : begin pc <= pc + 2; pc <= 'h70; end
    // 0000006C: inc
'h0000006C : begin pc <= pc + 2; msp_tmp = r6 + 1; sr_n <= msp_tmp[15]; sr_z <= (msp_tmp == 16'd0); sr_c <= 1'b1; sr_v <= (!r6[15] && msp_tmp[15]); r6 <= msp_tmp;  end
    // 0000006E: jmp
'h0000006E : begin pc <= pc + 2; pc <= 'h74; end
    // 00000070: mov
'h00000070 : begin pc <= pc + 4; r6 <= 16'hDEAD; end
    // 00000074: mov
'h00000074 : begin pc <= pc + 2; if(!valid) begin addr = $signed(2) + $signed(r5); valid <= 1; write <= 1; size <= 2; wdata <= r6; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; end end
        default : pc <= pc;
      endcase
    end
  end
end
endmodule
