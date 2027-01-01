`timescale 1ns/1ps
`include "gc.v"

module fx_tb;
localparam PC_BITS = 8;
localparam [PC_BITS-1:0] PC0 = 'h0;
localparam [PC_BITS-1:0] RA0 = 'hB8;
localparam [31:0] MEM_BASE = 32'h1000;
localparam integer MEM_WORDS = 1024;
localparam integer MAX_CYCLES = 100000;

reg clk = 0;
always #5 clk = ~clk;
reg rstb = 0;
reg setb = 0;
wire idle;
reg [PC_BITS-1:0] pc0;
wire [PC_BITS-1:0] pc;
wire [31:0] addr, wdata;
wire [2:0] size;
wire valid, write;
reg [31:0] rdata = 0;
reg ready = 0;
reg [31:0] r0_init;
reg [31:0] r1_init;
reg [31:0] r2_init;
reg [31:0] r3_init;
reg [31:0] r4_init;
reg [31:0] r5_init;
reg [31:0] r6_init;
reg [31:0] r7_init;
reg [31:0] r11_init;
reg [31:0] r13_init;
reg [31:0] r14_init;

fx dut (
  .clk(clk), .rstb(rstb), .setb(setb), .idle(idle),
  .pc(pc), .pc0(pc0), .addr(addr), .size(size),
  .valid(valid), .write(write), .wdata(wdata), .rdata(rdata), .ready(ready),
  .r0_init(r0_init),
  .r1_init(r1_init),
  .r2_init(r2_init),
  .r3_init(r3_init),
  .r4_init(r4_init),
  .r5_init(r5_init),
  .r6_init(r6_init),
  .r7_init(r7_init),
  .r11_init(r11_init),
  .r13_init(r13_init),
  .r14_init(r14_init)
);

reg [31:0] mem [0:MEM_WORDS-1];
wire mem_in_range = (addr >= MEM_BASE) && (addr < MEM_BASE + MEM_WORDS*4);
wire [31:0] mem_index = (addr - MEM_BASE) >> 2;
wire [31:0] mem_mask = (size == 2 ? 32'hffffffff : size == 1 ? 32'hffff : 32'hff) << (8*addr[1:0]);
integer ready_seed = 1;
reg mem_stall = 0;
`ifdef RANDOM_READY
always @(posedge clk) mem_stall <= ($random(ready_seed) & 3) != 0;
`endif
always @(posedge clk) begin
  if (!rstb) begin ready <= 0; rdata <= 0; end
  else begin
    ready <= valid && mem_in_range && !mem_stall;
    if (valid && mem_in_range) begin
      if (write) mem[mem_index] <= (mem[mem_index] & ~mem_mask) | ((wdata << (8*addr[1:0])) & mem_mask);
      else rdata <= mem[mem_index] >> (8*addr[1:0]);
    end
  end
end

function automatic string asm_line(input logic [7:0] value);
  case(value)
    'h0: asm_line = "00000000: mov fp, lr\n00000004: mov r0, #4096\n00000008: mov r1, #0\n0000000C: mov r2, #3";
    'h10: asm_line = "00000010: add r1, r1, #10\n00000014: subs r2, r2, #1";
    'h18: asm_line = "00000018: bne 0x10 <loop>";
    'h1C: asm_line = "0000001C: str r1, [r0]";
    'h20: asm_line = "00000020: mov r3, #119\n00000024: cmp r1, r1";
    'h28: asm_line = "00000028: beq 0x30 <loop+0x20>";
    'h2C: asm_line = "0000002C: mov r3, #153";
    'h30: asm_line = "00000030: str r3, [r0, #4]";
    'h34: asm_line = "00000034: mov r3, #17\n00000038: cmp r1, r1";
    'h3C: asm_line = "0000003C: bne 0x44 <loop+0x34>";
    'h40: asm_line = "00000040: mov r3, #34";
    'h44: asm_line = "00000044: str r3, [r0, #8]";
    'h48: asm_line = "00000048: ldr r4, [pc, #104]";
    'h4C: asm_line = "0000004C: mov pc, r4";
    'h50: asm_line = "00000050: mov r3, #153";
    'h54: asm_line = "00000054: b 0x98 <skip>";
    'h58: asm_line = "00000058: mov r3, #51";
    'h5C: asm_line = "0000005C: str r3, [r0, #12]";
    'h60: asm_line = "00000060: add r5, r0, #64\n00000064: mov sp, r5\n00000068: ldr r6, [pc, #76]";
    'h6C: asm_line = "0000006C: push {r6}";
    'h70: asm_line = "00000070: pop {pc}";
    'h74: asm_line = "00000074: b 0x98 <skip>";
    'h78: asm_line = "00000078: mov r3, #85";
    'h7C: asm_line = "0000007C: str r3, [r0, #20]";
    'h80: asm_line = "00000080: ldr r7, [pc, #56]\n00000084: mov r1, #21";
    'h88: asm_line = "00000088: mov lr, pc";
    'h8C: asm_line = "0000008C: bx r7";
    'h90: asm_line = "00000090: str r1, [r0, #24]";
    'h94: asm_line = "00000094: b 0xb0 <done>";
    'h98: asm_line = "00000098: mov r3, #56832\n0000009C: orr r3, r3, #173";
    'hA0: asm_line = "000000A0: str r3, [r0, #12]";
    'hA4: asm_line = "000000A4: b 0x98 <skip>";
    'hA8: asm_line = "000000A8: add r1, r1, r1";
    'hAC: asm_line = "000000AC: bx lr";
    'hB0: asm_line = "000000B0: mov lr, fp";
    'hB4: asm_line = "000000B4: bx lr";
    RA0: asm_line = "return/idle sentinel";
    default: asm_line = "unknown pc";
  endcase
endfunction

function automatic logic asm_known(input logic [7:0] value);
  case(value)
    RA0: asm_known = 1'b1;
    'h0: asm_known = 1'b1;
    'h10: asm_known = 1'b1;
    'h18: asm_known = 1'b1;
    'h1C: asm_known = 1'b1;
    'h20: asm_known = 1'b1;
    'h28: asm_known = 1'b1;
    'h2C: asm_known = 1'b1;
    'h30: asm_known = 1'b1;
    'h34: asm_known = 1'b1;
    'h3C: asm_known = 1'b1;
    'h40: asm_known = 1'b1;
    'h44: asm_known = 1'b1;
    'h48: asm_known = 1'b1;
    'h4C: asm_known = 1'b1;
    'h50: asm_known = 1'b1;
    'h54: asm_known = 1'b1;
    'h58: asm_known = 1'b1;
    'h5C: asm_known = 1'b1;
    'h60: asm_known = 1'b1;
    'h6C: asm_known = 1'b1;
    'h70: asm_known = 1'b1;
    'h74: asm_known = 1'b1;
    'h78: asm_known = 1'b1;
    'h7C: asm_known = 1'b1;
    'h80: asm_known = 1'b1;
    'h88: asm_known = 1'b1;
    'h8C: asm_known = 1'b1;
    'h90: asm_known = 1'b1;
    'h94: asm_known = 1'b1;
    'h98: asm_known = 1'b1;
    'hA0: asm_known = 1'b1;
    'hA4: asm_known = 1'b1;
    'hA8: asm_known = 1'b1;
    'hAC: asm_known = 1'b1;
    'hB0: asm_known = 1'b1;
    'hB4: asm_known = 1'b1;
    default: asm_known = 1'b0;
  endcase
endfunction

function automatic string asm_mem_line(input logic [7:0] value);
  case(value)
    'h1C: asm_mem_line = "0000001C: str r1, [r0]";
    'h30: asm_mem_line = "00000030: str r3, [r0, #4]";
    'h44: asm_mem_line = "00000044: str r3, [r0, #8]";
    'h5C: asm_mem_line = "0000005C: str r3, [r0, #12]";
    'h6C: asm_mem_line = "0000006C: push {r6}";
    'h70: asm_mem_line = "00000070: pop {pc}";
    'h7C: asm_mem_line = "0000007C: str r3, [r0, #20]";
    'h90: asm_mem_line = "00000090: str r1, [r0, #24]";
    'hA0: asm_mem_line = "000000A0: str r3, [r0, #12]";
    default: asm_mem_line = asm_line(value);
  endcase
endfunction

task automatic debug_parallel(input logic [7:0] value);
begin
  case(value)
    'h0: begin
      $display("PARALLEL COMB entry='h0 instructions=4");
    fork
      $display("    00000000: mov fp, lr");
      $display("    00000004: mov r0, #4096");
      $display("    00000008: mov r1, #0");
      $display("    0000000C: mov r2, #3");
    join
    end
    'h10: begin
      $display("PARALLEL COMB entry='h10 instructions=2");
    fork
      $display("    00000010: add r1, r1, #10");
      $display("    00000014: subs r2, r2, #1");
    join
    end
    'h20: begin
      $display("PARALLEL COMB entry='h20 instructions=2");
    fork
      $display("    00000020: mov r3, #119");
      $display("    00000024: cmp r1, r1");
    join
    end
    'h34: begin
      $display("PARALLEL COMB entry='h34 instructions=2");
    fork
      $display("    00000034: mov r3, #17");
      $display("    00000038: cmp r1, r1");
    join
    end
    'h60: begin
      $display("PARALLEL COMB entry='h60 instructions=3");
    fork
      $display("    00000060: add r5, r0, #64");
      $display("    00000064: mov sp, r5");
      $display("    00000068: ldr r6, [pc, #76]");
    join
    end
    'h80: begin
      $display("PARALLEL COMB entry='h80 instructions=2");
    fork
      $display("    00000080: ldr r7, [pc, #56]");
      $display("    00000084: mov r1, #21");
    join
    end
    'h98: begin
      $display("PARALLEL COMB entry='h98 instructions=2");
    fork
      $display("    00000098: mov r3, #56832");
      $display("    0000009C: orr r3, r3, #173");
    join
    end
    default: begin end
  endcase
end
endtask

reg monitor_valid = 0;
reg monitor_ready = 0;
reg [PC_BITS-1:0] monitor_pc = 0;
reg [31:0] monitor_addr = 0;
reg [31:0] monitor_wdata = 0;
reg [2:0] monitor_size = 0;
reg monitor_write = 0;
reg [PC_BITS-1:0] printed_pc = {PC_BITS{1'bx}};
reg [PC_BITS-1:0] parallel_printed_pc = {PC_BITS{1'bx}};

always @(posedge clk) begin
  if (!rstb || !setb) begin
    monitor_valid <= 0;
    monitor_ready <= 0;
    printed_pc <= {PC_BITS{1'bx}};
    parallel_printed_pc <= {PC_BITS{1'bx}};
  end else begin
    if (!idle) begin
      assert (asm_known(pc)) else $fatal(1,"No converted ASM line for pc=%h", pc);
`ifdef DEBUG_ASM
      if (pc !== printed_pc) $display("ASM pc=%h\n%s", pc, asm_line(pc));
`endif
`ifdef DEBUG_PARALLEL
      if (pc !== parallel_printed_pc && pc != RA0) debug_parallel(pc);
      parallel_printed_pc <= pc;
`endif
    end
    if (valid) begin
      assert (mem_in_range) else $fatal(1,"ASM %s: out-of-range address %h", asm_mem_line(pc), addr);
    end
    if (monitor_valid && !monitor_ready) begin
      assert (valid && pc === monitor_pc && addr === monitor_addr && size === monitor_size && write === monitor_write && wdata === monitor_wdata)
        else $fatal(1,"ASM %s: memory request changed while ready=0", asm_mem_line(monitor_pc));
    end
    if (monitor_valid && monitor_ready) begin
      assert (!valid) else $fatal(1,"ASM %s: valid did not clear after ready", asm_mem_line(monitor_pc));
    end
    monitor_valid <= valid;
    monitor_ready <= ready;
    monitor_pc <= pc;
    monitor_addr <= addr;
    monitor_wdata <= wdata;
    monitor_size <= size;
    monitor_write <= write;
    printed_pc <= pc;
  end
end

integer cycles = 0;
integer init_index;
always @(posedge clk) if (rstb && setb && !idle) cycles = cycles + 1;

`ifdef FST
initial begin
  $dumpfile("fx_tb.fst");
  $dumpvars(0, fx_tb);
end
`endif

`ifdef FSDB
initial begin
  $fsdbDumpfile("fx_tb.fsdb");
  $fsdbDumpvars(0, fx_tb);
end
`endif

initial begin
  for (init_index = 0; init_index < MEM_WORDS; init_index = init_index + 1) mem[init_index] = 0;
  pc0 = PC0;
  r0_init = 0;
  r1_init = 0;
  r2_init = 0;
  r3_init = 0;
  r4_init = 0;
  r5_init = 0;
  r6_init = 0;
  r7_init = 0;
  r11_init = 0;
  r13_init = MEM_BASE + MEM_WORDS*4 - 4;
  r14_init = RA0;
  #20 rstb = 1;
  repeat (3) @(posedge clk);
  setb = 1;
  wait (idle === 1'b1);
  $writememh("final.memh", mem);
  $display("PASS: %0d cycles", cycles);
  $finish;
end

initial begin
  repeat (MAX_CYCLES) @(posedge clk);
  assert (idle) else $fatal(1,"Timeout at ASM:\n%s", asm_line(pc));
  $finish;
end
endmodule
