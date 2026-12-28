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

## Known issues observed while hardening an IVF-PQ kernel

These were found while converting the inference kernels of a pure-C89 IVF-PQ
vector-search implementation (`example/pqivf.c`) into Mealy FSMs. Each item was
reproduced on `rv32e` / `ilp32e` with `-Os`.

### 1. Branch targets are emitted without a radix prefix

Conditional branches emit a bare hexadecimal literal as the program counter
value:

```verilog
'h00000058 : begin if($signed(a1) != $signed(a4)) pc <= 2c; end
```

`2c` is not a valid Verilog literal — it needs an `'h` prefix (or a sized form
such as `8'h2C`). Icarus Verilog rejects it during elaboration:

```
./fn.v:100: syntax error
./fn.v:100: error: Malformed statement
```

This is **not** specific to `--axi`: the same statement appears in plain
`--no-opt` output, so it blocks iverilog simulation for any function whose
branches are not statically resolvable.

Affected example: `example/pqivf.c`. Five of the six exported entry points
emit such statements (`pq_hw_vec_l2sq`, `pq_hw_vec_normsq`, `pq_hw_ivf_assign`,
`pq_hw_build_lut`, `pq_hw_encode_residual`); only `pq_hw_lut_lookup` is free of
conditional branches and therefore converts cleanly.

### 2. `--axi --opt` rejects conditional branches

Combining the AXI4-Lite master with the superstate optimizer aborts on functions
that contain conditional branches:

```
c2hdl: internal error: unsupported dynamic control instruction
```

`--axi --no-opt` handles the same input correctly, so the failure is specific to
the superstate path rather than to the AXI adapter. Reproduced with
`example/pqivf.c` and with `example/binarysearch.c`.

### 3. `static` kernels are dropped before disassembly

`-Wl,--gc-sections` removes `static` functions that no global symbol references,
so `objdump` output is empty and FSM conversion has nothing to work from. This
is expected linker behaviour, but it is easy to hit: `example/pqivf.c` keeps its
inference kernels `static`, so it ships a set of thin global wrappers
(`pq_hw_*`) purely to provide `-u` entry points, matching the convention used by
the other examples (`binarysearch`, `push_a`).

### Workaround used for the measurements

Issue 1 and issue 2 were worked around by measuring state counts statically
(from the generated Verilog `case` labels) rather than end-to-end through
simulation. Only `pq_hw_lut_lookup`, which has no conditional branch, completed
a full `--axi --opt` build plus iverilog simulation.

`test-mealyopt.sh` was also adjusted to strip the `$finish called at <time>`
timestamp before diffing baseline against optimised logs. The optimised build
legitimately finishes in fewer cycles, so wall-clock time is expected to differ;
treating it as a semantic difference produced a false failure.

### Regression table (measured against `example/pqivf.c`)

Re-verified after the example was committed. Numbers come from the committed
source rather than a hand-extracted translation unit, so the compiler is free to
optimise across functions.

| entry point | asm | states `--no-opt` | states `--opt` | `--axi --opt` | `--axi --no-opt` | iverilog |
|---|---|---|---|---|---|---|
| `pq_hw_lut_lookup` | 32 | 24 | 11 | ok | ok | **PASS** |
| `pq_hw_build_lut` | 138 | 68 | 10 | issue 2 | ok | issue 1 |
| `pq_hw_encode_residual` | 133 | 64 | 10 | issue 2 | ok | issue 1 |
| `pq_hw_vec_l2sq` | 82 | 44 | 10 | issue 2 | ok | issue 1 |
| `pq_hw_vec_normsq` | 79 | 42 | 10 | issue 2 | ok | issue 1 |
| `pq_hw_ivf_assign` | 104 | 60 | 10 | issue 2 | ok | issue 1 |

Notes on reading this table:

- `--axi --opt` fails for every function containing a conditional branch
  (issue 2); it succeeds only for `pq_hw_lut_lookup`.
- The `--opt` column is the dense superstate count and is the useful figure for
  hardening: it is roughly a 4x to 7x reduction over `--no-opt`.
- The iverilog column reflects issue 1. It is reported separately from the AXI
  result because the two defects are independent.
