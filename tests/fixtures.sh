#!/usr/bin/env bash
# Original-asm fixtures for the MSP430 and ARM backends (ARCHTODO 8.2 / 8.3).
#
# tests/regress.sh builds its programs from C through the target's GCC, so it
# only ever reaches instructions that compiler happens to emit.  These
# fixtures are hand-written .s files assembled with the target's own
# assembler: odd-address byte accesses, 16-bit wrap, the @SP+ byte step, every
# accepted ARM predicate and the NZCV boundaries behind them.
#
# Usage: bash tests/fixtures.sh [msp430|arm|all]
#
# Expected RAM words are written in the .s file itself as comment lines:
#     ; EXPECT 0x1000 0xbeef      (MSP430)   @ EXPECT 0x1000 0xbeefffff (ARM)
# and compared with the simulated RAM once the machine idles.
set -euo pipefail

ROOT=$(cd "$(dirname "$0")/.." && pwd)
BUILD=${BUILD_DIR:-"$ROOT/.c2hdl-fixtures"}
TIMEOUT=${TIMEOUT:-300}
HOSTCC=${HOSTCC:-cc}
IVERILOG=${IVERILOG:-iverilog}
VVP=${VVP:-vvp}
VARIANT_FILTER=${VARIANT_FILTER:-"base opt opt1"}
SELECT=${1:-all}

need() { command -v "$1" >/dev/null 2>&1 || { echo "missing dependency: $1" >&2; exit 2; }; }
for tool in "$HOSTCC" "$IVERILOG" "$VVP" python3; do need "$tool"; done
mkdir -p "$BUILD"

C2HDL="$BUILD/c2hdl"
"$HOSTCC" -std=c99 -O2 -Wall -Wextra -Werror -o "$C2HDL" "$ROOT/c2hdl.c"

target_setup() {
  local name=$1
  TARGET_ID=$name
  case $name in
  msp430)
    TARGET_AS=${MSP430_PREFIX:-msp430-elf}-as
    TARGET_LD=${MSP430_PREFIX:-msp430-elf}-ld
    TARGET_OBJDUMP=${MSP430_PREFIX:-msp430-elf}-objdump
    TARGET_LDSCRIPT=$ROOT/tests/fixtures/msp430.ld
    TARGET_C2HDL_TYPE=msp430
    TARGET_WORD_BYTES=2
    TARGET_ENDIAN=little
    ;;
  arm)
    TARGET_AS=${ARM_PREFIX:-arm-none-eabi}-as
    TARGET_LD=${ARM_PREFIX:-arm-none-eabi}-ld
    TARGET_OBJDUMP=${ARM_PREFIX:-arm-none-eabi}-objdump
    TARGET_LDSCRIPT=$ROOT/tests/fixtures/arm.ld
    TARGET_C2HDL_TYPE=arm
    TARGET_WORD_BYTES=4
    TARGET_ENDIAN=little
    ;;
  *) echo "unknown target: $name" >&2; return 1 ;;
  esac
}

# check_expect <final.memh> <fixture.s> <word bytes> <endian>
check_expect() {
  python3 - "$@" <<'PY'
import sys
memh, src, word_bytes, endian = sys.argv[1:]
word_bytes = int(word_bytes)
words = []
for line in open(memh):
    line = line.split("//")[0].strip()
    if not line:
        continue
    words.append(int(line, 16))
image = bytearray()
for value in words:
    for b in range(word_bytes):
        shift = 8 * b if endian == "little" else 8 * (word_bytes - 1 - b)
        image.append((value >> shift) & 0xFF)
base = 0x1000
bad = 0
count = 0
for line in open(src):
    if "EXPECT" not in line:
        continue
    text = line.split("EXPECT", 1)[1]
    fields = [f.strip().rstrip(",") for f in text.replace(",", " ").split()]
    if len(fields) < 2:
        continue
    addr = int(fields[0], 16)
    want = int(fields[1], 16)
    index = addr - base
    got = int.from_bytes(image[index:index + word_bytes],
                         "little" if endian == "little" else "big")
    count += 1
    if got != want:
        print("EXPECT %08x: got %08x expected %08x" % (addr, got, want))
        bad += 1
if bad:
    raise SystemExit(1)
print("expect ok (%d words)" % count)
PY
}

run_variant() {
  local dir=$1 name=$2 src=$3
  shift 3
  mkdir -p "$dir"
  if ! "$C2HDL" "$@" -g --mem-base 0x1000 -s "$work/gc.s" \
      -t "$TARGET_C2HDL_TYPE" -o "$dir/gc.v" -top fx -tb "$dir/tb.sv" \
      -entry 0 > "$dir/convert.log" 2>&1; then
    if grep -Eq "is not implemented for target|unsupported target" "$dir/convert.log"; then
      return 2
    fi
    echo "FAIL $TARGET_FIXTURE $name: converter failed" >&2
    tail -10 "$dir/convert.log" >&2
    return 1
  fi
  if grep -Eq "warning: [0-9]+ instructions were emitted as NOP" "$dir/convert.log"; then
    echo "FAIL $TARGET_FIXTURE $name: unmapped instruction(s)" >&2
    cat "$dir/convert.log" >&2
    return 1
  fi
  local defs=()
  if [[ $name == *_rnd ]]; then defs=(-DRANDOM_READY); fi
  (cd "$dir" && "$IVERILOG" -g2012 "${defs[@]}" -s fx_tb -o sim.vvp tb.sv >/dev/null 2>&1 &&
    timeout "${TIMEOUT}s" "$VVP" sim.vvp) > "$dir/sim.log" 2>&1 || true
  if ! grep -q "^PASS:" "$dir/sim.log"; then
    echo "FAIL $TARGET_FIXTURE $name: simulation failed" >&2
    tail -20 "$dir/sim.log" >&2
    return 1
  fi
  if ! check_expect "$dir/final.memh" "$src" "$TARGET_WORD_BYTES" "$TARGET_ENDIAN" \
      > "$dir/expect.log" 2>&1; then
    echo "FAIL $TARGET_FIXTURE $name: $(cat "$dir/expect.log")" >&2
    return 1
  fi
  return 0
}

run_fixture() {
  local src=$1
  local name
  name=$(basename "$src" .s)
  TARGET_FIXTURE="$TARGET_ID/$name"
  work="$BUILD/$TARGET_ID/$name"
  rm -rf "$work"
  mkdir -p "$work"
  "$TARGET_AS" -o "$work/gc.o" "$src"
  # Branch targets and absolute operands are relocations at assembly time;
  # link so objdump can print `;abs 0x...` comments the converter needs.
  "$TARGET_LD" -T "$TARGET_LDSCRIPT" -e _start -o "$work/gc.elf" "$work/gc.o"
  "$TARGET_OBJDUMP" -d --no-show-raw-insn "$work/gc.elf" \
    | sed -E 's/([0-9a-f]+) </ 0x\1 </g' > "$work/gc.s"
  local reported=""
  local variant
  for variant in $VARIANT_FILTER; do
    local flags=()
    case $variant in
      base) flags=(--no-opt) ;;
      opt)  flags=(--opt) ;;
      opt1) flags=(--opt1) ;;
    esac
    for suffix in "" _rnd; do
      if [[ $suffix == _rnd && $variant != base ]]; then continue; fi
      local run_name="$variant$suffix"
      local rc=0
      run_variant "$work/$run_name" "$run_name" "$src" "${flags[@]}" || rc=$?
      if [[ $rc == 2 ]]; then
        # The target rejects the variant (an unimplemented feature): skip it
        # like regress.sh does.
        rm -rf "$work/$run_name"
        reported+="$run_name unsupported | "
        continue
      fi
      if [[ $rc != 0 ]]; then
        exit 1
      fi
      reported+="$run_name ok | "
    done
  done
  echo "PASS $TARGET_FIXTURE: $reported"
}

case $SELECT in
  all) for t in msp430 arm; do
         target_setup "$t"
         need "$TARGET_AS"; need "$TARGET_LD"; need "$TARGET_OBJDUMP"
         for f in "$ROOT/tests/fixtures/$t"/*.s; do run_fixture "$f"; done
       done ;;
  msp430|arm)
    target_setup "$SELECT"
    need "$TARGET_AS"; need "$TARGET_LD"; need "$TARGET_OBJDUMP"
    for f in "$ROOT/tests/fixtures/$SELECT"/*.s; do run_fixture "$f"; done ;;
  *) echo "usage: bash tests/fixtures.sh [msp430|arm|all]" >&2; exit 2 ;;
esac
echo "ALL $SELECT FIXTURES PASSED"
