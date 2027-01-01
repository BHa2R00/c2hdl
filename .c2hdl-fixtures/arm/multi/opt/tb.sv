`timescale 1ns/1ps
`include "gc.v"

module fx_tb;
localparam PC_BITS = 9;
localparam [PC_BITS-1:0] PC0 = 'h0;
localparam [PC_BITS-1:0] RA0 = 'h100;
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
reg [31:0] r9_init;
reg [31:0] r10_init;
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
  .r9_init(r9_init),
  .r10_init(r10_init),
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

function automatic string asm_line(input logic [8:0] value);
  case(value)
    'h0: asm_line = "00000000: mov sl, lr\n00000004: mov r0, #4096\n00000008: add r1, r0, #32\n0000000C: mov r2, #1\n00000010: mov r3, #2\n00000014: mov r4, #3";
    'h18: asm_line = "00000018: stmia r1!, {r2, r3, r4}\n00000018: \n00000018: ";
    'h1C: asm_line = "0000001C: str r1, [r0]";
    'h20: asm_line = "00000020: sub r1, r1, #12";
    'h24: asm_line = "00000024: ldm r1, {r5, r6, r7}\n00000024: \n00000024: ";
    'h28: asm_line = "00000028: str r5, [r0, #4]";
    'h2C: asm_line = "0000002C: str r6, [r0, #8]";
    'h30: asm_line = "00000030: str r7, [r0, #12]";
    'h34: asm_line = "00000034: add r1, r0, #96\n00000038: mov r2, #170\n0000003C: mov r3, #187";
    'h40: asm_line = "00000040: stmdb r1!, {r2, r3}\n00000040: ";
    'h44: asm_line = "00000044: str r1, [r0, #16]";
    'h48: asm_line = "00000048: ldr r5, [r0, #88]";
    'h4C: asm_line = "0000004C: str r5, [r0, #20]";
    'h50: asm_line = "00000050: ldr r5, [r0, #92]";
    'h54: asm_line = "00000054: str r5, [r0, #24]";
    'h58: asm_line = "00000058: add r9, r0, #256\n0000005C: mov sp, r9\n00000060: mov r2, #85";
    'h64: asm_line = "00000064: push {r2, lr}\n00000064: ";
    'h68: asm_line = "00000068: pop {r5, r6}\n00000068: ";
    'h6C: asm_line = "0000006C: str r5, [r0, #28]";
    'h70: asm_line = "00000070: sub r5, sp, r9";
    'h74: asm_line = "00000074: str r5, [r0, #32]";
    'h78: asm_line = "00000078: mov r1, #0\n0000007C: mov r2, #3";
    'h80: asm_line = "00000080: bl 0xb8 <outer>";
    'h84: asm_line = "00000084: str r1, [r0, #36]";
    'h88: asm_line = "00000088: mov r2, #5";
    'h8C: asm_line = "0000008C: bl 0xd0 <fact>";
    'h90: asm_line = "00000090: str r2, [r0, #40]";
    'h94: asm_line = "00000094: mov r1, #7";
    'h98: asm_line = "00000098: bl 0xf8 <via_reg>";
    'h9C: asm_line = "0000009C: str r1, [r0, #44]";
    'hA0: asm_line = "000000A0: mov r3, pc";
    'hA4: asm_line = "000000A4: ldr r4, [pc, #84]\n000000A8: sub r3, r3, r4";
    'hAC: asm_line = "000000AC: str r3, [r0, #48]";
    'hB0: asm_line = "000000B0: mov lr, sl";
    'hB4: asm_line = "000000B4: bx lr";
    'hB8: asm_line = "000000B8: push {lr}";
    'hBC: asm_line = "000000BC: add r1, r1, #1";
    'hC0: asm_line = "000000C0: bl 0xc8 <inner>";
    'hC4: asm_line = "000000C4: pop {pc}";
    'hC8: asm_line = "000000C8: add r1, r1, r2";
    'hCC: asm_line = "000000CC: bx lr";
    'hD0: asm_line = "000000D0: cmp r2, #1";
    'hD4: asm_line = "000000D4: ble 0xf0 <fact_done>";
    'hD8: asm_line = "000000D8: push {r2, lr}\n000000D8: ";
    'hDC: asm_line = "000000DC: sub r2, r2, #1";
    'hE0: asm_line = "000000E0: bl 0xd0 <fact>";
    'hE4: asm_line = "000000E4: pop {r3, lr}\n000000E4: ";
    'hE8: asm_line = "000000E8: mul r2, r3, r2";
    'hEC: asm_line = "000000EC: bx lr";
    'hF0: asm_line = "000000F0: mov r2, #1";
    'hF4: asm_line = "000000F4: bx lr";
    'hF8: asm_line = "000000F8: add r1, r1, r1";
    'hFC: asm_line = "000000FC: bx lr";
    RA0: asm_line = "return/idle sentinel";
    default: asm_line = "unknown pc";
  endcase
endfunction

function automatic logic asm_known(input logic [8:0] value);
  case(value)
    RA0: asm_known = 1'b1;
    'h0: asm_known = 1'b1;
    'h18: asm_known = 1'b1;
    'h1C: asm_known = 1'b1;
    'h20: asm_known = 1'b1;
    'h24: asm_known = 1'b1;
    'h28: asm_known = 1'b1;
    'h2C: asm_known = 1'b1;
    'h30: asm_known = 1'b1;
    'h34: asm_known = 1'b1;
    'h40: asm_known = 1'b1;
    'h44: asm_known = 1'b1;
    'h48: asm_known = 1'b1;
    'h4C: asm_known = 1'b1;
    'h50: asm_known = 1'b1;
    'h54: asm_known = 1'b1;
    'h58: asm_known = 1'b1;
    'h64: asm_known = 1'b1;
    'h68: asm_known = 1'b1;
    'h6C: asm_known = 1'b1;
    'h70: asm_known = 1'b1;
    'h74: asm_known = 1'b1;
    'h78: asm_known = 1'b1;
    'h80: asm_known = 1'b1;
    'h84: asm_known = 1'b1;
    'h88: asm_known = 1'b1;
    'h8C: asm_known = 1'b1;
    'h90: asm_known = 1'b1;
    'h94: asm_known = 1'b1;
    'h98: asm_known = 1'b1;
    'h9C: asm_known = 1'b1;
    'hA0: asm_known = 1'b1;
    'hA4: asm_known = 1'b1;
    'hAC: asm_known = 1'b1;
    'hB0: asm_known = 1'b1;
    'hB4: asm_known = 1'b1;
    'hB8: asm_known = 1'b1;
    'hBC: asm_known = 1'b1;
    'hC0: asm_known = 1'b1;
    'hC4: asm_known = 1'b1;
    'hC8: asm_known = 1'b1;
    'hCC: asm_known = 1'b1;
    'hD0: asm_known = 1'b1;
    'hD4: asm_known = 1'b1;
    'hD8: asm_known = 1'b1;
    'hDC: asm_known = 1'b1;
    'hE0: asm_known = 1'b1;
    'hE4: asm_known = 1'b1;
    'hE8: asm_known = 1'b1;
    'hEC: asm_known = 1'b1;
    'hF0: asm_known = 1'b1;
    'hF4: asm_known = 1'b1;
    'hF8: asm_known = 1'b1;
    'hFC: asm_known = 1'b1;
    default: asm_known = 1'b0;
  endcase
endfunction

function automatic string asm_mem_line(input logic [8:0] value);
  case(value)
    'h18: asm_mem_line = "00000018: stmia r1!, {r2, r3, r4}";
    'h1C: asm_mem_line = "0000001C: str r1, [r0]";
    'h24: asm_mem_line = "00000024: ldm r1, {r5, r6, r7}";
    'h28: asm_mem_line = "00000028: str r5, [r0, #4]";
    'h2C: asm_mem_line = "0000002C: str r6, [r0, #8]";
    'h30: asm_mem_line = "00000030: str r7, [r0, #12]";
    'h40: asm_mem_line = "00000040: stmdb r1!, {r2, r3}";
    'h44: asm_mem_line = "00000044: str r1, [r0, #16]";
    'h48: asm_mem_line = "00000048: ldr r5, [r0, #88]";
    'h4C: asm_mem_line = "0000004C: str r5, [r0, #20]";
    'h50: asm_mem_line = "00000050: ldr r5, [r0, #92]";
    'h54: asm_mem_line = "00000054: str r5, [r0, #24]";
    'h64: asm_mem_line = "00000064: push {r2, lr}";
    'h68: asm_mem_line = "00000068: pop {r5, r6}";
    'h6C: asm_mem_line = "0000006C: str r5, [r0, #28]";
    'h74: asm_mem_line = "00000074: str r5, [r0, #32]";
    'h84: asm_mem_line = "00000084: str r1, [r0, #36]";
    'h90: asm_mem_line = "00000090: str r2, [r0, #40]";
    'h9C: asm_mem_line = "0000009C: str r1, [r0, #44]";
    'hAC: asm_mem_line = "000000AC: str r3, [r0, #48]";
    'hB8: asm_mem_line = "000000B8: push {lr}";
    'hC4: asm_mem_line = "000000C4: pop {pc}";
    'hD8: asm_mem_line = "000000D8: push {r2, lr}";
    'hE4: asm_mem_line = "000000E4: pop {r3, lr}";
    default: asm_mem_line = asm_line(value);
  endcase
endfunction

task automatic debug_parallel(input logic [8:0] value);
begin
  case(value)
    'h0: begin
      $display("PARALLEL COMB entry='h0 instructions=6");
    fork
      $display("    00000000: mov sl, lr");
      $display("    00000004: mov r0, #4096");
      $display("    00000008: add r1, r0, #32");
      $display("    0000000C: mov r2, #1");
      $display("    00000010: mov r3, #2");
      $display("    00000014: mov r4, #3");
    join
    end
    'h18: begin
      $display("PARALLEL COMPLETE entry='h18 instructions=2");
    fork
      $display("    00000018: ");
      $display("    00000018: ");
    join
    end
    'h24: begin
      $display("PARALLEL COMPLETE entry='h24 instructions=2");
    fork
      $display("    00000024: ");
      $display("    00000024: ");
    join
    end
    'h34: begin
      $display("PARALLEL COMB entry='h34 instructions=3");
    fork
      $display("    00000034: add r1, r0, #96");
      $display("    00000038: mov r2, #170");
      $display("    0000003C: mov r3, #187");
    join
    end
    'h58: begin
      $display("PARALLEL COMB entry='h58 instructions=3");
    fork
      $display("    00000058: add r9, r0, #256");
      $display("    0000005C: mov sp, r9");
      $display("    00000060: mov r2, #85");
    join
    end
    'h78: begin
      $display("PARALLEL COMB entry='h78 instructions=2");
    fork
      $display("    00000078: mov r1, #0");
      $display("    0000007C: mov r2, #3");
    join
    end
    'hA4: begin
      $display("PARALLEL COMB entry='hA4 instructions=2");
    fork
      $display("    000000A4: ldr r4, [pc, #84]");
      $display("    000000A8: sub r3, r3, r4");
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
  r9_init = 0;
  r10_init = 0;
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
