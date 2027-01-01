module fx (clk, rstb, setb, idle, pc, pc0, addr, size, valid, write, wdata, rdata, ready, r0_init, r1_init, r2_init, r6_init, r14_init);
input clk, rstb;
input setb;
output reg idle;
output reg [8:0] pc;
input [8:0] pc0;
output reg [31:0] addr;
output reg [2:0] size;
output reg valid, write;
output reg [31:0] wdata;
input [31:0] rdata;
input ready;
input [31:0] r0_init, r1_init, r2_init, r6_init, r14_init;
wire [31:0] rdata_w = rdata;
wire [15:0] rdata_h = rdata;
wire [ 7:0] rdata_b = rdata;
reg [31:0] zero, r0, r1, r2, r6, r14;
reg sr_n, sr_z, sr_c, sr_v;
reg [3:0] msp_step;
reg [31:0] arm_tmp, arm_op2, arm_op1, arm_ea, arm_wb;
reg [32:0] arm_wide;
reg arm_shc;
function [32:0] arm_shift_fn;
  input [31:0] value;
  input [2:0] kind;
  input [7:0] amt;
  input carry_in;
  reg [31:0] r;
  reg c;
  integer n;
  begin
    r = value; c = carry_in; n = 0;
    if (kind == 3'd0) begin
      if (amt == 0) begin r = value; c = carry_in; end
      else if (amt < 32) begin r = value << amt; c = (value >> (32 - amt)) & 1; end
      else if (amt == 32) begin r = 0; c = value[0]; end
      else begin r = 0; c = 0; end
    end else if (kind == 3'd1) begin
      if (amt == 0) begin r = value; c = carry_in; end
      else if (amt < 32) begin r = value >> amt; c = (value >> (amt - 1)) & 1; end
      else if (amt == 32) begin r = 0; c = value[31]; end
      else begin r = 0; c = 0; end
    end else if (kind == 3'd2) begin
      if (amt == 0) begin r = value; c = carry_in; end
      else if (amt < 32) begin r = $signed(value) >>> amt; c = (value >> (amt - 1)) & 1; end
      else begin r = {32{value[31]}}; c = value[31]; end
    end else if (kind == 3'd3) begin
      if (amt == 0) begin r = value; c = carry_in; end
      else begin n = amt & 31;
        if (n == 0) begin r = value; c = value[31]; end
        else begin r = (value >> n) | (value << (32 - n)); c = value[n-1]; end
      end
    end else begin
      r = {carry_in, value[31:1]}; c = value[0];
    end
    arm_shift_fn = {c, r};
  end
endfunction
always@(negedge rstb or posedge clk) begin
  if(!rstb) begin
    zero <= 32'd0;
    sr_n <= 1'b0; sr_z <= 1'b0; sr_c <= 1'b0; sr_v <= 1'b0;
    msp_step <= 4'd0;
    idle <= 1;
    valid <= 0;
    write <= 0;
    size <= 0;
    addr = 0;
  end
  else begin
    zero <= 32'd0;
    if(!setb) begin
      pc <= (pc0 > 'h128) ? 'h128 + 4 : pc0;
      r0 <= r0_init;
      r1 <= r1_init;
      r2 <= r2_init;
      r6 <= r6_init;
      r14 <= r14_init;
      msp_step <= 4'd0;
      idle <= 0;
    end
    else if(!idle) begin
      pc <= (pc > 'h128) ? 'h128 + 4 : pc + 4;
      if(pc == r14_init) idle <= 1;
      case(pc)
    // 00000000: mov r0, #4096
'h00000000 : begin pc <= pc + 4; arm_op2 = 32'h00001000; arm_shc = 1'b0; arm_tmp = arm_op2; r0 <= arm_tmp;  end
    // 00000004: mov r6, #0
'h00000004 : begin pc <= pc + 4; arm_op2 = 32'h00000000; arm_shc = sr_c; arm_tmp = arm_op2; r6 <= arm_tmp;  end
    // 00000008: mov r1, #5
'h00000008 : begin pc <= pc + 4; arm_op2 = 32'h00000005; arm_shc = sr_c; arm_tmp = arm_op2; r1 <= arm_tmp;  end
    // 0000000C: cmp r1, #5
'h0000000C : begin pc <= pc + 4; arm_op1 = r1; arm_op2 = 32'h00000005; arm_shc = sr_c; arm_wide = {1'b0, arm_op1} - {1'b0, arm_op2}; arm_tmp = arm_wide[31:0]; sr_c <= (arm_wide[32] == 1'b0); sr_v <= (arm_op1[31] != arm_op2[31]) && (arm_tmp[31] != arm_op1[31]); sr_n <= arm_tmp[31]; sr_z <= (arm_tmp == 32'd0);  end
    // 00000010: bne 0x11c <fail>
'h00000010 : begin pc <= pc + 4; if((!sr_z)) begin pc <= 'h11C;  end end
    // 00000014: beq 0x1c <_start+0x1c>
'h00000014 : begin pc <= pc + 4; if(sr_z) begin pc <= 'h1C;  end end
    // 00000018: b 0x11c <fail>
'h00000018 : begin pc <= pc + 4; pc <= 'h11C;  end
    // 0000001C: add r6, r6, #1
'h0000001C : begin pc <= pc + 4; arm_op1 = r6; arm_op2 = 32'h00000001; arm_shc = sr_c; arm_wide = {1'b0, arm_op1} + {1'b0, arm_op2}; arm_tmp = arm_wide[31:0]; r6 <= arm_tmp;  end
    // 00000020: mov r1, #0
'h00000020 : begin pc <= pc + 4; arm_op2 = 32'h00000000; arm_shc = sr_c; arm_tmp = arm_op2; r1 <= arm_tmp;  end
    // 00000024: cmp r1, #1
'h00000024 : begin pc <= pc + 4; arm_op1 = r1; arm_op2 = 32'h00000001; arm_shc = sr_c; arm_wide = {1'b0, arm_op1} - {1'b0, arm_op2}; arm_tmp = arm_wide[31:0]; sr_c <= (arm_wide[32] == 1'b0); sr_v <= (arm_op1[31] != arm_op2[31]) && (arm_tmp[31] != arm_op1[31]); sr_n <= arm_tmp[31]; sr_z <= (arm_tmp == 32'd0);  end
    // 00000028: bpl 0x11c <fail>
'h00000028 : begin pc <= pc + 4; if((!sr_n)) begin pc <= 'h11C;  end end
    // 0000002C: bmi 0x34 <_start+0x34>
'h0000002C : begin pc <= pc + 4; if(sr_n) begin pc <= 'h34;  end end
    // 00000030: b 0x11c <fail>
'h00000030 : begin pc <= pc + 4; pc <= 'h11C;  end
    // 00000034: add r6, r6, #1
'h00000034 : begin pc <= pc + 4; arm_op1 = r6; arm_op2 = 32'h00000001; arm_shc = sr_c; arm_wide = {1'b0, arm_op1} + {1'b0, arm_op2}; arm_tmp = arm_wide[31:0]; r6 <= arm_tmp;  end
    // 00000038: mov r1, #5
'h00000038 : begin pc <= pc + 4; arm_op2 = 32'h00000005; arm_shc = sr_c; arm_tmp = arm_op2; r1 <= arm_tmp;  end
    // 0000003C: cmp r1, #10
'h0000003C : begin pc <= pc + 4; arm_op1 = r1; arm_op2 = 32'h0000000A; arm_shc = sr_c; arm_wide = {1'b0, arm_op1} - {1'b0, arm_op2}; arm_tmp = arm_wide[31:0]; sr_c <= (arm_wide[32] == 1'b0); sr_v <= (arm_op1[31] != arm_op2[31]) && (arm_tmp[31] != arm_op1[31]); sr_n <= arm_tmp[31]; sr_z <= (arm_tmp == 32'd0);  end
    // 00000040: bcs 0x11c <fail>
'h00000040 : begin pc <= pc + 4; if(sr_c) begin pc <= 'h11C;  end end
    // 00000044: bcc 0x4c <_start+0x4c>
'h00000044 : begin pc <= pc + 4; if((!sr_c)) begin pc <= 'h4C;  end end
    // 00000048: b 0x11c <fail>
'h00000048 : begin pc <= pc + 4; pc <= 'h11C;  end
    // 0000004C: add r6, r6, #1
'h0000004C : begin pc <= pc + 4; arm_op1 = r6; arm_op2 = 32'h00000001; arm_shc = sr_c; arm_wide = {1'b0, arm_op1} + {1'b0, arm_op2}; arm_tmp = arm_wide[31:0]; r6 <= arm_tmp;  end
    // 00000050: mov r1, #10
'h00000050 : begin pc <= pc + 4; arm_op2 = 32'h0000000A; arm_shc = sr_c; arm_tmp = arm_op2; r1 <= arm_tmp;  end
    // 00000054: cmp r1, #5
'h00000054 : begin pc <= pc + 4; arm_op1 = r1; arm_op2 = 32'h00000005; arm_shc = sr_c; arm_wide = {1'b0, arm_op1} - {1'b0, arm_op2}; arm_tmp = arm_wide[31:0]; sr_c <= (arm_wide[32] == 1'b0); sr_v <= (arm_op1[31] != arm_op2[31]) && (arm_tmp[31] != arm_op1[31]); sr_n <= arm_tmp[31]; sr_z <= (arm_tmp == 32'd0);  end
    // 00000058: bcc 0x11c <fail>
'h00000058 : begin pc <= pc + 4; if((!sr_c)) begin pc <= 'h11C;  end end
    // 0000005C: bcs 0x64 <_start+0x64>
'h0000005C : begin pc <= pc + 4; if(sr_c) begin pc <= 'h64;  end end
    // 00000060: b 0x11c <fail>
'h00000060 : begin pc <= pc + 4; pc <= 'h11C;  end
    // 00000064: add r6, r6, #1
'h00000064 : begin pc <= pc + 4; arm_op1 = r6; arm_op2 = 32'h00000001; arm_shc = sr_c; arm_wide = {1'b0, arm_op1} + {1'b0, arm_op2}; arm_tmp = arm_wide[31:0]; r6 <= arm_tmp;  end
    // 00000068: mov r1, #-2147483648
'h00000068 : begin pc <= pc + 4; arm_op2 = 32'h80000000; arm_shc = 1'b1; arm_tmp = arm_op2; r1 <= arm_tmp;  end
    // 0000006C: sub r1, r1, #1
'h0000006C : begin pc <= pc + 4; arm_op1 = r1; arm_op2 = 32'h00000001; arm_shc = sr_c; arm_wide = {1'b0, arm_op1} - {1'b0, arm_op2}; arm_tmp = arm_wide[31:0]; r1 <= arm_tmp;  end
    // 00000070: adds r1, r1, #1
'h00000070 : begin pc <= pc + 4; arm_op1 = r1; arm_op2 = 32'h00000001; arm_shc = sr_c; arm_wide = {1'b0, arm_op1} + {1'b0, arm_op2}; arm_tmp = arm_wide[31:0]; sr_c <= arm_wide[32]; sr_v <= (arm_op1[31] == arm_op2[31]) && (arm_tmp[31] != arm_op1[31]); r1 <= arm_tmp; sr_n <= arm_tmp[31]; sr_z <= (arm_tmp == 32'd0);  end
    // 00000074: bvc 0x11c <fail>
'h00000074 : begin pc <= pc + 4; if((!sr_v)) begin pc <= 'h11C;  end end
    // 00000078: bvs 0x80 <_start+0x80>
'h00000078 : begin pc <= pc + 4; if(sr_v) begin pc <= 'h80;  end end
    // 0000007C: b 0x11c <fail>
'h0000007C : begin pc <= pc + 4; pc <= 'h11C;  end
    // 00000080: add r6, r6, #1
'h00000080 : begin pc <= pc + 4; arm_op1 = r6; arm_op2 = 32'h00000001; arm_shc = sr_c; arm_wide = {1'b0, arm_op1} + {1'b0, arm_op2}; arm_tmp = arm_wide[31:0]; r6 <= arm_tmp;  end
    // 00000084: mov r1, #5
'h00000084 : begin pc <= pc + 4; arm_op2 = 32'h00000005; arm_shc = sr_c; arm_tmp = arm_op2; r1 <= arm_tmp;  end
    // 00000088: cmp r1, #2
'h00000088 : begin pc <= pc + 4; arm_op1 = r1; arm_op2 = 32'h00000002; arm_shc = sr_c; arm_wide = {1'b0, arm_op1} - {1'b0, arm_op2}; arm_tmp = arm_wide[31:0]; sr_c <= (arm_wide[32] == 1'b0); sr_v <= (arm_op1[31] != arm_op2[31]) && (arm_tmp[31] != arm_op1[31]); sr_n <= arm_tmp[31]; sr_z <= (arm_tmp == 32'd0);  end
    // 0000008C: bls 0x11c <fail>
'h0000008C : begin pc <= pc + 4; if(((!sr_c) || sr_z)) begin pc <= 'h11C;  end end
    // 00000090: bhi 0x98 <_start+0x98>
'h00000090 : begin pc <= pc + 4; if((sr_c && !sr_z)) begin pc <= 'h98;  end end
    // 00000094: b 0x11c <fail>
'h00000094 : begin pc <= pc + 4; pc <= 'h11C;  end
    // 00000098: add r6, r6, #1
'h00000098 : begin pc <= pc + 4; arm_op1 = r6; arm_op2 = 32'h00000001; arm_shc = sr_c; arm_wide = {1'b0, arm_op1} + {1'b0, arm_op2}; arm_tmp = arm_wide[31:0]; r6 <= arm_tmp;  end
    // 0000009C: mov r1, #5
'h0000009C : begin pc <= pc + 4; arm_op2 = 32'h00000005; arm_shc = sr_c; arm_tmp = arm_op2; r1 <= arm_tmp;  end
    // 000000A0: cmp r1, #5
'h000000A0 : begin pc <= pc + 4; arm_op1 = r1; arm_op2 = 32'h00000005; arm_shc = sr_c; arm_wide = {1'b0, arm_op1} - {1'b0, arm_op2}; arm_tmp = arm_wide[31:0]; sr_c <= (arm_wide[32] == 1'b0); sr_v <= (arm_op1[31] != arm_op2[31]) && (arm_tmp[31] != arm_op1[31]); sr_n <= arm_tmp[31]; sr_z <= (arm_tmp == 32'd0);  end
    // 000000A4: bhi 0x11c <fail>
'h000000A4 : begin pc <= pc + 4; if((sr_c && !sr_z)) begin pc <= 'h11C;  end end
    // 000000A8: bls 0xb0 <_start+0xb0>
'h000000A8 : begin pc <= pc + 4; if(((!sr_c) || sr_z)) begin pc <= 'hB0;  end end
    // 000000AC: b 0x11c <fail>
'h000000AC : begin pc <= pc + 4; pc <= 'h11C;  end
    // 000000B0: add r6, r6, #1
'h000000B0 : begin pc <= pc + 4; arm_op1 = r6; arm_op2 = 32'h00000001; arm_shc = sr_c; arm_wide = {1'b0, arm_op1} + {1'b0, arm_op2}; arm_tmp = arm_wide[31:0]; r6 <= arm_tmp;  end
    // 000000B4: mov r1, #0
'h000000B4 : begin pc <= pc + 4; arm_op2 = 32'h00000000; arm_shc = sr_c; arm_tmp = arm_op2; r1 <= arm_tmp;  end
    // 000000B8: sub r1, r1, #1
'h000000B8 : begin pc <= pc + 4; arm_op1 = r1; arm_op2 = 32'h00000001; arm_shc = sr_c; arm_wide = {1'b0, arm_op1} - {1'b0, arm_op2}; arm_tmp = arm_wide[31:0]; r1 <= arm_tmp;  end
    // 000000BC: cmp r1, #1
'h000000BC : begin pc <= pc + 4; arm_op1 = r1; arm_op2 = 32'h00000001; arm_shc = sr_c; arm_wide = {1'b0, arm_op1} - {1'b0, arm_op2}; arm_tmp = arm_wide[31:0]; sr_c <= (arm_wide[32] == 1'b0); sr_v <= (arm_op1[31] != arm_op2[31]) && (arm_tmp[31] != arm_op1[31]); sr_n <= arm_tmp[31]; sr_z <= (arm_tmp == 32'd0);  end
    // 000000C0: bge 0x11c <fail>
'h000000C0 : begin pc <= pc + 4; if((sr_n == sr_v)) begin pc <= 'h11C;  end end
    // 000000C4: blt 0xcc <_start+0xcc>
'h000000C4 : begin pc <= pc + 4; if((sr_n != sr_v)) begin pc <= 'hCC;  end end
    // 000000C8: b 0x11c <fail>
'h000000C8 : begin pc <= pc + 4; pc <= 'h11C;  end
    // 000000CC: add r6, r6, #1
'h000000CC : begin pc <= pc + 4; arm_op1 = r6; arm_op2 = 32'h00000001; arm_shc = sr_c; arm_wide = {1'b0, arm_op1} + {1'b0, arm_op2}; arm_tmp = arm_wide[31:0]; r6 <= arm_tmp;  end
    // 000000D0: mov r1, #1
'h000000D0 : begin pc <= pc + 4; arm_op2 = 32'h00000001; arm_shc = sr_c; arm_tmp = arm_op2; r1 <= arm_tmp;  end
    // 000000D4: mov r2, #0
'h000000D4 : begin pc <= pc + 4; arm_op2 = 32'h00000000; arm_shc = sr_c; arm_tmp = arm_op2; r2 <= arm_tmp;  end
    // 000000D8: sub r2, r2, #1
'h000000D8 : begin pc <= pc + 4; arm_op1 = r2; arm_op2 = 32'h00000001; arm_shc = sr_c; arm_wide = {1'b0, arm_op1} - {1'b0, arm_op2}; arm_tmp = arm_wide[31:0]; r2 <= arm_tmp;  end
    // 000000DC: cmp r1, r2
'h000000DC : begin pc <= pc + 4; arm_op1 = r1; arm_op2 = r2; arm_shc = sr_c; arm_wide = {1'b0, arm_op1} - {1'b0, arm_op2}; arm_tmp = arm_wide[31:0]; sr_c <= (arm_wide[32] == 1'b0); sr_v <= (arm_op1[31] != arm_op2[31]) && (arm_tmp[31] != arm_op1[31]); sr_n <= arm_tmp[31]; sr_z <= (arm_tmp == 32'd0);  end
    // 000000E0: ble 0x11c <fail>
'h000000E0 : begin pc <= pc + 4; if((sr_z || (sr_n != sr_v))) begin pc <= 'h11C;  end end
    // 000000E4: bgt 0xec <_start+0xec>
'h000000E4 : begin pc <= pc + 4; if(((!sr_z) && (sr_n == sr_v))) begin pc <= 'hEC;  end end
    // 000000E8: b 0x11c <fail>
'h000000E8 : begin pc <= pc + 4; pc <= 'h11C;  end
    // 000000EC: add r6, r6, #1
'h000000EC : begin pc <= pc + 4; arm_op1 = r6; arm_op2 = 32'h00000001; arm_shc = sr_c; arm_wide = {1'b0, arm_op1} + {1'b0, arm_op2}; arm_tmp = arm_wide[31:0]; r6 <= arm_tmp;  end
    // 000000F0: mov r1, #5
'h000000F0 : begin pc <= pc + 4; arm_op2 = 32'h00000005; arm_shc = sr_c; arm_tmp = arm_op2; r1 <= arm_tmp;  end
    // 000000F4: cmp r1, #5
'h000000F4 : begin pc <= pc + 4; arm_op1 = r1; arm_op2 = 32'h00000005; arm_shc = sr_c; arm_wide = {1'b0, arm_op1} - {1'b0, arm_op2}; arm_tmp = arm_wide[31:0]; sr_c <= (arm_wide[32] == 1'b0); sr_v <= (arm_op1[31] != arm_op2[31]) && (arm_tmp[31] != arm_op1[31]); sr_n <= arm_tmp[31]; sr_z <= (arm_tmp == 32'd0);  end
    // 000000F8: bgt 0x11c <fail>
'h000000F8 : begin pc <= pc + 4; if(((!sr_z) && (sr_n == sr_v))) begin pc <= 'h11C;  end end
    // 000000FC: ble 0x104 <_start+0x104>
'h000000FC : begin pc <= pc + 4; if((sr_z || (sr_n != sr_v))) begin pc <= 'h104;  end end
    // 00000100: b 0x11c <fail>
'h00000100 : begin pc <= pc + 4; pc <= 'h11C;  end
    // 00000104: add r6, r6, #1
'h00000104 : begin pc <= pc + 4; arm_op1 = r6; arm_op2 = 32'h00000001; arm_shc = sr_c; arm_wide = {1'b0, arm_op1} + {1'b0, arm_op2}; arm_tmp = arm_wide[31:0]; r6 <= arm_tmp;  end
    // 00000108: b 0x110 <_start+0x110>
'h00000108 : begin pc <= pc + 4; pc <= 'h110;  end
    // 0000010C: b 0x11c <fail>
'h0000010C : begin pc <= pc + 4; pc <= 'h11C;  end
    // 00000110: add r6, r6, #1
'h00000110 : begin pc <= pc + 4; arm_op1 = r6; arm_op2 = 32'h00000001; arm_shc = sr_c; arm_wide = {1'b0, arm_op1} + {1'b0, arm_op2}; arm_tmp = arm_wide[31:0]; r6 <= arm_tmp;  end
    // 00000114: str r6, [r0]
'h00000114 : begin pc <= pc + 4; if(!valid) begin arm_ea = r0; addr = arm_ea; valid <= 1; write <= 1; size <= 2; wdata <= r6; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; end end
    // 00000118: bx lr
'h00000118 : begin pc <= pc + 4; pc <= r14;  end
    // 0000011C: mov r6, #56832
'h0000011C : begin pc <= pc + 4; arm_op2 = 32'h0000DE00; arm_shc = 1'b0; arm_tmp = arm_op2; r6 <= arm_tmp;  end
    // 00000120: orr r6, r6, #173
'h00000120 : begin pc <= pc + 4; arm_op1 = r6; arm_op2 = 32'h000000AD; arm_shc = sr_c; arm_tmp = arm_op1 | arm_op2; r6 <= arm_tmp;  end
    // 00000124: str r6, [r0]
'h00000124 : begin pc <= pc + 4; if(!valid) begin arm_ea = r0; addr = arm_ea; valid <= 1; write <= 1; size <= 2; wdata <= r6; pc <= pc; end else if(valid && !ready) begin pc <= pc; end else if(valid && ready) begin valid <= 0; end end
    // 00000128: bx lr
'h00000128 : begin pc <= pc + 4; pc <= r14;  end
        default : pc <= pc;
      endcase
    end
  end
end
endmodule
