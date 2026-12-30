#!/usr/bin/env bash
# C-only quicksort regression: compile once, then compare --no-opt and --opt.
set -euo pipefail

ROOT=$(cd "$(dirname "$0")" && pwd)
BUILD=${BUILD_DIR:-"$ROOT/.c2hdl-quicksort-test"}
WORK="$BUILD/work"
TIMEOUT=${TIMEOUT:-120}
HOSTCC=${HOSTCC:-cc}
IVERILOG=${IVERILOG:-iverilog}
VVP=${VVP:-vvp}

if command -v riscv32-linux-gnu-gcc >/dev/null 2>&1; then
  PREFIX=${RISCV_PREFIX:-riscv32-linux-gnu}
else
  PREFIX=${RISCV_PREFIX:-riscv64-linux-gnu}
fi
CC=${CC:-"${PREFIX}-gcc"}
OBJDUMP=${OBJDUMP:-"${PREFIX}-objdump"}
OBJCOPY=${OBJCOPY:-"${PREFIX}-objcopy"}
READELF=${READELF:-"${PREFIX}-readelf"}

for tool in "$HOSTCC" "$CC" "$OBJDUMP" "$OBJCOPY" "$READELF" "$IVERILOG" "$VVP" \
  hexdump python3; do
  command -v "$tool" >/dev/null 2>&1 || {
    echo "missing regression dependency: $tool" >&2
    exit 2
  }
done

rm -rf "$WORK"
mkdir -p "$WORK/base" "$WORK/opt" "$WORK/opt1"
C2HDL="$BUILD/c2hdl"
"$HOSTCC" -std=c99 -O2 -Wall -Wextra -Werror \
  -o "$C2HDL" "$ROOT/c2hdl.c"

# Keep this profile in sync with c2hdl.sh -ilp.  Both HDL variants below are
# generated from this one disassembly, so GCC differences cannot hide an ILP bug.
OPT_FLAGS=(
  -O2
  -fschedule-insns
  -fschedule-insns2
  -frename-registers
  -finline-small-functions
  -finline-functions
  -fipa-cp
  -fomit-frame-pointer
  -funroll-loops
  -floop-unroll-and-jam
  -fivopts
  -fstrict-aliasing
)

"$CC" \
  -I "$ROOT/include" \
  -march=rv32e -mabi=ilp32e -g "${OPT_FLAGS[@]}" \
  -ffreestanding -fno-stack-protector -fno-common -nostdlib -static \
  -ffunction-sections -fdata-sections -fno-tree-vectorize \
  -Wl,--gc-sections -Wl,--no-relax -T "$ROOT/mem.ld" \
  -Wl,-u,push_a -Wl,-u,quicksort -Wl,-u,pop_a \
  "$ROOT/example/quicksort.c" -o "$WORK/quicksort.o"

"$OBJDUMP" -S "$WORK/quicksort.o" \
  | sed -E 's/([0-9a-f]+) </ 0x\1 </g' \
  | sed -E 's/jal\s+(0x[0-9a-f]+)/jal\tra,\1/g' \
  > "$WORK/quicksort.o.s"
"$OBJCOPY" -O binary "$WORK/quicksort.o" "$WORK/quicksort.o.bin"
MEM_BASE_HEX=$("$OBJDUMP" -t "$WORK/quicksort.o" \
  | awk '$NF == "__c2hdl_mem_base" { print $1; exit }')
if [[ ! "$MEM_BASE_HEX" =~ ^[0-9a-fA-F]+$ ]]; then
  echo "quicksort link did not export __c2hdl_mem_base" >&2
  exit 1
fi
MEM_BASE=$((16#$MEM_BASE_HEX))
MEM_BASE_HEX=$(printf '%x' "$MEM_BASE")
hexdump -s "$MEM_BASE" -v -e '/4 "%08x\n"' "$WORK/quicksort.o.bin" \
  > "$WORK/quicksort.o_32.memh"
LC_ALL=C "$READELF" --debug-dump=info,loc "$WORK/quicksort.o" > "$WORK/quicksort.debug"

"$C2HDL" --no-opt --mem-base "0x$MEM_BASE_HEX" -g -s "$WORK/quicksort.o.s" -t rv32e \
  -o "$WORK/base/quicksort.o.v" -top quicksort \
  -tb "$WORK/base/c_model_tb.sv" --debug-info "$WORK/quicksort.debug"
"$C2HDL" --opt --mem-base "0x$MEM_BASE_HEX" -g -s "$WORK/quicksort.o.s" -t rv32e \
  -o "$WORK/opt/quicksort.o.v" -top quicksort \
  -tb "$WORK/opt/c_model_tb.sv" --debug-info "$WORK/quicksort.debug"
"$C2HDL" --opt1 --mem-base "0x$MEM_BASE_HEX" -g -s "$WORK/quicksort.o.s" -t rv32e \
  -o "$WORK/opt1/quicksort.o.v" -top quicksort \
  -tb "$WORK/opt1/c_model_tb.sv" --debug-info "$WORK/quicksort.debug" \
  2> "$WORK/opt1/convert.log"
cat "$WORK/opt1/convert.log"
grep -Eq -- '--opt1 forwarded [1-9][0-9]* register reads, eliminated [1-9][0-9]* dead writes' \
  "$WORK/opt1/convert.log" || {
  echo "FAIL quicksort C opt1: no forwarding/dead-write optimization occurred" >&2
  exit 1
}
cp "$WORK/quicksort.o_32.memh" "$WORK/base/"
cp "$WORK/quicksort.o_32.memh" "$WORK/opt/"
cp "$WORK/quicksort.o_32.memh" "$WORK/opt1/"

symbol_address() {
  local symbol=$1
  awk -v symbol="$symbol" '
    $0 ~ ("^[[:space:]]*0x[0-9a-fA-F]+ <" symbol ">:") {
      sub(/^0x/, "", $1); print $1; exit
    }' "$WORK/quicksort.o.s"
}

push_pc=$(symbol_address push_a)
sort_pc=$(symbol_address quicksort)
pop_pc=$(symbol_address pop_a)
for address in "$push_pc" "$sort_pc" "$pop_pc"; do
  [[ -n $address ]] || { echo "missing quicksort entry symbol" >&2; exit 1; }
done
max_pc=$(sed -n "s/.*pc0 > 'h\([0-9A-Fa-f]*\).*/\1/p" \
  "$WORK/base/quicksort.o.v" | head -1)
[[ -n $max_pc ]] || { echo "cannot determine quicksort sentinel" >&2; exit 1; }
sentinel=$(printf '%X' $((16#$max_pc + 4)))

# The checked-in bench's literal addresses belong to its checked-in assembly.
# Recompilation can move every entry, so patch them from the new symbol table.
# A deterministic, nonconstant 75-element input makes the two vvp runs directly
# comparable and avoids the all-zero sequence produced by some urandom_range
# implementations when the upper bound is 32'hffffffff.
python3 - "$ROOT/example/quicksort.o_tb.sv" "$WORK/quicksort.o_tb.sv" \
  "$ROOT" "$sentinel" "$push_pc" "$sort_pc" "$pop_pc" <<'PY'
import re
import sys

source, destination, root, sentinel = sys.argv[1:5]
entries = sys.argv[5:8]
text = open(source).read()
text = text.replace('"../rtl/', '"' + root.rstrip('/') + '/rtl/')
positions = list(re.finditer(r"\bpc0\s*=\s*[^;]+;", text))
if len(positions) != len(entries):
    raise SystemExit("pc0 assignment/entry count mismatch")
offset = 0
for match, address in zip(positions, entries):
    replacement = "pc0 = 'h%s;" % address
    start, end = match.span()
    text = text[:start + offset] + replacement + text[end + offset:]
    offset += len(replacement) - (end - start)
text = re.sub(r"\bra0\s*=\s*[^;]+;", "ra0 = 'h%s;" % sentinel, text)
text, replacements = re.subn(
    r"\$signed\(\$urandom_range\(00,'hffffffff\)\)",
    "32'h9e3779b9 * (k + 1)", text)
if replacements != 1:
    raise SystemExit("quicksort input expression was not found")
counter = """
integer c2hdl_cycles = 0;
always @(posedge clk)
  if (rstb && setb && !idle)
    c2hdl_cycles = c2hdl_cycles + 1;
"""
text = text.replace("initial begin", counter + "\ninitial begin", 1)
finish = """  $display("C2HDL_FINAL pc=%h idle=%b", dut.pc, idle);
  $display("C2HDL_CYCLES=%0d", c2hdl_cycles);
  $writememh("final.memh", u_ram.mem);
  $finish;"""
text = text.replace("  $finish;", finish, 1)
watchdog = """
initial begin
  #20000000;
  $display("C2HDL_TIMEOUT pc=%h idle=%b", dut.pc, idle);
  $fatal(1);
end
"""
text = text.replace("\nendmodule", watchdog + "\nendmodule", 1)
open(destination, "w").write(text)
PY

for mode in base opt opt1; do
  cp "$WORK/quicksort.o_tb.sv" "$WORK/$mode/"
  echo "=== quicksort: simulate $mode"
  (cd "$WORK/$mode" && "$IVERILOG" -g2012 -s quicksort_tb \
    -o sim.vvp quicksort.o_tb.sv && timeout "${TIMEOUT}s" "$VVP" sim.vvp) \
    > "$WORK/$mode.log" 2>&1
done

sed -E 's/\$finish called at [0-9]+ \(1ps\)/$finish called/' \
  "$WORK/base.log" | grep -a -v 'C2HDL_CYCLES=' > "$WORK/base.semantic.log"
sed -E 's/\$finish called at [0-9]+ \(1ps\)/$finish called/' \
  "$WORK/opt.log" | grep -a -v 'C2HDL_CYCLES=' > "$WORK/opt.semantic.log"
sed -E 's/\$finish called at [0-9]+ \(1ps\)/$finish called/' \
  "$WORK/opt1.log" | grep -a -v 'C2HDL_CYCLES=' > "$WORK/opt1.semantic.log"
diff -u "$WORK/base.semantic.log" "$WORK/opt.semantic.log"
diff -u "$WORK/base.semantic.log" "$WORK/opt1.semantic.log"
diff -u "$WORK/base/final.memh" "$WORK/opt/final.memh"
diff -u "$WORK/base/final.memh" "$WORK/opt1/final.memh"

python3 - "$WORK/base/final.memh" <<'PY'
import sys

values = []
for line in open(sys.argv[1]):
    line = line.split("//", 1)[0].strip()
    if not line or line.startswith("@"):
        continue
    values.append(None if "x" in line.lower() else int(line, 16))
if len(values) != 1024:
    raise SystemExit("unexpected RAM dump size: %d" % len(values))
# The testbench RAM subtracts 0x1000; f.A is at architectural address 0x1200.
data = values[(0x1200 - 0x1000) // 4:][:75]
if any(value is None for value in data):
    raise SystemExit("sorted array contains uninitialized words")
if len(set(data)) != 75:
    raise SystemExit("test input lost its 75 distinct values")
signed = [value - (1 << 32) if value & (1 << 31) else value for value in data]
if any(signed[index] > signed[index + 1] for index in range(74)):
    raise SystemExit("quicksort output is not sorted as signed 32-bit data")
print("quicksort sorted-array check: PASS (75 distinct signed values)")
PY

# The parser must also accept an already-localized readelf artifact.  Preserve
# the numeric records and untranslated "views at" text observed in binutils,
# but translate both markers that previously controlled list tracking.
python3 - "$WORK/quicksort.debug" "$WORK/quicksort.localized.debug" <<'PY'
import sys
text = open(sys.argv[1], encoding="utf-8").read()
text = text.replace("(base address)", "(基地址)")
text = text.replace("<End of list>", "<列表结束>")
open(sys.argv[2], "w", encoding="utf-8").write(text)
PY
"$C2HDL" --opt --mem-base "0x$MEM_BASE_HEX" -g -s "$WORK/quicksort.o.s" -t rv32e \
  -o "$WORK/opt/quicksort.o.v" -top quicksort \
  -tb "$WORK/opt/localized_tb.sv" --debug-info "$WORK/quicksort.localized.debug"
cmp "$WORK/opt/c_model_tb.sv" "$WORK/opt/localized_tb.sv"
echo "PASS quicksort C probes: localized readelf markers"

# Also run the generated testbenches themselves.  Their DWARF probes and
# sequential reference model check every committed register, valid C-variable
# location, PC transition, and final memory word during the same full sort.
python3 - "$WORK" "$sort_pc" <<'PY'
from pathlib import Path
import re
import sys

work = Path(sys.argv[1])
sort_pc = sys.argv[2]
for mode in ("base", "opt", "opt1"):
    path = work / mode / "c_model_tb.sv"
    text = path.read_text()
    if "C behavior memory mismatch" not in text:
        raise SystemExit("generated testbench has no C-variable behavior checks")
    # A parameter-only probe set is not enough: optimized locals normally use
    # location lists, and regressions in that parser must fail this test.
    for variable in ("q", "r", "p"):
        probe = "c_probe_quicksort_" + variable
        if ("reg [31:0] " + probe + ";") not in text:
            raise SystemExit("missing location-list C probe: " + probe)
    text = re.sub(r"localparam \[PC_BITS-1:0\] PC0 = 'h[0-9A-Fa-f]+;",
                  "localparam [PC_BITS-1:0] PC0 = 'h%s;" % sort_pc, text)
    init = """  mem[0] = 32'h1200; mem[2] = 75; mem[6] = 32'h1100;
  for (init_index = 0; init_index < 75; init_index = init_index + 1)
    mem[128 + init_index] = 32'h9e3779b9 * (init_index + 1);
"""
    text = text.replace("  pc0 = PC0;", init + "  pc0 = PC0;")
    path.write_text(text)
PY
for mode in base opt opt1; do
  echo "=== quicksort: C probe/reference assertions $mode"
  (cd "$WORK/$mode" && "$IVERILOG" -g2012 -s quicksort_tb \
    -o c_model_sim.vvp c_model_tb.sv && \
    timeout "${TIMEOUT}s" "$VVP" c_model_sim.vvp) \
    > "$WORK/$mode.c_model.log" 2>&1
done
echo "PASS quicksort C probes: PC, registers, variables, and final RAM match"

base_cycles=$(sed -n 's/.*C2HDL_CYCLES=//p' "$WORK/base.log" | tail -1)
opt_cycles=$(sed -n 's/.*C2HDL_CYCLES=//p' "$WORK/opt.log" | tail -1)
opt1_cycles=$(sed -n 's/.*C2HDL_CYCLES=//p' "$WORK/opt1.log" | tail -1)
printf 'PASS quicksort C ILP: cycles %s -> %s; output and final RAM match\n' \
  "$base_cycles" "$opt_cycles"
printf 'PASS quicksort C opt1: cycles %s -> %s; output and final RAM match\n' \
  "$base_cycles" "$opt1_cycles"
echo "Artifacts: $WORK"
