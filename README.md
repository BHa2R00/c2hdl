# c2hdl
convert c to hdl

The current implementation is the standalone ISO C99 program `c2hdl.c`.
`asm2hdl.lisp`, `mealyopt.lisp`, `test-mealyopt.sh`, and the shell/Lisp driver
`c2hdl.sh` are **deprecated** and retained only for backup and reference. They
are not removed.

<pre>
Usage: ./c2hdl.sh [options] -c <file.c> -u <symbol>

Options:
  -h, --help       Show this help message
  -arch <arch>     RISC-V architecture (default: rv32e)
  -mabi <abi>      RISC-V ABI (default: ilp32e)
  -cc <compiler>   Compiler path (default: riscv32-linux-gnu-gcc)
  -o <file.o>      Output object file name
  -c <file.c>      Source file to compile (can be used multiple times)
  -u <symbol>      Keep symbol/entry point (can be used multiple times)
  -objdump <cmd>   Path to objdump utility

Example:
  ./c2hdl.sh -c example/fibonacci.c -o example/fibonacci.o -u fibonacci
</pre>

## Deprecated Lisp implementation (backup)

**DEPRECATED:** this section documents the backup Lisp flow. Use `c2hdl.c` for
new development.

`asm2hdl.lisp` maps one RISC-V instruction to one `pc` state. `mealyopt.lisp`
schedules straight-line instructions into superstates so independent operations
can be synthesized in parallel and dependent ALU operations become a
combinational dataflow chain. Each superstate contains at most one memory
operation; its issue/wait/ready handshake is preserved. Direct branch targets,
function labels and call return points remain state entry points. JAL/JALR keep
their original simultaneous nonblocking assignments.

Generate an optimized FSM directly:

<pre>
./c2hdl.sh -mealyopt -c example/tea.c -o example/tea.o -u tinyenc -u tinydec
</pre>

Or optimize an existing `asm2hdl.lisp` result without changing its module name:

<pre>
sbcl --script mealyopt.lisp -i example/tea.o.v -o example/tea.opt.v
</pre>

The optimizer expects `asm2hdl.lisp -g` input so function labels can be retained
as entry points. As with the original generator, `pc0` must select a valid entry
point and `ra0` supplies the idle return address. Superstates trade a longer
combinational path for fewer cycles; timing constraints still need to be checked
for the target FPGA.

Rebuild all examples from C and run baseline/optimized simulations with final
memory and output comparison:

<pre>
bash test-mealyopt.sh
# Optional: BUILD_DIR=/tmp/c2hdl-test TIMEOUT=180 bash test-mealyopt.sh
</pre>

The regression script uses `riscv32-linux-gnu-*` when available and otherwise
`riscv64-linux-gnu-*`; set `RISCV_PREFIX`, `CC`, `OBJDUMP`, or `OBJCOPY` to
override tool discovery. `SBCL`, `iverilog`, `vvp`, `hexdump`, and Python 3 are
also required. Interactive examples stop after the same completed I/O
transaction in both runs because their `main` functions intentionally loop
forever.

## example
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
same ASM-line assertions. `--axi` works with both the default superstate optimizer
and `--no-opt`. Instruction decode remains inside the generated FSM, so no unused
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

Compile the testbench with `-DDEBUG_ASM` to print every entered state and its
assembly text. Edit the generated initialization block when an example needs
specific input data or memory-mapped peripherals.

Waveform dumping is disabled by default. Compile with `-DFST` to write
`<module>_tb.fst` through `$dumpfile/$dumpvars`, or with `-DFSDB` to write
`<module>_tb.fsdb` through `$fsdbDumpfile/$fsdbDumpvars`. The two macros are
independent; FSDB simulation requires a simulator with the corresponding FSDB
PLI support.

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

`test-mealyopt.sh` strips the `$finish called at <time>` timestamp before
diffing baseline against optimized logs. The optimized build legitimately
finishes in fewer cycles, so wall-clock time is expected to differ and is not a
semantic mismatch.

### Regression table (re-measured against `example/pqivf.c`)

Counts below were re-measured from the committed example. The AXI column now
passes in both modes for every entry point, confirming the branch-target and
`--axi --opt` fixes.

| entry point | asm | states `--no-opt` | states `--opt` | `--axi --opt` | iverilog |
|---|---|---|---|---|---|
| `pq_hw_lut_lookup` | 32 | 24 | 11 | ok (11) | **PASS** |
| `pq_hw_build_lut` | 138 | 68 | 78 | ok (78) | FAIL |
| `pq_hw_encode_residual` | 133 | 64 | 74 | ok (74) | FAIL |
| `pq_hw_vec_l2sq` | 82 | 44 | 42 | ok (42) | FAIL |
| `pq_hw_vec_normsq` | 79 | 42 | 40 | ok (40) | FAIL |
| `pq_hw_ivf_assign` | 104 | 60 | 52 | ok (52) | FAIL |

Five entry points still fail iverilog elaboration. See the next section.

### Remaining defect: `jal` to a named symbol

#### Summary

When `objdump` prints a `jal` target as a **named symbol** rather than a bare
numeric address, the conversion mis-compiles the instruction. The destination
register and the link-register assignment are emitted in the wrong order, and the
return address is assigned to a bare number instead of the link register.

This blocks iverilog elaboration for any function that makes such a call.

#### Reproduction files (committed under `example/`)

A minimal case, so the defect can be checked without building the whole kernel:

| file | role |
|---|---|
| `example/jal_symbol.c` | 12-line C source that triggers the defect |
| `example/jal_symbol.o` | prebuilt object, so no cross toolchain is required |
| `example/jal_symbol.o.s` | disassembly fed to `c2hdl` |

A real-world case from the IVF-PQ kernel:

| file | role |
|---|---|
| `example/pqivf_vec_l2sq.o` | prebuilt object |
| `example/pqivf_vec_l2sq.o.s` | disassembly containing 2 such calls |

#### Minimal reproduction

    ./c2hdl --no-opt -s example/jal_symbol.o.s -t rv32e \
            -top target_fn -g -o out.v -tb out_tb.sv
    iverilog -g2012 -s target_fn_tb -o sim.vvp out_tb.sv

The disassembly contains:

```
  44:	fc5ff0ef          	jal	8 <mul_runtime>
  48:	fb9ff0ef          	jal	0 <helper>
```

Current output (`--no-opt`):

```verilog
'h00000044 : begin pc <= <mul_runtime>; 8 <= pc + 4; end
'h00000048 : begin pc <= <helper>;      0 <= pc + 4; end
```

iverilog then reports:

```
./out.v:79: syntax error
./out.v:79: error: Malformed statement
```

In the optimised build (`--opt`, and likewise under `--axi`) the same
instructions become:

```verilog
    mealy_state <= 0; 88 <= pc + 4;
```

#### What is wrong

Three separate defects in one statement:

1. `pc <= <mul_runtime>` — `<...>` is not a Verilog literal. The symbol name is
   being emitted as if it were the target value.
2. `8 <= pc + 4` — the return address is assigned to a bare number. It should go
   to the link register (`ra`, or `a0`/`a1` depending on the `jal` form).
3. `8` lacks a radix prefix. Even if the assignment target were correct, `8`
   would need to be `'h8`.

Defect 3 was fixed for the *direct branch* case by the previous commit; it
survives here because symbol targets take a different code path.

#### Expected behaviour

For `jal 8 <mul_runtime>` the emitted statement should assign the resolved
numeric target to the program counter / state register, and the return address to
the link register:

```verilog
'h00000044 : begin pc <= 'h8; ra <= 'h48; end
```

`8` is the call target taken from the disassembly, and `48` is the instruction
following the `jal` (`44 + 4`), which is the value the link register must hold. The numeric address `8` is already present in the disassembly line — it
is the token immediately before `<mul_runtime>` — so no symbol resolution is
actually required. The parser simply needs to read that number instead of the
symbol text.

#### Suggested fix location

`parse_hex_address()` in `c2hdl.c` rejects `<mul_runtime>`, and the caller then
falls into a branch that treats the symbol text as a value. Parsing should either:

- accept the numeric address that precedes `<symbol>` in the objdump line, or
- on parse failure, report a diagnostic naming the instruction rather than
  emitting malformed HDL.

#### Impact on the IVF-PQ example

`example/pqivf.c` defines `__mulsi3` itself, so every build produces at least one
such call. Five of the six exported entry points are affected:

| entry point | `jal <symbol>` count | iverilog |
|---|---|---|
| `pq_hw_lut_lookup` | 0 | **PASS** |
| `pq_hw_build_lut` | 4 | FAIL |
| `pq_encode_residual` | 4 | FAIL |
| `pq_hw_vec_l2sq` | 2 | FAIL |
| `pq_hw_vec_normsq` | 2 | FAIL |
| `pq_hw_ivf_assign` | 2 | FAIL |

`pq_hw_lut_lookup` passes precisely because it makes no calls.

#### What already works

The previous commit fixed two issues, both confirmed here:

- branch targets now carry an `'h` prefix (`pc <= 'h3A;`)
- `--axi --opt` converts every entry point, including those with conditional
  branches

The AXI column in the table above reflects that. Only the symbol-target defect
remains.
