# c2hdl
convert c to hdl

The current implementation is the standalone ISO C99 program `c2hdl.c`.
`asm2hdl.lisp`, `ilp.lisp`, `test-ilp.sh`, and the shell/Lisp driver
`c2hdl.sh` are **deprecated** and retained only for backup and reference. They
are not removed.

<pre>
Usage: ./c2hdl.sh [options] -c <file.c> -u <symbol>

Options:
  -h, --help       Show this help message
  -arch <arch>     rv32e (default), msp430 or arm
  -mabi <abi>      RISC-V ABI (default: ilp32e); rejected for msp430/arm
  -cc <compiler>   Compiler path (default: from -arch)
  -o <file.o>      Output object file name
  -c <file.c>      Source file to compile (can be used multiple times)
  -u <symbol>      Keep symbol/entry point (can be used multiple times)
  -objdump <cmd>   Path to objdump utility
  -objcopy <cmd>   Path to objcopy utility
  -ld <file.ld>    Linker script for -T (default: mem.ld per -arch)

Example:
  ./c2hdl.sh -c example/fibonacci.c -o example/fibonacci.o -u fibonacci
</pre>

## Deprecated Lisp implementation (backup)

**DEPRECATED:** this section documents the backup Lisp flow. Use `c2hdl.c` for
new development.

`asm2hdl.lisp` maps one RISC-V instruction to one `pc` state. `ilp.lisp`
schedules straight-line instructions into superstates so independent operations
can be synthesized in parallel and dependent ALU operations become a
combinational dataflow chain. Each superstate contains at most one memory
operation; its issue/wait/ready handshake is preserved. Direct branch targets,
function labels and call return points remain state entry points. JAL/JALR keep
their original simultaneous nonblocking assignments.

Generate an optimized FSM directly:

<pre>
./c2hdl.sh -ilp -c example/tea.c -o example/tea.o -u tinyenc -u tinydec
</pre>

`-ilp` selects an ILP-oriented GCC profile as well as the HDL superstate pass:
`-O2`, both instruction schedulers, register renaming, function inlining, loop
unrolling, loop-unroll-and-jam, induction-variable optimizations, omitted frame
pointers, and strict aliasing. Without `-ilp`, the original minimum-ROM profile
is preserved: `-Os`, no instruction scheduling or register renaming, no loop
unrolling, and an explicit frame pointer. Vectorization remains disabled in both
profiles because the generated backends are scalar. For the `-ilp` path,
`c2hdl.sh` builds the current `c2hdl.c` optimizer with `HOSTCC` (or reuses the
binary named by `C2HDLC`) instead of invoking deprecated `ilp.lisp`.

### Linker layout for large ILP programs

`mem.ld` places `.text` at address zero and starts the data RAM window at
`ALIGN(0x1000)` after all code and linker-allocated code-region metadata. Small
programs therefore retain the original `0x1000` data base. If inlining or loop
unrolling makes `.text` cross that boundary, the base advances to `0x2000`,
`0x3000`, and so on instead of overlapping `.rodata`, `.data`, or `.bss`. The
linker exports the resulting addresses as `__c2hdl_mem_base` and
`__c2hdl_mem_end`.

`c2hdl.sh` reads `__c2hdl_mem_base` from the ELF symbol table and uses that
offset for both memh formats and the MIF export; it no longer assumes a fixed
4096-byte binary prefix. When invoking `c2hdl` directly to generate a
testbench, pass the same address with `--mem-base` (the default remains
`0x1000`). For example:

<pre>
./c2hdl --opt --mem-base 0x2000 -s pqivf.o.s -t rv32e -top pq_hw_infer \
  -o pqivf.v -tb pqivf_tb.sv
</pre>

Run the dedicated regression with:

<pre>
BUILD_DIR=/tmp/c2hdl-layout TIMEOUT=180 bash test-c2hdl-layout.sh
</pre>

It checks small/large placement, initialized-data and memh offsets, and runs
`--no-opt`, `--opt`, `--opt1`, and `--axi --opt` simulations for a program whose
`.text` exceeds the original window.

#### Local AI / developer regression handoff

Run from the repository root with a host C compiler, RISC-V GCC/binutils,
iverilog/vvp, hexdump, and Python 3 installed. Neither regression uses Lisp or
SBCL. First run the new linker/layout regression and require a zero exit status
plus both success lines (the large addresses depend on the compiler version):

<pre>
BUILD_DIR=/tmp/c2hdl-layout TIMEOUT=180 bash test-c2hdl-layout.sh

PASS linker data window: small=0x1000 large=0x... text_end=0x...
PASS linker data window: memh offset and native/AXI base/opt/opt1 simulations
</pre>

Then rerun the existing three-mode semantic regression to check that the linker
change did not alter conversion behavior:

<pre>
BUILD_DIR=/tmp/c2hdl-quicksort TIMEOUT=180 bash test-c2hdl-quicksort.sh

PASS quicksort C probes: PC, registers, variables, and final RAM match
PASS quicksort C ILP: cycles ... -> ...; output and final RAM match
PASS quicksort C opt1: cycles ... -> ...; output and final RAM match
</pre>

Any linker overlap, incorrect exported data, missing `MEM_BASE`, HDL compile
failure, timeout, or behavior mismatch must be treated as a regression. Build
logs, ELF/map files, memh files, HDL, and testbenches remain under the selected
`BUILD_DIR` for inspection.

Or optimize an existing `asm2hdl.lisp` result without changing its module name:

<pre>
sbcl --script ilp.lisp -i example/tea.o.v -o example/tea.opt.v
</pre>

The optimizer expects `asm2hdl.lisp -g` input so function labels can be retained
as entry points. As with the original generator, `pc0` must select a valid entry
point and `ra0` supplies the idle return address. Superstates trade a longer
combinational path for fewer cycles; timing constraints still need to be checked
for the target FPGA.

Rebuild all examples from C and run baseline/optimized simulations with final
memory and output comparison:

<pre>
bash test-ilp.sh
# Optional: BUILD_DIR=/tmp/c2hdl-test TIMEOUT=180 bash test-ilp.sh
</pre>

The regression script uses `riscv32-linux-gnu-*` when available and otherwise
`riscv64-linux-gnu-*`; set `RISCV_PREFIX`, `CC`, `OBJDUMP`, or `OBJCOPY` to
override tool discovery. `SBCL`, `iverilog`, `vvp`, `hexdump`, and Python 3 are
also required. Interactive examples stop after the same completed I/O
transaction in both runs because their `main` functions intentionally loop
forever.

## example
### PQIVF IVF-inference assembly analysis

[Standalone HTML report](example/pqivf-arch-analysis.html): static metrics and complete C-source-annotated disassembly for only `pqivf_search_one` and `pqivf_infer_dma` across 21 successful cross-compilation targets. IO, libc, training, and other helper routines are excluded. The report supports dual-architecture comparison, search, and raw/clean assembly views. Download the HTML file and open it locally; all inference data and scripts are embedded, so no server or external assets are required.

### prime number search
![format](https://github.com/BHa2R00/c2hdl/blob/main/example/20260211213441_499x378_scrot.png)
![format](https://github.com/BHa2R00/c2hdl/blob/main/example/20260211213225_969x236_scrot.png)
![format](https://github.com/BHa2R00/c2hdl/blob/main/example/202602112127_2.gif)
### binarysearch
![format](https://github.com/BHa2R00/c2hdl/blob/main/example/20260205111902_639x471_scrot.png)
### helloworld
![format](https://github.com/BHa2R00/c2hdl/raw/main/example/202602081707.gif)
### levenshtein
![format](https://github.com/BHa2R00/c2hdl/blob/main/example/20260205105458_575x159_scrot.png)
### insertsort
![format](https://github.com/BHa2R00/c2hdl/blob/main/example/20260205092200_977x160_scrot.png)
### quicksort
![format](https://github.com/BHa2R00/c2hdl/raw/main/example/202602100041.gif)
![format](https://github.com/BHa2R00/c2hdl/blob/main/example/20260205011808_980x275_scrot.png)
### tea
![format](https://github.com/BHa2R00/c2hdl/blob/main/example/20260204204710_982x144_scrot.png)
### fibonacci
![format](https://github.com/BHa2R00/c2hdl/blob/main/example/20260204181818_980x171_scrot.png)

## Standalone C implementation

`c2hdl.c` implements both the original RISC-V assembly to Mealy FSM conversion
and the parallel superstate optimizer in one ISO C99 program. It does not invoke
SBCL or require any runtime files other than the input disassembly.

Compile it with the same command recorded at the end of the source file:

<pre>
gcc -std=c99 -O2 -Wall -Wextra -Werror -o c2hdl c2hdl.c
</pre>

Generate an optimized FSM directly from `objdump -S` output:

<pre>
./c2hdl -s example/fibonacci.o.s -t rv32e -top fibonacci -g -o fibonacci.v
</pre>

The default is `--opt`, which emits parallel superstates. Use `--no-opt` to emit
the original one-instruction-per-state FSM for differential regression:

<pre>
./c2hdl --no-opt -s example/fibonacci.o.s -t rv32e -top fibonacci -g -o fibonacci-base.v
</pre>

`--opt1` implies `--opt` and adds greedy dataflow forwarding plus dead register
write elimination. RV32E/I/M, MSP430 and ARM implement it. In
each pure combinational, memory-issue, or memory-complete
region, a definition such as `r1 = r2 + r3` can be folded into the following
`r4 = r1 * a1`, producing `r4 = (r2 + r3) * a1`. The substituted expression is
immediately available to the next instruction, so chains of three or more
instructions reach the same fixed point without rescanning the program. Sized
casts preserve the truncation formerly performed by each architectural register
write, and an expression-size limit falls back to committed writes.

A global control-flow liveness pass keeps definitions needed by successor blocks,
calls, returns, or valid DWARF C probes. Memory transactions and their ordering
are unchanged. `--opt1` normally has the same cycle count as `--opt`, because the
superstate schedule is unchanged; its additional benefit is fewer intermediate
register writes and redundant dataflow, not a second reduction of the same
states. Use `--opt1 --axi` to combine it with the AXI4-Lite adapter.

On the current MSP430 examples no straight-line run is eligible: GCC's runs
either carry flag side effects or define only the callee-saved r4-r10, which
the C ABI keeps visible, so the forwarding counters stay at zero there. The
analysis does run: `tests/fixtures/msp430/chains.s` chains values through
r11-r15 and reports `--opt1 forwarded 7 register reads, eliminated 7 dead
writes in 4 code regions`, with the same final RAM as `--no-opt`.

ARM takes part in the same analysis, but only for instructions whose entire
architectural effect is one register write: unconditional, flag-free
data-processing (`mov/mvn/and/eor/orr/bic/add/sub/rsb`), `mul`/`mla` without
`S`, and flag-free `lsl/lsr/asr`. An instruction that writes NZCV, a memory
transaction, a branch, or an `adc/sbc/rsc` form keeps its full body text and is
never forwarded through, so the flag side effects stay in place. In the example
set `tea` reports `--opt1 forwarded 13 register reads, eliminated 13 dead
writes in 7 code regions` with the same final RAM as `--no-opt`, and
`insertsort`/`quicksort` 2 each; the other images have no eligible run.

### Architecture support matrix

`c2hdl.c` converts the disassembly of several targets. The converter decodes
the textual disassembly, never the instruction encoding, so variable-length
targets are supported without an instruction decoder. Targets marked "flat"
keep the architectural program counter as the state register instead of the
dense `mealy_state` numbering.

| `-t` / `-arch` | State | Data | Endianness | Memory | `--opt` | `--opt1` | `--axi` |
| --- | --- | --- | --- | --- | --- | --- | --- |
| `rv32e`, `rv32em`, `rv32i`, `rv32im`, `rv64i` | dense `mealy_state` | 32/64-bit | little | `lw/lh/lb` + signed/unsigned | yes | yes | yes |
| `msp430` | dense `mealy_state` | 16-bit | little | `.w`/`.b` at byte addresses | dense blocking chain | yes (no eligible run in the current examples) | yes |
| `arm` (`armv4t-a32`) | dense `mealy_state` | 32-bit | little | word/halfword/byte, signed loads | dense blocking chain | yes (flag-free single-register instructions only) | yes |

Both non-RISC-V targets use the same dense `mealy_state` numbering as RV32
under `--opt` (a microstep inside a multi-step instruction keeps the state and
advances an internal microstep counter); `--no-opt` keeps the flat `pc`.

`--axi` uses the same AXI4-Lite adapter on every target. ARM's 32-bit data path,
byte lanes and size codes (log2 width) are already what the adapter expects;
MSP430's native `size` is a byte count (1 or 2) rather than a log2 code, so its
write strobe is mapped per target and the testbench slave assembles a 32-bit
beat from two consecutive 16-bit RAM entries.

**ARM** is the ARMv4T A32 state only: fixed 32-bit instructions, AAPCS, soft
float, `-march=armv4t -marm`. Supported instruction forms are `and/eor/sub/rsb/
add/adc/sbc/rsc/tst/teq/cmp/cmn/orr/mov/bic/mvn` with immediate operands and
`lsl/lsr/asr/ror/rrx` shifted operands, `mul`/`mla`, single-register
`ldr/str/ldrb/strb/ldrh/strh/ldrsb/ldrsh` with pre/post-index and writeback,
multi-register `ldm/stm` plus `push/pop` (each register transfer is its own
memory microstep), `b`/`bl`/`bx`, and the conditional and `s` forms of all of
them. Every condition suffix is evaluated against the NZCV bits, `cmp/cmn/tst/
teq` only update flags, `r15` reads observe `pc + 8`, and `ldr rN, [pc, #imm]`
is resolved against the `.word` literal pool in the instruction stream. Thumb,
Thumb-2, VFP/NEON, ARMv5+ instructions and anything not modelled are rejected
with the offending assembly line and PC — never turned into a NOP.

**MSP430** is the baseline CPU: 16-bit data and addresses, little-endian,
`-mcpu=msp430 -mhwmult=none`. Supported are `mov/add/addc/sub/subc/cmp/and/bis/
bic/bit/xor`, `inc/dec/incd/decd`, `rla/rra/rlc/rrc`, `inv/sxt/clr`, the
register-set/clear status pseudo-ops, `jmp/jz/jnz/jn/jge/jl/jc/jnc`, `call`,
`ret`, `push/pop` and `nop`, over register, immediate, indexed, absolute,
symbolic, indirect and `@Rn+` addressing. Instructions that need two memory
transactions (memory-to-memory `mov`, a memory destination ALU form, a
two-memory ALU) are expanded into a read microstep and a store microstep that
share the architectural PC and are selected by an internal step counter, so no
state owns more than one memory transaction. `--opt` merges straight-line runs
of pure register instructions into one blocking dataflow chain. `--no-opt` and
`--opt` differ only in that merge.

Multi-word multiplication and division on MSP430 call helper routines, so
`libgcc` must supply them: the local toolchain checks
`msp430-elf-gcc -mcpu=msp430 -mhwmult=none -print-libgcc-file-name` and the
sibling `libmul_none.a`, which `test-arch.sh` links explicitly.

#### Multi-target regression (`test-arch.sh`)

<pre>
bash test-arch.sh rv32
MSP430_PREFIX=msp430-elf bash test-arch.sh msp430
ARM_PREFIX=arm-none-eabi bash test-arch.sh arm
bash test-arch.sh all
</pre>

For every target and test program the script rebuilds the ELF from C with the
target's own options and linker script, disassembles it, converts the same
`.s` with `--no-opt` and `--opt`, and simulates all four combinations (fixed and
random `ready` backpressure, via `-DRANDOM_READY`). It fails on any unmapped
instruction warning, mismatch between `--no-opt` and `--opt` final RAM, change
caused by random backpressure, or timeout, and prints the instruction and
superstate counts plus both cycle counts.

The regression inputs are the ordinary example programs, compiled unchanged for
every target. `example/directed.c` is portable C99 that uses only the
explicit-width types from `include/stdint.h`; it is the same file for rv32,
MSP430 and ARM, and it is never duplicated per architecture. `test-arch.sh`
compiles that same source for the host (`tests/golden_directed_out.c`), runs it,
and compares the values the generated hardware leaves in memory, so the 16-bit
MSP430 and 32-bit ARM results are checked against an independent architectural
reference taken from identical C.

`include/stdint.h` derives every typedef from the compiler's predefined
`__INTn_TYPE__` macros, so `uint32_t` is 32 bits on every target: on MSP430 and
ARM `int` is 16 bits, and a hardcoded `typedef int int32_t` would have silently
made portable C miscompile there.

#### Per-example regression (`tests/regress.sh`)

`test-arch.sh` drives one portable program (`example/directed.c`) across
targets. `tests/regress.sh` is the complementary harness: it rebuilds each real
example with a deterministic driver and compares the hardware against a host
build of the same driver.

<pre>
bash tests/regress.sh rv32e                 # one target, all examples, all variants
bash tests/regress.sh rv32i
VARIANTS="base opt1" bash tests/regress.sh rv32im
AXI=0 RANDOM_READY=0 EXAMPLES="quicksort" bash tests/regress.sh rv32i
</pre>

Each example has a driver in `tests/drivers/&lt;example&gt;_driver.c`. The driver
includes the example source unchanged, fills the globals the algorithm reads
with a fixed pattern, calls the algorithm, and writes the results to `hw_out`
and to the data window. Because the driver is also compiled for the host
(`-DHW_HOST_MAIN`), the expected values come from the same C rather than from a
hand-copied table, and they hold for any target and word size.

For each example the script compiles the device image, disassembles it, and
converts it with each of `--no-opt` / `--opt` / `--opt1` (base, opt, opt1);
every variant is then simulated with fixed `ready`, with random `ready`
backpressure (`-DRANDOM_READY`), and — unless `AXI=0` — through the AXI4-Lite
interface (`--axi`). It fails on an unmapped-instruction warning, a failed
simulation assertion, a mismatch against the host reference, or a difference in
final RAM between variants. The AXI and random-ready runs are checked but not
printed; the reported line is the instruction count, the superstate statistics
and the cycle counts for the plain runs.

A variant the target rejects (an unimplemented feature, exit status 2) is
reported as `opt1=unsupported` and the rest of the target still runs.
`bash tests/regress.sh all` walks every implemented target and skips the
ones with no linker script yet (currently `m68k`) instead of failing; naming
such a target explicitly still fails loudly.

`PERF.md` collects one such aggregate run into tables: per-target, per-example
instruction counts, superstate statistics, `--opt1` forwarding and dead-write
counts, `--no-opt` / `--opt` / `--opt1` / `--opt --axi` cycle counts, and HDL
line counts.

The default example list is `binarysearch fibonacci insertsort jal_symbol
levenshtein prime quicksort tea`.  `helloworld` is interactive (it polls the
tty), and `pqivf` needs a change to its own include handling before it can be
compiled here (see `TODO.md`); neither is in the default list.  `prime` is:
its driver calls only `primep`, not the interactive loop.

Two toolchain details:

- `rv32e` has no multilib, so `riscv32-unknown-elf`'s `libgcc.a` is an rv32i
  build and the linker rejects the mismatched ISA string. The harness links a
  one-line division probe to find out, and falls back to the in-tree
  `tests/drivers/support_softdiv.c`.
- `example/levenshtein.c` uses `jr 20(t1)`, a computed jump the converter used
  to emit as `pc <= 20`, dropping the base register. `jr` with an offset now
  lowers to `pc <= $signed(off) + $signed(base)`.

### C-only quicksort semantic regression

#### Local AI / developer runbook

Run all commands from the repository root. No Lisp implementation or SBCL is
used.

1. Install a host C compiler, RISC-V GCC/binutils (including readelf),
   iverilog/vvp, hexdump, and Python 3. For example, on Debian/Ubuntu:

   <pre>
   apt-get install build-essential python3 iverilog bsdmainutils \
     gcc-riscv64-linux-gnu binutils-riscv64-linux-gnu
   </pre>

   The script prefers `riscv32-linux-gnu-*` when available and otherwise uses
   `riscv64-linux-gnu-*`. Override `RISCV_PREFIX`, `CC`, `OBJDUMP`, `OBJCOPY`,
   `READELF`, `HOSTCC`, `IVERILOG`, or `VVP` for a different installation.

2. Run the complete regression. A custom build directory makes the artifacts
   easier to inspect; `TIMEOUT` is the wall-clock limit in seconds for each vvp
   run.

   <pre>
   BUILD_DIR=/tmp/c2hdl-quicksort TIMEOUT=180 bash test-c2hdl-quicksort.sh
   </pre>

3. Require a zero exit status and the following success lines (cycle counts can
   vary with the compiler version):

   <pre>
   quicksort sorted-array check: PASS (75 distinct signed values)
   PASS quicksort C probes: localized readelf markers
   PASS quicksort C probes: PC, registers, variables, and final RAM match
   PASS quicksort C ILP: cycles ... -> ...; output and final RAM match
   PASS quicksort C opt1: cycles ... -> ...; output and final RAM match
   </pre>

   Any PC/register/C-variable assertion, final-memory mismatch, timeout, or HDL
   compile failure makes the script stop immediately with a nonzero status.

4. Inspect `$BUILD_DIR/work` when debugging. `base.log` and `opt.log` are the
   push/sort/pop differential runs; `base.c_model.log` and `opt.c_model.log`
   are the generated-testbench behavior-assertion runs. Each directory also
   contains `quicksort.o.v`, `c_model_tb.sv`, `final.memh`, and the compiled vvp
   image. The common ELF, disassembly, and readelf output are directly under
   `$BUILD_DIR/work` as `quicksort.o`, `quicksort.o.s`, and `quicksort.debug`.

5. To inspect C probes in a waveform after the regression, rerun the optimized
   generated testbench with `FST` enabled:

   <pre>
   cd /tmp/c2hdl-quicksort/work/opt
   iverilog -g2012 -DFST -s quicksort_tb -o c_model_fst.vvp c_model_tb.sv
   vvp c_model_fst.vvp
   </pre>

   Open `quicksort_tb.fst` and search for `c_probe_`. Use `-DFSDB` instead when
   the simulator provides FSDB PLI support.

The script compiles `example/quicksort.c` once with the ILP-oriented GCC profile,
then generates `--no-opt`, `--opt`, and `--opt1` HDL from that same disassembly. It
extracts `push_a`, `quicksort`, and `pop_a` entry addresses from the new symbol
table, runs 75 distinct deterministic input values through push/sort/pop, checks
the signed sorted result, and compares simulator output and final RAM between
the two HDL variants. A second pass runs the generated testbenches with DWARF
C-variable probes and the sequential behavior reference, checking PC, registers,
valid variable locations, and every final RAM word.

The literal addresses in `example/quicksort.o_tb.sv` belong to the checked-in
`example/quicksort.o.s`. Do not reuse those literals after recompiling with a
different GCC profile: function entries can move, and an invalid `pc0` can leave
either the optimized or unoptimized FSM waiting forever. This is a testbench
entry-address issue, not evidence of an ILP superstate failure.

Optimized modules use a dense internal `mealy_state` instead of sparse original
instruction addresses as case labels. `mealy_state_arch` and `mealy_arch_state`
translate between dense states and architectural PCs. Direct branches use dense
state constants, while indirect jumps and returns use the address-mapping
function. The module's external `pc0` and `pc` interfaces retain their original
RISC-V address semantics, so `AUIPC`, link registers, testbenches, and ASM-line
assertions continue to observe architectural addresses.

### AXI4-Lite data-memory mode

The default external data-memory interface remains the original
`valid/ready` protocol. Pass `--axi` to generate an AXI4-Lite master instead:

<pre>
./c2hdl --axi -s example/fibonacci.o.s -t rv32e -top fibonacci \
  -o fibonacci-axi.v -tb fibonacci-axi_tb.sv
</pre>

The generated `<module>_axi_lite_master` adapts the FSM's native request to the
AW, W, B, AR, and R channels, including independent AW/W handshakes and duplicate
request suppression. The generated testbench includes an AXI slave RAM and the
same ASM-line assertions. `--axi` works with `--no-opt`, the default superstate
optimizer, and `--opt1`. Instruction decode remains inside the generated FSM, so no unused
external instruction-ROM bus is introduced.

Supported targets are `rv32e`, `rv32em`, `rv32i`, `rv32im`, and `rv64i`. The
`-clk`, `-rstb`, `-setb`, `-idle`, and `-pc` options rename their corresponding
signals. All eight C examples have been checked against the Lisp implementation
with identical final memory and program output; the generated optimized modules
also pass synthesis checks.

### ASM-line assertions in generated testbenches

Pass `-tb` together with `-o` to generate a self-contained SystemVerilog
testbench with a simple RAM, timeout handling, and immediate assertions:

<pre>
./c2hdl -s example/fibonacci.o.s -t rv32e -top fibonacci \
  -o fibonacci.v -tb fibonacci_tb.sv
iverilog -g2012 -s fibonacci_tb -o fibonacci_tb.vvp fibonacci_tb.sv
vvp fibonacci_tb.vvp
</pre>

The assertions stop at the first error and report the corresponding assembly
line for an unknown `pc`, an out-of-range memory address, a request that changes
while `ready=0`, or `valid` failing to clear after `ready`. Optimized
superstates map back to their complete assembly block, while memory assertions
identify the specific load or store within that block. The timeout assertion
also reports the last active assembly block.

### C-variable waveform probes and behavior assertions

Objdump's interleaved C source does not describe variable locations. To enable
source-named probes, pass the location information for the same ELF object used
to produce the disassembly:

<pre>
LC_ALL=C riscv64-linux-gnu-readelf --debug-dump=info,loc fibonacci.o > fibonacci.debug
./c2hdl -s fibonacci.o.s -t rv32e -top fibonacci \
  -o fibonacci.v -tb fibonacci_tb.sv --debug-info fibonacci.debug
</pre>

For each register-resident variable or formal parameter, the testbench emits
`c_probe_<function>_<variable>`, a `_valid` signal, and a `_model` reference
value. DWARF location lists select the register by the current architectural PC;
a direct register location is restricted to its function's `low_pc/high_pc`
range. Consequently a reused register is not presented as the same C variable
outside its valid scope. All probes are inside the existing `FST`/`FSDB`
`$dumpvars(0, ...)` hierarchy, so no additional waveform setup is needed.

With these probes enabled, the testbench also contains an independent sequential
architectural reference state. At each non-memory commit it executes the original
instruction sequence of the DUT superstate; a memory superstate is committed only
when `ready` completes. Assertions compare the DUT PC, every used architectural
register, and each valid C-variable probe against this reference. Under `--opt1`,
a per-superstate exactness mask excludes only writes proven dead by CFG liveness;
the reference then resynchronizes those don't-care registers to the DUT before
the next superstate. Registers used by valid C probes remain live and exact. At
idle, every reference RAM word must also equal the DUT RAM. This checks the compiled C
program's architectural behavior without evaluating transient combinational
values inside a superstate. Variables represented only on the stack, in memory,
or optimized away have no fabricated register probe; existing memory assertions
and the final RAM comparison still cover their effects.

Compile the testbench with `-DDEBUG_ASM` to print every entered state and its
assembly text. Compile with `-DDEBUG_PARALLEL` to print the original instructions
scheduled into each parallel superstate. The latter uses `fork ... join` groups:
`COMB` marks a combinational superstate, while `ISSUE` and `COMPLETE` separate the
two phases around a memory request. Only phases containing at least two
instructions are reported. Concurrent display order is not guaranteed, but each
line carries its original instruction PC. Edit the generated initialization
block when an example needs specific input data or memory-mapped peripherals.

Waveform dumping is disabled by default. Compile with `-DFST` to write
`<module>_tb.fst` through `$dumpfile/$dumpvars`, or with `-DFSDB` to write
`<module>_tb.fsdb` through `$fsdbDumpfile/$fsdbDumpvars`. The two macros are
independent; FSDB simulation requires a simulator with the corresponding FSDB
PLI support.

## Resolved: location-list C-variable probes under the ILP profile

A local regression reported that the sorted-array comparison passed but the
generated testbench contained no C-variable behavior checks. The underlying
compatibility issue was the readelf location-list format. The parser accepted
legacy one-line entries with an explicit offset:

<pre>
00000010 000001c8 00000208 (DW_OP_reg10 (a0))
</pre>

Newer binutils can instead print view-based `.debug_loc` or `.debug_loclists`
entries across several lines:

<pre>
00000010 000001c8 (base address)
00000015 v0000000 v0000017 views at 0000000c for:
         000001c8 00000208 (DW_OP_reg10 (a0))
</pre>

The parser now tracks the active list offset through `base address` and
`views at ... for:` records, then resolves the following PC-range expression.
Lists without a base-address record use their first `views` offset. Legacy
three-column entries remain supported. Each range retains its own register, so
a variable whose register changes across PC intervals selects the appropriate
DUT and reference register in the generated combinational probe.

`DW_OP_entry_value`, `DW_OP_bregN`, `DW_OP_fbreg`, and other non-simple-register
expressions are deliberately skipped rather than presented as a register probe.
Their architectural effects remain covered by the register and final-RAM checks.

The regression was also strengthened: merely finding an arbitrary `c_probe_`
or a function parameter is no longer enough. Both generated testbenches must
contain the location-list-backed local probes `c_probe_quicksort_q`,
`c_probe_quicksort_r`, and `c_probe_quicksort_p` before simulation starts.

Verified with GCC 16.2.0 and binutils 2.47 using both default DWARF5
`.debug_loclists` and `-gdwarf-4` `.debug_loc`, as well as the default GCC 12
flow. All native differential runs, local-variable/PC/register assertions, and
final-RAM comparisons pass. The GCC 16 run completes with matching output and
memory and `41317 -> 33189` cycles.

## Resolved: readelf locale handling for DWARF probes

The location-list regression exposed a second environment dependency: binutils
can translate `(base address)` and `<End of list>` while leaving the numeric
records intact. The regression now fixes the locale at the point where the
artifact is produced:

<pre>
LC_ALL=C "$READELF" --debug-dump=info,loc "$WORK/quicksort.o" \
  > "$WORK/quicksort.debug"
</pre>

This makes `quicksort.debug` deterministic regardless of the caller's `LANG` or
`LC_ALL`; the manual readelf example above uses the same prefix.

The standalone parser also no longer depends on those two English markers. A
numeric record whose first offset matches a `DW_AT_location` list is retained as
a pending base entry, and the following `views at` record activates that list.
Blank structural separators clear the active list even when the textual end
marker is translated. Legacy three-column records are unchanged.

A regression self-test replaces `(base address)` and `<End of list>` with
Chinese text in a copy of the readelf artifact, regenerates the optimized
testbench, and requires it to be byte-identical to the C-locale testbench. This
checks standalone `c2hdl.c` behavior rather than only verifying the script's
locale override. The runbook therefore also accepts this success line:

<pre>
PASS quicksort C probes: localized readelf markers
</pre>

## Resolved hardening issues in IVF-PQ conversion

These were found while converting the inference kernels of a pure-C89 IVF-PQ
vector-search implementation (`example/pqivf.c`) into Mealy FSMs. Each item was
reproduced on `rv32e` / `ilp32e` with `-Os`.

### 1. Fixed: branch targets without a radix prefix

Objdump can print targets such as `2c` without a `0x` prefix. The C converter
previously copied that text into Verilog, producing the invalid statement
`pc <= 2c`. It now recognizes both decimal and unprefixed hexadecimal targets
and always emits an explicit literal such as `pc <= 'h2C`. This fixes native,
`--no-opt`, and optimized output.

### 2. Fixed: `--axi --opt` rejected conditional branches

The same target-parsing problem made direct branches look like unsupported
indirect control flow. With hexadecimal target recognition fixed, conditional
branches map to dense states correctly in `--axi --opt`. The generated testbench
also uses case equality (`===`) when checking request stability so unknown,
unused load `wdata` bits do not cause false assertion failures.

### 3. Expected linker behavior: `static` kernels need an exported entry

`-Wl,--gc-sections` removes `static` functions that no global symbol references,
so `objdump` output is empty and FSM conversion has nothing to work from. This
is expected linker behaviour, but it is easy to hit: `example/pqivf.c` keeps its
inference kernels `static`, so it ships a set of thin global wrappers
(`pq_hw_*`) purely to provide `-u` entry points, matching the convention used by
the other examples (`binarysearch`, `push_a`).

### Resolution and regression

All 406 instructions in the linked IVF-PQ inference image now convert in both
native `--no-opt` and `--axi --opt` modes. All six exported `pq_hw_*` entries
complete AXI simulation successfully, and the AXI design passes synthesis checks.
`binarysearch` also completes `--axi --opt` simulation. The legacy examples still
generate and compile in both modes, and ASan/UBSan checks pass for every input.

`test-ilp.sh` strips the `$finish called at <time>` timestamp before
diffing baseline against optimized logs. The optimized build legitimately
finishes in fewer cycles, so wall-clock time is expected to differ and is not a
semantic mismatch.

### Regression table (re-measured against `example/pqivf.c`)

Verified against `5b0db41`. State counts are taken from c2hdl's own report
(`N instructions -> M superstates`) rather than by counting `case` labels, so
they are authoritative.

| entry point | asm | `--no-opt` | `--opt` | `--axi --opt` | cycles | iverilog |
|---|---|---|---|---|---|---|
| `pq_hw_lut_lookup` | 32 | 32 instr | 11 superstates | 11 | 9 | **PASS** |
| `pq_hw_build_lut` | 138 | 138 instr | 77 superstates | 77 | 11529 | **PASS** |
| `pq_encode_residual` | 133 | 133 instr | 73 superstates | 73 | 11529 | **PASS** |
| `pq_hw_vec_l2sq` | 82 | 82 instr | 41 superstates | 41 | 11529 | **PASS** |
| `pq_hw_vec_normsq` | 79 | 79 instr | 39 superstates | 39 | 11529 | **PASS** |
| `pq_hw_ivf_assign` | 104 | 104 instr | 53 superstates | 53 | 11529 | **PASS** |

All six entry points pass iverilog elaboration and complete AXI simulation
without hitting the timeout assertion.

Note that the previously published state counts were one higher than measured
here for five of the six rows (for example 78 versus 77 for `pq_hw_build_lut`).
The figures above come from c2hdl's own superstate report.

The five functions with calls settle at 11529 cycles because the generated
testbench runs the kernel to completion on default inputs; `pq_hw_lut_lookup`
finishes in 9 cycles since it performs no memory traffic.

### Superstate optimization results (legacy examples)

Measured against `9d9fd6c` with the default minimum-ROM profile. State counts
come from c2hdl's own report, and cycles are `--axi --opt` simulations of the
generated assertion testbench.

| example | asm | `--no-opt` | `--opt` | max instr/state | cycles | iverilog |
|---|---|---|---|---|---|---|
| `fibonacci` | 37 | 37 instr | 23 superstates | 3 | 56 | **PASS** |
| `binarysearch` | 21 | 21 instr | 8 superstates | 7 | 22 | **PASS** |
| `levenshtein` | 58 | 58 instr | 36 superstates | 4 | 3 | **PASS** |
| `tea` | 146 | 146 instr | 56 superstates | 13 | 63 | **PASS** |
| `quicksort` | 227 | 227 instr | 142 superstates | 4 | 51 | **PASS** |
| `insertsort` | 135 | 135 instr | 76 superstates | 3 | 51 | **PASS** |

Cycle reduction against the unoptimized `--no-opt` build, measured with the
repository testbenches:

| example | `--no-opt` | `--opt` | reduction |
|---|---|---|---|
| `fibonacci` | 39 | 34 | 12.8% |
| `binarysearch` | 19 | 14 | 26.3% |
| `levenshtein` | 5 | 3 | 40.0% |
| `tea` | 137 | 55 | 59.9% |
| `quicksort` | 38 | 31 | 18.4% |
| `insertsort` | 38 | 31 | 18.4% |

Compression depth tracks the ratio of ALU work to memory traffic, because a
superstate may contain at most one memory operation. `tea` reaches 13
instructions per superstate since its `swmul` inner loop is pure shift-and-add
with no load or store, while `insertsort` and `quicksort` settle at 3 and 4
because every arithmetic instruction is followed by a load or store.

The `-ilp` GCC profile reduces the assembly fed to the converter as well. For
`fibonacci`, `-O2` inlines `fibonacci_step` into `fibonacci` and removes the
call, so the disassembly shrinks from 66 lines to 32 (37 instruction lines down
to 14, with the single `jal` eliminated). Vectorization stays disabled in both
profiles because the generated backends are scalar.


### Fixed: `jal` to a named symbol

Objdump can print a call as `jal 8 <mul_runtime>`. The parser now treats the
`<...>` portion as a symbol annotation rather than as a second operand, so the
instruction retains its numeric target and the default `ra` link register.
Control-flow tokens retain their original spelling until target parsing, so both
`0x68` and bare `68` are parsed exactly once as hexadecimal 0x68. Bare targets
are therefore hexadecimal: `j 10` targets `'h10`, not decimal 10. An
unresolvable direct target produces a diagnostic with the instruction PC and
opcode instead of malformed HDL.

For the reproduction in `example/jal_symbol.o.s`, the generated statement is now
valid and has the correct link semantics:

```verilog
'h00000044 : begin pc <= 'h8; ra <= pc + 4; end
```

The committed reproduction files remain available for regression:

| file | role |
|---|---|
| `example/jal_symbol.c` | minimal C source |
| `example/jal_symbol.o` | prebuilt object |
| `example/jal_symbol.o.s` | disassembly with two named-symbol calls |
| `example/pqivf_vec_l2sq.o` | real-world prebuilt object |
| `example/pqivf_vec_l2sq.o.s` | disassembly with two such calls |

Both native and AXI-optimized versions of `target_fn(5)` return the expected 21.
The IVF-PQ reproduction also passes AXI simulation and synthesis checks.
