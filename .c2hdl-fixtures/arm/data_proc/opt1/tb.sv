`timescale 1ns/1ps
`include "gc.v"

module fx_tb;
localparam PC_BITS = 8;
localparam [PC_BITS-1:0] PC0 = 'h0;
localparam [PC_BITS-1:0] RA0 = 'hE4;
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
    'h0: asm_line = "00000000: mov r0, #4096\n00000004: mov r1, #12\n00000008: add r2, r1, #5";
    'hC: asm_line = "0000000C: str r2, [r0]";
    'h10: asm_line = "00000010: sub r2, r1, #5";
    'h14: asm_line = "00000014: str r2, [r0, #4]";
    'h18: asm_line = "00000018: bic r2, r1, #4";
    'h1C: asm_line = "0000001C: str r2, [r0, #8]";
    'h20: asm_line = "00000020: orr r2, r1, #3";
    'h24: asm_line = "00000024: str r2, [r0, #12]";
    'h28: asm_line = "00000028: mov r3, #1\n0000002C: lsl r2, r1, r3";
    'h30: asm_line = "00000030: str r2, [r0, #16]";
    'h34: asm_line = "00000034: mov r3, #65536\n00000038: lsl r3, r3, #4";
    'h3C: asm_line = "0000003C: str r3, [r0, #20]";
    'h40: asm_line = "00000040: mvn r2, r1";
    'h44: asm_line = "00000044: str r2, [r0, #24]";
    'h48: asm_line = "00000048: rsb r2, r1, #30";
    'h4C: asm_line = "0000004C: str r2, [r0, #28]";
    'h50: asm_line = "00000050: mov r4, #7\n00000054: mul r2, r1, r4";
    'h58: asm_line = "00000058: str r2, [r0, #32]";
    'h5C: asm_line = "0000005C: mla r2, r1, r4, r2";
    'h60: asm_line = "00000060: str r2, [r0, #36]";
    'h64: asm_line = "00000064: mvn r5, #0\n00000068: adds r6, r5, #1";
    'h6C: asm_line = "0000006C: str r6, [r0, #40]";
    'h70: asm_line = "00000070: adc r7, r6, #0";
    'h74: asm_line = "00000074: str r7, [r0, #44]";
    'h78: asm_line = "00000078: mov r5, #240\n0000007C: eor r2, r5, #15";
    'h80: asm_line = "00000080: str r2, [r0, #48]";
    'h84: asm_line = "00000084: mvn r5, #255\n00000088: asr r2, r5, #4";
    'h8C: asm_line = "0000008C: str r2, [r0, #52]";
    'h90: asm_line = "00000090: mvn r5, #255\n00000094: lsr r2, r5, #4";
    'h98: asm_line = "00000098: str r2, [r0, #56]";
    'h9C: asm_line = "0000009C: mov r1, #0\n000000A0: tst r5, #15";
    'hA4: asm_line = "000000A4: beq 0xac <_start+0xac>";
    'hA8: asm_line = "000000A8: b 0xd4 <fail>";
    'hAC: asm_line = "000000AC: mov r5, #16\n000000B0: teq r5, #16";
    'hB4: asm_line = "000000B4: beq 0xbc <_start+0xbc>";
    'hB8: asm_line = "000000B8: b 0xd4 <fail>";
    'hBC: asm_line = "000000BC: mov r5, #5\n000000C0: cmn r5, #1";
    'hC4: asm_line = "000000C4: bmi 0xd4 <fail>";
    'hC8: asm_line = "000000C8: mov r5, #8";
    'hCC: asm_line = "000000CC: str r5, [r0, #60]";
    'hD0: asm_line = "000000D0: bx lr";
    'hD4: asm_line = "000000D4: mov r5, #56832\n000000D8: orr r5, r5, #173";
    'hDC: asm_line = "000000DC: str r5, [r0, #60]";
    'hE0: asm_line = "000000E0: bx lr";
    RA0: asm_line = "return/idle sentinel";
    default: asm_line = "unknown pc";
  endcase
endfunction

function automatic logic asm_known(input logic [7:0] value);
  case(value)
    RA0: asm_known = 1'b1;
    'h0: asm_known = 1'b1;
    'hC: asm_known = 1'b1;
    'h10: asm_known = 1'b1;
    'h14: asm_known = 1'b1;
    'h18: asm_known = 1'b1;
    'h1C: asm_known = 1'b1;
    'h20: asm_known = 1'b1;
    'h24: asm_known = 1'b1;
    'h28: asm_known = 1'b1;
    'h30: asm_known = 1'b1;
    'h34: asm_known = 1'b1;
    'h3C: asm_known = 1'b1;
    'h40: asm_known = 1'b1;
    'h44: asm_known = 1'b1;
    'h48: asm_known = 1'b1;
    'h4C: asm_known = 1'b1;
    'h50: asm_known = 1'b1;
    'h58: asm_known = 1'b1;
    'h5C: asm_known = 1'b1;
    'h60: asm_known = 1'b1;
    'h64: asm_known = 1'b1;
    'h6C: asm_known = 1'b1;
    'h70: asm_known = 1'b1;
    'h74: asm_known = 1'b1;
    'h78: asm_known = 1'b1;
    'h80: asm_known = 1'b1;
    'h84: asm_known = 1'b1;
    'h8C: asm_known = 1'b1;
    'h90: asm_known = 1'b1;
    'h98: asm_known = 1'b1;
    'h9C: asm_known = 1'b1;
    'hA4: asm_known = 1'b1;
    'hA8: asm_known = 1'b1;
    'hAC: asm_known = 1'b1;
    'hB4: asm_known = 1'b1;
    'hB8: asm_known = 1'b1;
    'hBC: asm_known = 1'b1;
    'hC4: asm_known = 1'b1;
    'hC8: asm_known = 1'b1;
    'hCC: asm_known = 1'b1;
    'hD0: asm_known = 1'b1;
    'hD4: asm_known = 1'b1;
    'hDC: asm_known = 1'b1;
    'hE0: asm_known = 1'b1;
    default: asm_known = 1'b0;
  endcase
endfunction

function automatic string asm_mem_line(input logic [7:0] value);
  case(value)
    'hC: asm_mem_line = "0000000C: str r2, [r0]";
    'h14: asm_mem_line = "00000014: str r2, [r0, #4]";
    'h1C: asm_mem_line = "0000001C: str r2, [r0, #8]";
    'h24: asm_mem_line = "00000024: str r2, [r0, #12]";
    'h30: asm_mem_line = "00000030: str r2, [r0, #16]";
    'h3C: asm_mem_line = "0000003C: str r3, [r0, #20]";
    'h44: asm_mem_line = "00000044: str r2, [r0, #24]";
    'h4C: asm_mem_line = "0000004C: str r2, [r0, #28]";
    'h58: asm_mem_line = "00000058: str r2, [r0, #32]";
    'h60: asm_mem_line = "00000060: str r2, [r0, #36]";
    'h6C: asm_mem_line = "0000006C: str r6, [r0, #40]";
    'h74: asm_mem_line = "00000074: str r7, [r0, #44]";
    'h80: asm_mem_line = "00000080: str r2, [r0, #48]";
    'h8C: asm_mem_line = "0000008C: str r2, [r0, #52]";
    'h98: asm_mem_line = "00000098: str r2, [r0, #56]";
    'hCC: asm_mem_line = "000000CC: str r5, [r0, #60]";
    'hDC: asm_mem_line = "000000DC: str r5, [r0, #60]";
    default: asm_mem_line = asm_line(value);
  endcase
endfunction

task automatic debug_parallel(input logic [7:0] value);
begin
  case(value)
    'h0: begin
      $display("PARALLEL COMB entry='h0 instructions=3");
    fork
      $display("    00000000: mov r0, #4096");
      $display("    00000004: mov r1, #12");
      $display("    00000008: add r2, r1, #5");
    join
    end
    'h28: begin
      $display("PARALLEL COMB entry='h28 instructions=2");
    fork
      $display("    00000028: mov r3, #1");
      $display("    0000002C: lsl r2, r1, r3");
    join
    end
    'h34: begin
      $display("PARALLEL COMB entry='h34 instructions=2");
    fork
      $display("    00000034: mov r3, #65536");
      $display("    00000038: lsl r3, r3, #4");
    join
    end
    'h50: begin
      $display("PARALLEL COMB entry='h50 instructions=2");
    fork
      $display("    00000050: mov r4, #7");
      $display("    00000054: mul r2, r1, r4");
    join
    end
    'h64: begin
      $display("PARALLEL COMB entry='h64 instructions=2");
    fork
      $display("    00000064: mvn r5, #0");
      $display("    00000068: adds r6, r5, #1");
    join
    end
    'h78: begin
      $display("PARALLEL COMB entry='h78 instructions=2");
    fork
      $display("    00000078: mov r5, #240");
      $display("    0000007C: eor r2, r5, #15");
    join
    end
    'h84: begin
      $display("PARALLEL COMB entry='h84 instructions=2");
    fork
      $display("    00000084: mvn r5, #255");
      $display("    00000088: asr r2, r5, #4");
    join
    end
    'h90: begin
      $display("PARALLEL COMB entry='h90 instructions=2");
    fork
      $display("    00000090: mvn r5, #255");
      $display("    00000094: lsr r2, r5, #4");
    join
    end
    'h9C: begin
      $display("PARALLEL COMB entry='h9C instructions=2");
    fork
      $display("    0000009C: mov r1, #0");
      $display("    000000A0: tst r5, #15");
    join
    end
    'hAC: begin
      $display("PARALLEL COMB entry='hAC instructions=2");
    fork
      $display("    000000AC: mov r5, #16");
      $display("    000000B0: teq r5, #16");
    join
    end
    'hBC: begin
      $display("PARALLEL COMB entry='hBC instructions=2");
    fork
      $display("    000000BC: mov r5, #5");
      $display("    000000C0: cmn r5, #1");
    join
    end
    'hD4: begin
      $display("PARALLEL COMB entry='hD4 instructions=2");
    fork
      $display("    000000D4: mov r5, #56832");
      $display("    000000D8: orr r5, r5, #173");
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
