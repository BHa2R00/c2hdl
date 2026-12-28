#!/usr/bin/env bash
# DEPRECATED: regression for the backup Lisp flow; c2hdl.c is the current route.
# Regression: rebuild every example from C, then compare original and optimized
# HDL with the same testbench, initial state, memory image and random seed.
set -euo pipefail

ROOT=$(cd "$(dirname "$0")" && pwd)
BUILD=${BUILD_DIR:-"$ROOT/.mealyopt-test"}
SBCL=${SBCL:-sbcl}
IVERILOG=${IVERILOG:-iverilog}
VVP=${VVP:-vvp}
TIMEOUT=${TIMEOUT:-120}
mkdir -p "$BUILD"

if command -v riscv32-linux-gnu-gcc >/dev/null 2>&1; then
  PREFIX=${RISCV_PREFIX:-riscv32-linux-gnu}
else
  PREFIX=${RISCV_PREFIX:-riscv64-linux-gnu}
fi
CC=${CC:-"${PREFIX}-gcc"}
OBJDUMP=${OBJDUMP:-"${PREFIX}-objdump"}
OBJCOPY=${OBJCOPY:-"${PREFIX}-objcopy"}
for tool in "$SBCL" "$IVERILOG" "$VVP" "$CC" "$OBJDUMP" "$OBJCOPY" hexdump python3; do
  command -v "$tool" >/dev/null 2>&1 || {
    echo "missing regression dependency: $tool" >&2
    exit 2
  }
done

# c2hdl.sh currently names objcopy directly.  Provide the selected cross tool
# without changing the repository's default compiler configuration.
TOOL_DIR="$BUILD/tools"
mkdir -p "$TOOL_DIR"
ln -sf "$(command -v "$OBJCOPY")" "$TOOL_DIR/riscv32-linux-gnu-objcopy"
export PATH="$TOOL_DIR:$PATH"

# Entries are in testbench pc0-assignment order.  Several testbenches exercise
# more than one function, so all public entries are retained by the linker.
entries_for() {
  case "$1" in
    binarysearch) echo "binarysearch" ;;
    fibonacci)    echo "fibonacci" ;;
    helloworld)   echo "main" ;;
    insertsort)   echo "push_a insertsort pop_a" ;;
    levenshtein)  echo "levenshtein levenshtein" ;;
    prime)        echo "main" ;;
    quicksort)    echo "push_a quicksort pop_a" ;;
    tea)          echo "tinyenc tinydec" ;;
    *) return 1 ;;
  esac
}

make_testbench() {
  local source=$1 destination=$2 root=$3 sentinel=$4
  shift 4
  python3 - "$source" "$destination" "$root" "$sentinel" "$@" <<'PY'
import re
import sys

source, destination, root, sentinel = sys.argv[1:5]
entries = sys.argv[5:]
text = open(source).read()
text = text.replace('"../rtl/', '"' + root.rstrip('/') + '/rtl/')
if source.endswith("prime.o_tb.sv"):
    # The checked-in bench references but does not ship this unused peripheral.
    lfsr = """module lfsr(output reg [31:0] q, input rstb, input clk);
always @(negedge rstb or posedge clk)
  if (!rstb) q <= 32'h1; else q <= {q[30:0], q[31]^q[21]^q[1]^q[0]};
endmodule

"""
    text = text.replace("module prime_tb;", lfsr + "module prime_tb;", 1)

# Replace each pc0 assignment, not each hexadecimal literal: comments and ra0
# expressions on the same line must remain intact.
positions = list(re.finditer(r"\bpc0\s*=\s*[^;]+;", text))
if len(positions) != len(entries):
    raise SystemExit("pc0 assignment/entry count mismatch: %d != %d" %
                     (len(positions), len(entries)))
offset = 0
for match, address in zip(positions, entries):
    replacement = "pc0 = 'h%s;" % address
    start, end = match.span()
    text = text[:start + offset] + replacement + text[end + offset:]
    offset += len(replacement) - (end - start)
text = re.sub(r"\bra0\s*=\s*[^;]+;", "ra0 = 'h%s;" % sentinel, text)

# The two interactive examples have intentional while(1) mains, so their
# checked-in wait-for-return testbenches cannot terminate.  End both runs at
# the newline that completes the same input/output transaction instead.
if source.endswith(("helloworld.o_tb.sv", "prime.o_tb.sv")):
    text = text.replace(
        "wait(idle == 1); @(posedge clk); // ret main",
        "wait(stdout_data==10); wait(stdout_data==13); // transaction complete")

# Cumulative active cycles cover all calls in multi-entry testbenches.
counter = """
integer mealyopt_cycles = 0;
always @(posedge clk)
  if (rstb && setb && !idle)
    mealyopt_cycles = mealyopt_cycles + 1;
"""
text = text.replace("initial begin", counter + "\ninitial begin", 1)
finish = """  $display("MEALYOPT_FINAL pc=%h idle=%b", dut.pc, idle);
  $display("MEALYOPT_CYCLES=%0d", mealyopt_cycles);
  $writememh("final.memh", u_ram.mem);
  $finish;"""
text = text.replace("  $finish;", finish, 1)
open(destination, "w").write(text)
PY
}

symbol_address() {
  local dump=$1 symbol=$2
  awk -v symbol="$symbol" '
    $0 ~ ("^[[:space:]]*0x[0-9a-fA-F]+ <" symbol ">:") {
      sub(/^0x/, "", $1); print $1; exit
    }' "$dump"
}

run_one() {
  local name=$1
  local work="$BUILD/$name"
  local base="$work/base"
  local opt="$work/opt"
  rm -rf "$work"
  mkdir -p "$base" "$opt"

  local entries_string
  entries_string=$(entries_for "$name")
  local -a entries link_args addresses
  read -r -a entries <<< "$entries_string"
  declare -A seen=()
  for entry in "${entries[@]}"; do
    if [[ -z ${seen[$entry]+x} ]]; then
      link_args+=("-u" "$entry")
      seen[$entry]=1
    fi
  done

  echo "=== $name: compile C baseline"
  (
    cd "$ROOT"
    bash c2hdl.sh -cc "$CC" -objdump "$OBJDUMP" \
      -c "example/$name.c" -o "$base/$name.o" "${link_args[@]}"
  ) > "$work/compile.log" 2>&1

  local dump="$base/$name.o.s"
  for entry in "${entries[@]}"; do
    local address
    address=$(symbol_address "$dump" "$entry")
    [[ -n $address ]] || { echo "missing symbol $entry in $dump" >&2; return 1; }
    addresses+=("$address")
  done
  local max_pc sentinel
  max_pc=$(sed -n "s/.*pc0 > 'h\([0-9A-Fa-f]*\).*/\1/p" "$base/$name.o.v" | head -1)
  [[ -n $max_pc ]] || { echo "cannot determine max pc for $name" >&2; return 1; }
  sentinel=$(printf '%X' $((16#$max_pc + 4)))

  echo "=== $name: optimize ($(wc -l < "$base/$name.o.v") HDL lines)"
  "$SBCL" --script "$ROOT/mealyopt.lisp" \
    -i "$base/$name.o.v" -o "$opt/$name.o.v" > "$work/optimize.log" 2>&1
  cp "$base/$name.o_32.memh" "$opt/$name.o_32.memh"

  make_testbench "$ROOT/example/$name.o_tb.sv" "$base/$name.o_tb.sv" \
    "$ROOT" "$sentinel" "${addresses[@]}"
  cp "$base/$name.o_tb.sv" "$opt/$name.o_tb.sv"

  echo "=== $name: simulate baseline"
  (cd "$base" && "$IVERILOG" -g2012 -s "${name}_tb" \
      -o sim.vvp "$name.o_tb.sv" && timeout "${TIMEOUT}s" "$VVP" sim.vvp) \
    > "$work/base.log" 2>&1
  echo "=== $name: simulate optimized"
  (cd "$opt" && "$IVERILOG" -g2012 -s "${name}_tb" \
      -o sim.vvp "$name.o_tb.sv" && timeout "${TIMEOUT}s" "$VVP" sim.vvp) \
    > "$work/opt.log" 2>&1

  # Strip the simulation timestamp from the $finish line: the optimized build
  # legitimately runs in fewer cycles, so wall-clock time is expected to differ.
  # Everything else (register values, printed results, final pc) must match.
  sed -E 's/\$finish called at [0-9]+ \(1ps\)/$finish called/' \
      "$work/base.log" | grep -a -v 'MEALYOPT_CYCLES=' > "$work/base.semantic.log"
  sed -E 's/\$finish called at [0-9]+ \(1ps\)/$finish called/' \
      "$work/opt.log" | grep -a -v 'MEALYOPT_CYCLES=' > "$work/opt.semantic.log"
  diff -u "$work/base.semantic.log" "$work/opt.semantic.log"
  diff -u "$base/final.memh" "$opt/final.memh"

  local base_cycles opt_cycles reduction
  base_cycles=$(sed -n 's/.*MEALYOPT_CYCLES=//p' "$work/base.log" | tail -1)
  opt_cycles=$(sed -n 's/.*MEALYOPT_CYCLES=//p' "$work/opt.log" | tail -1)
  reduction=$(awk -v b="$base_cycles" -v o="$opt_cycles" \
    'BEGIN { if (b > 0) printf "%.1f", 100*(b-o)/b; else print "0.0" }')
  printf 'PASS %-14s cycles %7d -> %7d (%s%% fewer)\n' \
    "$name" "$base_cycles" "$opt_cycles" "$reduction"
}

if [[ $# -gt 0 ]]; then
  EXAMPLES=("$@")
else
  EXAMPLES=(binarysearch fibonacci helloworld insertsort levenshtein prime quicksort tea)
fi
for example in "${EXAMPLES[@]}"; do
  run_one "$example"
done
echo "All mealyopt C/HDL regressions passed. Artifacts: $BUILD"
