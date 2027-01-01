`timescale 1ns/1ps
`include "gc.v"

module fx_tb;
localparam PC_BITS = 8;
localparam [PC_BITS-1:0] PC0 = 'h0;
localparam [PC_BITS-1:0] RA0 = 'hD4;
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
    'h0: asm_line = "00000000: mov r0, #4096\n00000004: ldr r1, [pc, #200]";
    'h8: asm_line = "00000008: str r1, [r0]";
    'hC: asm_line = "0000000C: ldr r1, [pc, #196]";
    'h10: asm_line = "00000010: str r1, [r0, #4]";
    'h14: asm_line = "00000014: ldr r1, [pc, #192]";
    'h18: asm_line = "00000018: str r1, [r0, #8]";
    'h1C: asm_line = "0000001C: ldrb r2, [r0]";
    'h20: asm_line = "00000020: str r2, [r0, #16]";
    'h24: asm_line = "00000024: ldrb r2, [r0, #1]";
    'h28: asm_line = "00000028: str r2, [r0, #20]";
    'h2C: asm_line = "0000002C: ldrsb r2, [r0, #4]";
    'h30: asm_line = "00000030: str r2, [r0, #24]";
    'h34: asm_line = "00000034: ldrsb r2, [r0, #5]";
    'h38: asm_line = "00000038: str r2, [r0, #28]";
    'h3C: asm_line = "0000003C: ldrsb r2, [r0, #8]";
    'h40: asm_line = "00000040: str r2, [r0, #32]";
    'h44: asm_line = "00000044: ldrsb r2, [r0, #9]";
    'h48: asm_line = "00000048: str r2, [r0, #36]";
    'h4C: asm_line = "0000004C: ldrh r2, [r0, #4]";
    'h50: asm_line = "00000050: str r2, [r0, #40]";
    'h54: asm_line = "00000054: ldrsh r2, [r0, #4]";
    'h58: asm_line = "00000058: str r2, [r0, #44]";
    'h5C: asm_line = "0000005C: ldrsh r2, [r0, #8]";
    'h60: asm_line = "00000060: str r2, [r0, #48]";
    'h64: asm_line = "00000064: mov r3, #170";
    'h68: asm_line = "00000068: strb r3, [r0]";
    'h6C: asm_line = "0000006C: mov r3, #187";
    'h70: asm_line = "00000070: strh r3, [r0, #2]";
    'h74: asm_line = "00000074: ldr r2, [r0]";
    'h78: asm_line = "00000078: str r2, [r0, #52]";
    'h7C: asm_line = "0000007C: add r4, r0, #0";
    'h80: asm_line = "00000080: ldr r2, [r4, #8]!";
    'h84: asm_line = "00000084: str r2, [r0, #56]";
    'h88: asm_line = "00000088: str r4, [r0, #60]";
    'h8C: asm_line = "0000008C: add r4, r0, #4";
    'h90: asm_line = "00000090: ldr r2, [r4], #4";
    'h94: asm_line = "00000094: str r2, [r0, #64]";
    'h98: asm_line = "00000098: str r4, [r0, #68]";
    'h9C: asm_line = "0000009C: add r5, r0, #128\n000000A0: mov r3, #17";
    'hA4: asm_line = "000000A4: strb r3, [r5], #1";
    'hA8: asm_line = "000000A8: mov r3, #34";
    'hAC: asm_line = "000000AC: strb r3, [r5], #1";
    'hB0: asm_line = "000000B0: mov r3, #51";
    'hB4: asm_line = "000000B4: strb r3, [r5], #1";
    'hB8: asm_line = "000000B8: mov r3, #68";
    'hBC: asm_line = "000000BC: strb r3, [r5], #1";
    'hC0: asm_line = "000000C0: ldr r2, [r0, #128]";
    'hC4: asm_line = "000000C4: str r2, [r0, #72]";
    'hC8: asm_line = "000000C8: sub r2, r5, r0";
    'hCC: asm_line = "000000CC: str r2, [r0, #76]";
    'hD0: asm_line = "000000D0: bx lr";
    RA0: asm_line = "return/idle sentinel";
    default: asm_line = "unknown pc";
  endcase
endfunction

function automatic logic asm_known(input logic [7:0] value);
  case(value)
    RA0: asm_known = 1'b1;
    'h0: asm_known = 1'b1;
    'h8: asm_known = 1'b1;
    'hC: asm_known = 1'b1;
    'h10: asm_known = 1'b1;
    'h14: asm_known = 1'b1;
    'h18: asm_known = 1'b1;
    'h1C: asm_known = 1'b1;
    'h20: asm_known = 1'b1;
    'h24: asm_known = 1'b1;
    'h28: asm_known = 1'b1;
    'h2C: asm_known = 1'b1;
    'h30: asm_known = 1'b1;
    'h34: asm_known = 1'b1;
    'h38: asm_known = 1'b1;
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
    'h64: asm_known = 1'b1;
    'h68: asm_known = 1'b1;
    'h6C: asm_known = 1'b1;
    'h70: asm_known = 1'b1;
    'h74: asm_known = 1'b1;
    'h78: asm_known = 1'b1;
    'h7C: asm_known = 1'b1;
    'h80: asm_known = 1'b1;
    'h84: asm_known = 1'b1;
    'h88: asm_known = 1'b1;
    'h8C: asm_known = 1'b1;
    'h90: asm_known = 1'b1;
    'h94: asm_known = 1'b1;
    'h98: asm_known = 1'b1;
    'h9C: asm_known = 1'b1;
    'hA4: asm_known = 1'b1;
    'hA8: asm_known = 1'b1;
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
    default: asm_known = 1'b0;
  endcase
endfunction

function automatic string asm_mem_line(input logic [7:0] value);
  case(value)
    'h8: asm_mem_line = "00000008: str r1, [r0]";
    'h10: asm_mem_line = "00000010: str r1, [r0, #4]";
    'h18: asm_mem_line = "00000018: str r1, [r0, #8]";
    'h1C: asm_mem_line = "0000001C: ldrb r2, [r0]";
    'h20: asm_mem_line = "00000020: str r2, [r0, #16]";
    'h24: asm_mem_line = "00000024: ldrb r2, [r0, #1]";
    'h28: asm_mem_line = "00000028: str r2, [r0, #20]";
    'h2C: asm_mem_line = "0000002C: ldrsb r2, [r0, #4]";
    'h30: asm_mem_line = "00000030: str r2, [r0, #24]";
    'h34: asm_mem_line = "00000034: ldrsb r2, [r0, #5]";
    'h38: asm_mem_line = "00000038: str r2, [r0, #28]";
    'h3C: asm_mem_line = "0000003C: ldrsb r2, [r0, #8]";
    'h40: asm_mem_line = "00000040: str r2, [r0, #32]";
    'h44: asm_mem_line = "00000044: ldrsb r2, [r0, #9]";
    'h48: asm_mem_line = "00000048: str r2, [r0, #36]";
    'h4C: asm_mem_line = "0000004C: ldrh r2, [r0, #4]";
    'h50: asm_mem_line = "00000050: str r2, [r0, #40]";
    'h54: asm_mem_line = "00000054: ldrsh r2, [r0, #4]";
    'h58: asm_mem_line = "00000058: str r2, [r0, #44]";
    'h5C: asm_mem_line = "0000005C: ldrsh r2, [r0, #8]";
    'h60: asm_mem_line = "00000060: str r2, [r0, #48]";
    'h68: asm_mem_line = "00000068: strb r3, [r0]";
    'h70: asm_mem_line = "00000070: strh r3, [r0, #2]";
    'h74: asm_mem_line = "00000074: ldr r2, [r0]";
    'h78: asm_mem_line = "00000078: str r2, [r0, #52]";
    'h80: asm_mem_line = "00000080: ldr r2, [r4, #8]!";
    'h84: asm_mem_line = "00000084: str r2, [r0, #56]";
    'h88: asm_mem_line = "00000088: str r4, [r0, #60]";
    'h90: asm_mem_line = "00000090: ldr r2, [r4], #4";
    'h94: asm_mem_line = "00000094: str r2, [r0, #64]";
    'h98: asm_mem_line = "00000098: str r4, [r0, #68]";
    'hA4: asm_mem_line = "000000A4: strb r3, [r5], #1";
    'hAC: asm_mem_line = "000000AC: strb r3, [r5], #1";
    'hB4: asm_mem_line = "000000B4: strb r3, [r5], #1";
    'hBC: asm_mem_line = "000000BC: strb r3, [r5], #1";
    'hC0: asm_mem_line = "000000C0: ldr r2, [r0, #128]";
    'hC4: asm_mem_line = "000000C4: str r2, [r0, #72]";
    'hCC: asm_mem_line = "000000CC: str r2, [r0, #76]";
    default: asm_mem_line = asm_line(value);
  endcase
endfunction

task automatic debug_parallel(input logic [7:0] value);
begin
  case(value)
    'h0: begin
      $display("PARALLEL COMB entry='h0 instructions=2");
    fork
      $display("    00000000: mov r0, #4096");
      $display("    00000004: ldr r1, [pc, #200]");
    join
    end
    'h9C: begin
      $display("PARALLEL COMB entry='h9C instructions=2");
    fork
      $display("    0000009C: add r5, r0, #128");
      $display("    000000A0: mov r3, #17");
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
