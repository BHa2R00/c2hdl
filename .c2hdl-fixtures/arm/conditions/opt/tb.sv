`timescale 1ns/1ps
`include "gc.v"

module fx_tb;
localparam PC_BITS = 9;
localparam [PC_BITS-1:0] PC0 = 'h0;
localparam [PC_BITS-1:0] RA0 = 'h12C;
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
reg [31:0] r6_init;
reg [31:0] r14_init;

fx dut (
  .clk(clk), .rstb(rstb), .setb(setb), .idle(idle),
  .pc(pc), .pc0(pc0), .addr(addr), .size(size),
  .valid(valid), .write(write), .wdata(wdata), .rdata(rdata), .ready(ready),
  .r0_init(r0_init),
  .r1_init(r1_init),
  .r2_init(r2_init),
  .r6_init(r6_init),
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
    'h0: asm_line = "00000000: mov r0, #4096\n00000004: mov r6, #0\n00000008: mov r1, #5\n0000000C: cmp r1, #5";
    'h10: asm_line = "00000010: bne 0x11c <fail>";
    'h14: asm_line = "00000014: beq 0x1c <_start+0x1c>";
    'h18: asm_line = "00000018: b 0x11c <fail>";
    'h1C: asm_line = "0000001C: add r6, r6, #1\n00000020: mov r1, #0\n00000024: cmp r1, #1";
    'h28: asm_line = "00000028: bpl 0x11c <fail>";
    'h2C: asm_line = "0000002C: bmi 0x34 <_start+0x34>";
    'h30: asm_line = "00000030: b 0x11c <fail>";
    'h34: asm_line = "00000034: add r6, r6, #1\n00000038: mov r1, #5\n0000003C: cmp r1, #10";
    'h40: asm_line = "00000040: bcs 0x11c <fail>";
    'h44: asm_line = "00000044: bcc 0x4c <_start+0x4c>";
    'h48: asm_line = "00000048: b 0x11c <fail>";
    'h4C: asm_line = "0000004C: add r6, r6, #1\n00000050: mov r1, #10\n00000054: cmp r1, #5";
    'h58: asm_line = "00000058: bcc 0x11c <fail>";
    'h5C: asm_line = "0000005C: bcs 0x64 <_start+0x64>";
    'h60: asm_line = "00000060: b 0x11c <fail>";
    'h64: asm_line = "00000064: add r6, r6, #1\n00000068: mov r1, #-2147483648\n0000006C: sub r1, r1, #1\n00000070: adds r1, r1, #1";
    'h74: asm_line = "00000074: bvc 0x11c <fail>";
    'h78: asm_line = "00000078: bvs 0x80 <_start+0x80>";
    'h7C: asm_line = "0000007C: b 0x11c <fail>";
    'h80: asm_line = "00000080: add r6, r6, #1\n00000084: mov r1, #5\n00000088: cmp r1, #2";
    'h8C: asm_line = "0000008C: bls 0x11c <fail>";
    'h90: asm_line = "00000090: bhi 0x98 <_start+0x98>";
    'h94: asm_line = "00000094: b 0x11c <fail>";
    'h98: asm_line = "00000098: add r6, r6, #1\n0000009C: mov r1, #5\n000000A0: cmp r1, #5";
    'hA4: asm_line = "000000A4: bhi 0x11c <fail>";
    'hA8: asm_line = "000000A8: bls 0xb0 <_start+0xb0>";
    'hAC: asm_line = "000000AC: b 0x11c <fail>";
    'hB0: asm_line = "000000B0: add r6, r6, #1\n000000B4: mov r1, #0\n000000B8: sub r1, r1, #1\n000000BC: cmp r1, #1";
    'hC0: asm_line = "000000C0: bge 0x11c <fail>";
    'hC4: asm_line = "000000C4: blt 0xcc <_start+0xcc>";
    'hC8: asm_line = "000000C8: b 0x11c <fail>";
    'hCC: asm_line = "000000CC: add r6, r6, #1\n000000D0: mov r1, #1\n000000D4: mov r2, #0\n000000D8: sub r2, r2, #1\n000000DC: cmp r1, r2";
    'hE0: asm_line = "000000E0: ble 0x11c <fail>";
    'hE4: asm_line = "000000E4: bgt 0xec <_start+0xec>";
    'hE8: asm_line = "000000E8: b 0x11c <fail>";
    'hEC: asm_line = "000000EC: add r6, r6, #1\n000000F0: mov r1, #5\n000000F4: cmp r1, #5";
    'hF8: asm_line = "000000F8: bgt 0x11c <fail>";
    'hFC: asm_line = "000000FC: ble 0x104 <_start+0x104>";
    'h100: asm_line = "00000100: b 0x11c <fail>";
    'h104: asm_line = "00000104: add r6, r6, #1";
    'h108: asm_line = "00000108: b 0x110 <_start+0x110>";
    'h10C: asm_line = "0000010C: b 0x11c <fail>";
    'h110: asm_line = "00000110: add r6, r6, #1";
    'h114: asm_line = "00000114: str r6, [r0]";
    'h118: asm_line = "00000118: bx lr";
    'h11C: asm_line = "0000011C: mov r6, #56832\n00000120: orr r6, r6, #173";
    'h124: asm_line = "00000124: str r6, [r0]";
    'h128: asm_line = "00000128: bx lr";
    RA0: asm_line = "return/idle sentinel";
    default: asm_line = "unknown pc";
  endcase
endfunction

function automatic logic asm_known(input logic [8:0] value);
  case(value)
    RA0: asm_known = 1'b1;
    'h0: asm_known = 1'b1;
    'h10: asm_known = 1'b1;
    'h14: asm_known = 1'b1;
    'h18: asm_known = 1'b1;
    'h1C: asm_known = 1'b1;
    'h28: asm_known = 1'b1;
    'h2C: asm_known = 1'b1;
    'h30: asm_known = 1'b1;
    'h34: asm_known = 1'b1;
    'h40: asm_known = 1'b1;
    'h44: asm_known = 1'b1;
    'h48: asm_known = 1'b1;
    'h4C: asm_known = 1'b1;
    'h58: asm_known = 1'b1;
    'h5C: asm_known = 1'b1;
    'h60: asm_known = 1'b1;
    'h64: asm_known = 1'b1;
    'h74: asm_known = 1'b1;
    'h78: asm_known = 1'b1;
    'h7C: asm_known = 1'b1;
    'h80: asm_known = 1'b1;
    'h8C: asm_known = 1'b1;
    'h90: asm_known = 1'b1;
    'h94: asm_known = 1'b1;
    'h98: asm_known = 1'b1;
    'hA4: asm_known = 1'b1;
    'hA8: asm_known = 1'b1;
    'hAC: asm_known = 1'b1;
    'hB0: asm_known = 1'b1;
    'hC0: asm_known = 1'b1;
    'hC4: asm_known = 1'b1;
    'hC8: asm_known = 1'b1;
    'hCC: asm_known = 1'b1;
    'hE0: asm_known = 1'b1;
    'hE4: asm_known = 1'b1;
    'hE8: asm_known = 1'b1;
    'hEC: asm_known = 1'b1;
    'hF8: asm_known = 1'b1;
    'hFC: asm_known = 1'b1;
    'h100: asm_known = 1'b1;
    'h104: asm_known = 1'b1;
    'h108: asm_known = 1'b1;
    'h10C: asm_known = 1'b1;
    'h110: asm_known = 1'b1;
    'h114: asm_known = 1'b1;
    'h118: asm_known = 1'b1;
    'h11C: asm_known = 1'b1;
    'h124: asm_known = 1'b1;
    'h128: asm_known = 1'b1;
    default: asm_known = 1'b0;
  endcase
endfunction

function automatic string asm_mem_line(input logic [8:0] value);
  case(value)
    'h114: asm_mem_line = "00000114: str r6, [r0]";
    'h124: asm_mem_line = "00000124: str r6, [r0]";
    default: asm_mem_line = asm_line(value);
  endcase
endfunction

task automatic debug_parallel(input logic [8:0] value);
begin
  case(value)
    'h0: begin
      $display("PARALLEL COMB entry='h0 instructions=4");
    fork
      $display("    00000000: mov r0, #4096");
      $display("    00000004: mov r6, #0");
      $display("    00000008: mov r1, #5");
      $display("    0000000C: cmp r1, #5");
    join
    end
    'h1C: begin
      $display("PARALLEL COMB entry='h1C instructions=3");
    fork
      $display("    0000001C: add r6, r6, #1");
      $display("    00000020: mov r1, #0");
      $display("    00000024: cmp r1, #1");
    join
    end
    'h34: begin
      $display("PARALLEL COMB entry='h34 instructions=3");
    fork
      $display("    00000034: add r6, r6, #1");
      $display("    00000038: mov r1, #5");
      $display("    0000003C: cmp r1, #10");
    join
    end
    'h4C: begin
      $display("PARALLEL COMB entry='h4C instructions=3");
    fork
      $display("    0000004C: add r6, r6, #1");
      $display("    00000050: mov r1, #10");
      $display("    00000054: cmp r1, #5");
    join
    end
    'h64: begin
      $display("PARALLEL COMB entry='h64 instructions=4");
    fork
      $display("    00000064: add r6, r6, #1");
      $display("    00000068: mov r1, #-2147483648");
      $display("    0000006C: sub r1, r1, #1");
      $display("    00000070: adds r1, r1, #1");
    join
    end
    'h80: begin
      $display("PARALLEL COMB entry='h80 instructions=3");
    fork
      $display("    00000080: add r6, r6, #1");
      $display("    00000084: mov r1, #5");
      $display("    00000088: cmp r1, #2");
    join
    end
    'h98: begin
      $display("PARALLEL COMB entry='h98 instructions=3");
    fork
      $display("    00000098: add r6, r6, #1");
      $display("    0000009C: mov r1, #5");
      $display("    000000A0: cmp r1, #5");
    join
    end
    'hB0: begin
      $display("PARALLEL COMB entry='hB0 instructions=4");
    fork
      $display("    000000B0: add r6, r6, #1");
      $display("    000000B4: mov r1, #0");
      $display("    000000B8: sub r1, r1, #1");
      $display("    000000BC: cmp r1, #1");
    join
    end
    'hCC: begin
      $display("PARALLEL COMB entry='hCC instructions=5");
    fork
      $display("    000000CC: add r6, r6, #1");
      $display("    000000D0: mov r1, #1");
      $display("    000000D4: mov r2, #0");
      $display("    000000D8: sub r2, r2, #1");
      $display("    000000DC: cmp r1, r2");
    join
    end
    'hEC: begin
      $display("PARALLEL COMB entry='hEC instructions=3");
    fork
      $display("    000000EC: add r6, r6, #1");
      $display("    000000F0: mov r1, #5");
      $display("    000000F4: cmp r1, #5");
    join
    end
    'h11C: begin
      $display("PARALLEL COMB entry='h11C instructions=2");
    fork
      $display("    0000011C: mov r6, #56832");
      $display("    00000120: orr r6, r6, #173");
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
  r6_init = 0;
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
