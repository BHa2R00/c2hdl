`timescale 1ns/1ps
`include "gc.v"

module fx_tb;
localparam PC_BITS = 7;
localparam [PC_BITS-1:0] PC0 = 'h0;
localparam [PC_BITS-1:0] RA0 = 'h7E;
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
reg [31:0] r4_init;
reg [31:0] r5_init;
reg [31:0] r6_init;
reg [31:0] r7_init;
reg [31:0] msp_tmp_init;
reg [31:0] msp_ld_init;
reg [31:0] msp_entry_init;
reg [31:0] msp_sum_init;

fx dut (
  .clk(clk), .rstb(rstb), .setb(setb), .idle(idle),
  .pc(pc), .pc0(pc0), .addr(addr), .size(size),
  .valid(valid), .write(write), .wdata(wdata), .rdata(rdata), .ready(ready),
  .r0_init(r0_init),
  .r4_init(r4_init),
  .r5_init(r5_init),
  .r6_init(r6_init),
  .r7_init(r7_init),
  .msp_tmp_init(msp_tmp_init),
  .msp_ld_init(msp_ld_init),
  .msp_entry_init(msp_entry_init),
  .msp_sum_init(msp_sum_init)
);

reg [31:0] mem [0:MEM_WORDS-1];
wire mem_in_range = (addr >= MEM_BASE) && (addr < MEM_BASE + MEM_WORDS*2);
wire [15:0] mem_word_index = (addr - MEM_BASE) >> 1;
integer ready_seed = 1;
reg msp_stall = 0;
`ifdef RANDOM_READY
always @(posedge clk) msp_stall <= ($random(ready_seed) & 3) != 0;
`endif
always @(posedge clk) begin
  if (!rstb) begin ready <= 0; rdata <= 0; end
  else begin
    ready <= valid && mem_in_range && !msp_stall;
    if (valid && mem_in_range) begin
      if (write) begin
        if (size == 1) begin
          if (addr[0]) mem[mem_word_index][15:8] <= wdata[7:0];
          else mem[mem_word_index][7:0] <= wdata[7:0];
        end else mem[mem_word_index] <= wdata[15:0];
      end else begin
        if (size == 1) rdata <= {16'd0, addr[0] ? mem[mem_word_index][15:8] : mem[mem_word_index][7:0]};
        else rdata <= {16'd0, mem[mem_word_index]};
      end
    end
  end
end

function automatic string asm_line(input logic [6:0] value);
  case(value)
    'h0: asm_line = "00000000: mov";
    'h4: asm_line = "00000004: mov";
    'hA: asm_line = "0000000A: mov";
    'h10: asm_line = "00000010: mov";
    'h16: asm_line = "00000016: mov";
    'h1A: asm_line = "0000001A: add";
    'h1C: asm_line = "0000001C: mov";
    'h20: asm_line = "00000020: mov";
    'h24: asm_line = "00000024: sub";
    'h28: asm_line = "00000028: mov";
    'h2C: asm_line = "0000002C: mov";
    'h30: asm_line = "00000030: and";
    'h32: asm_line = "00000032: mov";
    'h36: asm_line = "00000036: mov";
    'h3A: asm_line = "0000003A: xor";
    'h3E: asm_line = "0000003E: mov";
    'h42: asm_line = "00000042: add";
    'h42: asm_line = "00000042: ";
    'h48: asm_line = "00000048: dec";
    'h48: asm_line = "00000048: ";
    'h4C: asm_line = "0000004C: mov";
    'h4C: asm_line = "0000004C: ";
    'h52: asm_line = "00000052: mov";
    'h54: asm_line = "00000054: bit";
    'h58: asm_line = "00000058: jz";
    'h5A: asm_line = "0000005A: mov";
    'h5E: asm_line = "0000005E: mov";
    'h62: asm_line = "00000062: mov";
    'h66: asm_line = "00000066: clr";
    'h68: asm_line = "00000068: add";
    'h6A: asm_line = "0000006A: add";
    'h6C: asm_line = "0000006C: mov";
    'h70: asm_line = "00000070: mov";
    'h74: asm_line = "00000074: mov";
    'h78: asm_line = "00000078: add";
    'h78: asm_line = "00000078: ";
    'h78: asm_line = "00000078: ";
    'h7C: asm_line = "0000007C: add";
    'h7C: asm_line = "0000007C: ";
    'h7C: asm_line = "0000007C: ";
    RA0: asm_line = "return/idle sentinel";
    default: asm_line = "unknown pc";
  endcase
endfunction

function automatic logic asm_known(input logic [6:0] value);
  case(value)
    RA0: asm_known = 1'b1;
    'h0: asm_known = 1'b1;
    'h4: asm_known = 1'b1;
    'hA: asm_known = 1'b1;
    'h10: asm_known = 1'b1;
    'h16: asm_known = 1'b1;
    'h1A: asm_known = 1'b1;
    'h1C: asm_known = 1'b1;
    'h20: asm_known = 1'b1;
    'h24: asm_known = 1'b1;
    'h28: asm_known = 1'b1;
    'h2C: asm_known = 1'b1;
    'h30: asm_known = 1'b1;
    'h32: asm_known = 1'b1;
    'h36: asm_known = 1'b1;
    'h3A: asm_known = 1'b1;
    'h3E: asm_known = 1'b1;
    'h42: asm_known = 1'b1;
    'h42: asm_known = 1'b1;
    'h48: asm_known = 1'b1;
    'h48: asm_known = 1'b1;
    'h4C: asm_known = 1'b1;
    'h4C: asm_known = 1'b1;
    'h52: asm_known = 1'b1;
    'h54: asm_known = 1'b1;
    'h58: asm_known = 1'b1;
    'h5A: asm_known = 1'b1;
    'h5E: asm_known = 1'b1;
    'h62: asm_known = 1'b1;
    'h66: asm_known = 1'b1;
    'h68: asm_known = 1'b1;
    'h6A: asm_known = 1'b1;
    'h6C: asm_known = 1'b1;
    'h70: asm_known = 1'b1;
    'h74: asm_known = 1'b1;
    'h78: asm_known = 1'b1;
    'h78: asm_known = 1'b1;
    'h78: asm_known = 1'b1;
    'h7C: asm_known = 1'b1;
    'h7C: asm_known = 1'b1;
    'h7C: asm_known = 1'b1;
    default: asm_known = 1'b0;
  endcase
endfunction

function automatic string asm_mem_line(input logic [6:0] value);
  case(value)
    'h4: asm_mem_line = "00000004: mov";
    'hA: asm_mem_line = "0000000A: mov";
    'h10: asm_mem_line = "00000010: mov";
    'h1A: asm_mem_line = "0000001A: add";
    'h1C: asm_mem_line = "0000001C: mov";
    'h24: asm_mem_line = "00000024: sub";
    'h28: asm_mem_line = "00000028: mov";
    'h30: asm_mem_line = "00000030: and";
    'h32: asm_mem_line = "00000032: mov";
    'h3A: asm_mem_line = "0000003A: xor";
    'h3E: asm_mem_line = "0000003E: mov";
    'h42: asm_mem_line = "00000042: add";
    'h42: asm_mem_line = "00000042: ";
    'h48: asm_mem_line = "00000048: dec";
    'h48: asm_mem_line = "00000048: ";
    'h4C: asm_mem_line = "0000004C: mov";
    'h4C: asm_mem_line = "0000004C: ";
    'h54: asm_mem_line = "00000054: bit";
    'h5E: asm_mem_line = "0000005E: mov";
    'h68: asm_mem_line = "00000068: add";
    'h6A: asm_mem_line = "0000006A: add";
    'h6C: asm_mem_line = "0000006C: mov";
    'h70: asm_mem_line = "00000070: mov";
    'h74: asm_mem_line = "00000074: mov";
    'h78: asm_mem_line = "00000078: add";
    'h78: asm_mem_line = "00000078: ";
    'h78: asm_mem_line = "00000078: ";
    'h7C: asm_mem_line = "0000007C: add";
    'h7C: asm_mem_line = "0000007C: ";
    'h7C: asm_mem_line = "0000007C: ";
    default: asm_mem_line = asm_line(value);
  endcase
endfunction

task automatic debug_parallel(input logic [6:0] value);
begin
  case(value)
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
  r4_init = 0;
  r5_init = 0;
  r6_init = 0;
  r7_init = 0;
  msp_tmp_init = 0;
  msp_ld_init = 0;
  msp_entry_init = RA0;
  msp_sum_init = 0;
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
