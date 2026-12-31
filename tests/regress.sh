#!/usr/bin/env bash
# Cross-target example regression for the current ISO C99 route (c2hdl.c).
#
# Every example is run through a deterministic driver in tests/drivers/ that
# includes the unmodified example source, calls it with fixed inputs, and
# leaves the results in hw_out[].  The same driver is compiled for the host to
# produce the expected values, so no per-target copy of the C exists.
#
# Usage:
#   bash tests/regress.sh rv32e|rv32i|rv32im|arm|msp430|m68k|all
#
# Environment:
#   BUILD_DIR   artifact directory (default .c2hdl-regress)
#   TIMEOUT     per-simulation wall clock limit in seconds (default 300)
#   EXAMPLES    space separated subset of driver names (default: all)
#   VARIANTS    space separated subset of base opt opt1 (default: all three)
#   AXI=0       skip the AXI4-Lite variants (default: run them)
#   RANDOM_READY=0  skip the random-ready variants (default: run them)
#   RND=0       same as RANDOM_READY=0
#
# The switch is not called RANDOM: that is a bash builtin, so env RANDOM=0 is
# silently ignored and the random-ready variants would never be skipped (or,
# worse, never run when RANDOM_READY is compared against 1).
set -euo pipefail

ROOT=$(cd "$(dirname "$0")/.." && pwd)
BUILD=${BUILD_DIR:-"$ROOT/.c2hdl-regress"}
mkdir -p "$BUILD"
BUILD=$(cd "$BUILD" && pwd)
TIMEOUT=${TIMEOUT:-300}
HOSTCC=${HOSTCC:-cc}
IVERILOG=${IVERILOG:-iverilog}
VVP=${VVP:-vvp}
AXI=${AXI:-1}
RANDOM_READY=${RANDOM_READY:-${RND:-1}}
EXAMPLES=${EXAMPLES:-"binarysearch fibonacci insertsort jal_symbol levenshtein prime quicksort tea"}
VARIANTS=${VARIANTS:-"base opt opt1"}

SELECT=${1:-all}

need() { command -v "$1" >/dev/null 2>&1 || { echo "missing dependency: $1" >&2; exit 2; }; }
for tool in "$HOSTCC" "$IVERILOG" "$VVP" python3 awk; do need "$tool"; done

C2HDL="$BUILD/c2hdl"
"$HOSTCC" -std=c99 -O2 -Wall -Wextra -Werror -o "$C2HDL" "$ROOT/c2hdl.c"

target_setup() {
  local name=$1
  TARGET_ID=$name
  TARGET_C2HDL_TYPE=$name
  TARGET_WORD_BYTES=4
  TARGET_ENDIAN=little
  TARGET_LINK=()
  TARGET_OBJCOPY_FLAGS=()
  case $name in
  rv32e|rv32i|rv32im)
    TARGET_CC=${RISCV_PREFIX:-riscv32-unknown-elf}-gcc
    TARGET_OBJDUMP=${RISCV_PREFIX:-riscv32-unknown-elf}-objdump
    TARGET_OBJCOPY=${RISCV_PREFIX:-riscv32-unknown-elf}-objcopy
    TARGET_LD=$ROOT/mem.ld
    TARGET_LINK=(-Wl,--no-relax)
    if [[ $name == rv32e ]]; then
      TARGET_FLAGS=(-march=rv32e -mabi=ilp32e)
    else
      TARGET_FLAGS=(-march=$name -mabi=ilp32)
    fi
    ;;
  arm)
    TARGET_CC=${ARM_PREFIX:-arm-none-eabi}-gcc
    TARGET_OBJDUMP=${ARM_PREFIX:-arm-none-eabi}-objdump
    TARGET_OBJCOPY=${ARM_PREFIX:-arm-none-eabi}-objcopy
    TARGET_LD=$ROOT/arm.ld
    TARGET_FLAGS=(-march=armv4t -marm -mfloat-abi=soft -fno-pic -fno-pie)
    ;;
  msp430)
    TARGET_CC=${MSP430_PREFIX:-msp430-elf}-gcc
    TARGET_OBJDUMP=${MSP430_PREFIX:-msp430-elf}-objdump
    TARGET_OBJCOPY=${MSP430_PREFIX:-msp430-elf}-objcopy
    TARGET_LD=$ROOT/msp430.ld
    TARGET_FLAGS=(-mcpu=msp430 -mhwmult=none)
    TARGET_OBJCOPY_FLAGS=(-X)
    TARGET_WORD_BYTES=2
    ;;
  m68k)
    TARGET_CC=${M68K_PREFIX:-m68k-unknown-elf}-gcc
    TARGET_OBJDUMP=${M68K_PREFIX:-m68k-unknown-elf}-objdump
    TARGET_OBJCOPY=${M68K_PREFIX:-m68k-unknown-elf}-objcopy
    TARGET_LD=$ROOT/m68k.ld
    TARGET_FLAGS=(-march=68020 -mcpu=68020 -msoft-float -fno-pic -fno-pie)
    TARGET_ENDIAN=big
    ;;
  *) return 1 ;;
  esac
  TARGET_EXTRA_SRCS=()
  local libg
  libg=$("$TARGET_CC" "${TARGET_FLAGS[@]}" -print-libgcc-file-name)
  TARGET_LIBS=("$libg")
  if [[ $name == rv32e ]]; then
    # riscv32-unknown-elf ships no rv32e multilib, so its libgcc is an rv32i
    # build and the linker refuses to merge the two ISA strings.  Probe that
    # instead of guessing from the toolchain's directory layout: try to link a
    # division through libgcc, and fall back to the in-tree helpers when the
    # link is rejected.  rv32e has no M extension either, so the helpers are
    # needed regardless of what libgcc would have provided.
    local probe="$BUILD/.libgcc_probe.c"
    printf 'volatile int d = 3; int f(int a) { return a / d; }\n' > "$probe"
    if ! "$TARGET_CC" "${TARGET_FLAGS[@]}" -nostdlib -static -Wl,-e,f "$probe" "$libg" -o "$BUILD/.libgcc_probe" >/dev/null 2>&1; then
      TARGET_LIBS=()
      TARGET_EXTRA_SRCS=("$ROOT/tests/drivers/support_softdiv.c")
    fi
    rm -f "$probe" "$BUILD/.libgcc_probe"
  fi
  if [[ $name == msp430 ]]; then
    TARGET_LIBS=("$(dirname "$libg")/libmul_none.a" "$libg")
  fi
}

symbol_address() {
  "$TARGET_OBJDUMP" -t "$1" | awk -v s="$2" '$NF == s { print $1; exit }'
}

# write_memh <bin> <offset> <word bytes> <endian> <out>  -- one word per line
write_memh() {
  python3 - "$@" <<'PY'
import sys
binary, offset, word_bytes, endian, out = sys.argv[1:]
offset, word_bytes = int(offset, 0), int(word_bytes)
data = open(binary, "rb").read()[offset:]
lines = []
for i in range(0, len(data) - (len(data) % word_bytes), word_bytes):
    chunk = data[i:i + word_bytes]
    if endian == "little":
        value = int.from_bytes(chunk, "little")
    else:
        value = int.from_bytes(chunk, "big")
    lines.append("%0*x" % (word_bytes * 2, value))
open(out, "w").write("\n".join(lines) + "\n")
PY
}

# check_output <final.memh> <golden.txt> <mem base> <hw_out addr> <word bytes> <endian>
# Rebuilds the byte-addressed RAM image from the simulator dump, reads `count`
# 32-bit results stored at hw_out with the target's endianness, and compares
# them with the host build of the same driver.
check_output() {
  python3 - "$@" <<'PY'
import sys
memh, golden, mem_base, out_addr, word_bytes, endian = sys.argv[1:]
mem_base, out_addr = int(mem_base, 16), int(out_addr, 16)
word_bytes = int(word_bytes)
words = []
index = 0
for line in open(memh):
    line = line.split("//")[0].strip()
    if not line:
        continue
    if line.startswith("@"):
        index = int(line[1:], 16)
        continue
    while len(words) <= index:
        words.append(0)
    words[index] = int(line, 16)
    index += 1
image = bytearray()
for value in words:
    for b in range(word_bytes):
        shift = 8 * b if endian == "little" else 8 * (word_bytes - 1 - b)
        image.append((value >> shift) & 0xFF)
expected = [int(x, 16) for x in open(golden).read().split()]
offset = out_addr - mem_base
got = []
for i in range(len(expected)):
    base = offset + 4 * i
    chunk = image[base:base + 4]
    if len(chunk) != 4:
        raise SystemExit("dump too short for hw_out[%d]" % i)
    got.append(int.from_bytes(chunk, "little" if endian == "little" else "big"))
bad = [(i, g, e) for i, (g, e) in enumerate(zip(got, expected)) if g != e]
if bad:
    for i, g, e in bad:
        print("mismatch hw_out[%d]: got %08x expected %08x" % (i, g, e))
    raise SystemExit(1)
print("golden ok (%d values)" % len(expected))
PY
}

# run_variant <work> <name> <convert flags...>
# Returns 0 on PASS, 2 on a declared unsupported feature, 1 on failure.
run_variant() {
  local dir=$1 name=$2
  shift 2
  mkdir -p "$dir"
  if ! "$C2HDL" "$@" --mem-base "0x$MEM_BASE_HEX" --init-mem "$work/gc.memh" \
      -g -s "$work/gc.o.s" -t "$TARGET_C2HDL_TYPE" -o "$dir/gc.v" \
      -top gcdut -tb "$dir/tb.sv" -entry "0x$ENTRY_HEX" \
      > "$dir/convert.log" 2>&1; then
    if grep -Eq "is not implemented for target|unsupported target" "$dir/convert.log"; then
      return 2
    fi
    echo "FAIL $TARGET_EXAMPLE $name: converter failed" >&2
    tail -10 "$dir/convert.log" >&2
    return 1
  fi
  if grep -Eq "warning: [0-9]+ instructions were emitted as NOP" "$dir/convert.log"; then
    echo "FAIL $TARGET_EXAMPLE $name: unmapped instruction(s)" >&2
    cat "$dir/convert.log" >&2
    return 1
  fi
  local defs=()
  if [[ $name == *_rnd ]]; then defs=(-DRANDOM_READY); fi
  (cd "$dir" && "$IVERILOG" -g2012 "${defs[@]}" -s gcdut_tb -o sim.vvp tb.sv >/dev/null 2>&1 &&
    timeout "${TIMEOUT}s" "$VVP" sim.vvp) > "$dir/sim.log" 2>&1 || true
  if ! grep -q "^PASS:" "$dir/sim.log"; then
    echo "FAIL $TARGET_EXAMPLE $name: simulation failed" >&2
    tail -20 "$dir/sim.log" >&2
    return 1
  fi
  return 0
}

run_one() {
  local target=$1 driver=$2
  local src="$ROOT/tests/drivers/${driver}_driver.c"
  TARGET_EXAMPLE="$target/$driver"
  work="$BUILD/$target/$driver"
  rm -rf "$work"
  mkdir -p "$work"
  echo "--- $target: $driver"

  # 1. device image
  "$TARGET_CC" -I "$ROOT/tests/drivers/stub" -I "$ROOT/include" -I "$ROOT" \
    "${TARGET_FLAGS[@]}" -g -Os -ffreestanding -fno-stack-protector -fno-common \
    -nostdlib -static -ffunction-sections -fdata-sections -fno-tree-vectorize \
    -Wl,--gc-sections "${TARGET_LINK[@]}" -T "$TARGET_LD" -Wl,-u,hw_entry \
    "$src" "$ROOT/tests/drivers/support_hwstring.c" "${TARGET_EXTRA_SRCS[@]}" \
    "${TARGET_LIBS[@]}" -o "$work/gc.o"

  # 2. disassembly
  local dump_src="$work/gc.o"
  if [[ ${#TARGET_OBJCOPY_FLAGS[@]} -gt 0 ]]; then
    dump_src="$work/gc.dump.elf"
    "$TARGET_OBJCOPY" "${TARGET_OBJCOPY_FLAGS[@]}" "$work/gc.o" "$dump_src"
  fi
  "$TARGET_OBJDUMP" -d --no-show-raw-insn "$dump_src" \
    | sed -E 's/([0-9a-f]+) </ 0x\1 </g' > "$work/gc.o.s"
  local nins
  nins=$(grep -cE '^ +[0-9a-f]+:' "$work/gc.o.s" || true)
  [[ $nins -gt 0 ]] || { echo "FAIL $TARGET_EXAMPLE: empty disassembly" >&2; exit 1; }

  # 3. data window image and symbols
  MEM_BASE_HEX=$(symbol_address "$work/gc.o" __c2hdl_mem_base)
  [[ $MEM_BASE_HEX =~ ^[0-9a-fA-F]+$ ]] || { echo "FAIL $TARGET_EXAMPLE: no __c2hdl_mem_base" >&2; exit 1; }
  ENTRY_HEX=$(symbol_address "$work/gc.o" hw_entry)
  OUT_HEX=$(symbol_address "$work/gc.o" hw_out)
  [[ -n $ENTRY_HEX && -n $OUT_HEX ]] || { echo "FAIL $TARGET_EXAMPLE: missing hw_entry/hw_out" >&2; exit 1; }
  local bin_base
  bin_base=$("$TARGET_OBJDUMP" -h "$work/gc.o" | awk '
      /^ *[0-9]+ / { vma=$4; next } /LOAD/ { print vma; exit }')
  [[ $bin_base =~ ^[0-9a-fA-F]+$ ]] || bin_base=0
  "$TARGET_OBJCOPY" -O binary "$work/gc.o" "$work/gc.bin"
  local offset=$(( 16#$MEM_BASE_HEX - 16#$bin_base ))
  write_memh "$work/gc.bin" "$offset" "$TARGET_WORD_BYTES" "$TARGET_ENDIAN" "$work/gc.memh"

  # 4. host golden
  "$HOSTCC" -std=c99 -O1 -w -DHW_HOST_MAIN -I "$ROOT/tests/drivers/stub" \
    -I "$ROOT/include" -I "$ROOT" "$src" -o "$work/golden"
  "$work/golden" > "$work/golden.txt"

  # 5. variants
  local variant flag reported=""
  for variant in $VARIANTS; do
    case $variant in
      base) flag=(--no-opt) ;;
      opt) flag=(--opt) ;;
      opt1) flag=(--opt1) ;;
      *) echo "unknown variant $variant" >&2; exit 2 ;;
    esac
    local rc=0
    run_variant "$work/$variant" "$variant" "${flag[@]}" || rc=$?
    if [[ $rc == 2 ]]; then echo "  SKIP $target/$driver $variant: not implemented"; continue; fi
    [[ $rc == 0 ]] || exit 1
    if [[ $RANDOM_READY != 0 && $RANDOM_READY != false ]]; then
      rc=0
      run_variant "$work/${variant}_rnd" "${variant}_rnd" "${flag[@]}" || rc=$?
      [[ $rc == 0 ]] || exit 1
    fi
    if [[ $AXI != 0 && $AXI != false ]]; then
      rc=0
      run_variant "$work/${variant}_axi" "${variant}_axi" "${flag[@]}" --axi || rc=$?
      if [[ $rc == 2 ]]; then echo "  SKIP $target/$driver $variant_axi: not implemented"; else [[ $rc == 0 ]] || exit 1; fi
    fi
  done

  # 6. compare every variant against golden and against each other
  local base_dir="$work/base"
  [[ -f $base_dir/final.memh ]] || { echo "FAIL $TARGET_EXAMPLE: no base variant" >&2; exit 1; }
  for variant in $VARIANTS; do
    for suffix in "" _rnd _axi; do
      local dir="$work/${variant}${suffix}"
      [[ -f $dir/final.memh ]] || continue
      local msg
      if ! msg=$(check_output "$dir/final.memh" "$work/golden.txt" "$MEM_BASE_HEX" "$OUT_HEX" "$TARGET_WORD_BYTES" "$TARGET_ENDIAN" 2>&1); then
        echo "FAIL $TARGET_EXAMPLE $variant$suffix: $msg" >&2
        exit 1
      fi
      if [[ $variant$suffix != base ]] && ! cmp -s "$base_dir/final.memh" "$dir/final.memh"; then
        echo "FAIL $TARGET_EXAMPLE $variant$suffix: final RAM differs from base" >&2
        diff <(head -50 "$base_dir/final.memh") <(head -50 "$dir/final.memh") | head -10 >&2
        exit 1
      fi
    done
    local log="$work/$variant/convert.log"
    local simlog="$work/$variant/sim.log"
    # A variant the target does not implement is skipped (rc 2) and produces
    # neither log; report it as unsupported instead of reading missing files.
    if [[ ! -f $log || ! -f $simlog ]]; then
      reported+="$variant=unsupported | "
      continue
    fi
    local cycles
    cycles=$(sed -n 's/^PASS: *\([0-9]*\) cycles/\1/p' "$simlog" | tail -1)
    local stats
    stats=$(grep -E 'instructions ->|unoptimized Mealy|forwarded' "$log" | sed 's/^c2hdl: //' | tr '\n' ' ')
    reported+="$variant=$cycles:${stats% } | "
  done
  echo "PASS $target/$driver $nins insns: $reported"
}

run_target() {
  local target=$1
  target_setup "$target" || { echo "unknown target: $target" >&2; exit 2; }
  for tool in "$TARGET_CC" "$TARGET_OBJDUMP" "$TARGET_OBJCOPY"; do need "$tool"; done
  [[ -f $TARGET_LD ]] || { echo "missing linker script $TARGET_LD" >&2; exit 1; }
  echo "=== toolchain: $("$TARGET_CC" --version | head -1) ==="
  local driver
  for driver in $EXAMPLES; do
    run_one "$target" "$driver"
  done
}

case $SELECT in
  all)
    # The aggregate run walks every target, so it has to skip a target that is
    # not implemented instead of dying on its missing linker script.  An
    # explicit "regress.sh m68k" still fails loudly with that message.
    for t in rv32e rv32i rv32im arm msp430 m68k; do
      if ! target_setup "$t"; then echo "SKIP $t: unknown target" >&2; continue; fi
      if [[ ! -f $TARGET_LD ]]; then
        echo "=== SKIP $t: not implemented (no $TARGET_LD) ===" >&2
        continue
      fi
      run_target "$t"
    done ;;
  *)   run_target "$SELECT" ;;
esac
echo "ALL $SELECT TESTS PASSED"
