#!/usr/bin/env bash
# C-route multi-target regression: rv32, msp430, arm.
#
# For each target it runs two things:
#   a) example/directed.c and example/fibonacci.c, built straight from the
#      example source and compared against the host build of the same C
#      (the golden lives in tests/golden_directed_out.c);
#   b) every per-example driver in tests/drivers/, by delegating to
#      tests/regress.sh, which covers all eight examples with --no-opt, --opt,
#      --opt1 where the target has it, plus the --axi and random-ready variants.
#
# For each test program the script:
#   1. builds a freestanding ELF with the target's own options and linker script
#   2. disassembles it with the matching objdump
#   3. converts the same .s twice (--no-opt and --opt) into HDL + testbench
#   4. simulates both with iverilog, with and without random ready backpressure
#   5. compares the final RAM image, fails on any unmapped-instruction warning
#
# Usage:
#   bash test-arch.sh rv32
#   MSP430_PREFIX=msp430-elf bash test-arch.sh msp430
#   ARM_PREFIX=arm-none-eabi bash test-arch.sh arm
#   bash test-arch.sh all
set -euo pipefail

ROOT=$(cd "$(dirname "$0")" && pwd)
BUILD=${BUILD_DIR:-"$ROOT/.c2hdl-arch-test"}
TIMEOUT=${TIMEOUT:-180}
HOSTCC=${HOSTCC:-cc}
IVERILOG=${IVERILOG:-iverilog}
VVP=${VVP:-vvp}

RISCV_PREFIX=${RISCV_PREFIX:-riscv32-unknown-linux-musl}
MSP430_PREFIX=${MSP430_PREFIX:-msp430-elf}
ARM_PREFIX=${ARM_PREFIX:-arm-none-eabi}

SELECT=${1:-all}

need() { command -v "$1" >/dev/null 2>&1 || { echo "missing dependency: $1" >&2; exit 2; }; }
for tool in "$HOSTCC" "$IVERILOG" "$VVP" hexdump awk python3; do need "$tool"; done

rm -rf "$BUILD"
mkdir -p "$BUILD"
C2HDL="$BUILD/c2hdl"
"$HOSTCC" -std=c99 -O2 -Wall -Wextra -Werror -o "$C2HDL" "$ROOT/c2hdl.c"

report_header() {
  echo "=== toolchain: $* ==="
}

# run_target <name> <cc> <objdump> <objcopy> <objdump-mode> <ld> <c2hdl -t> <compile flags...> -- <test:entry>...
run_one() {
  local target=$1 src=$2 entry_sym=$3
  local golden=${4:-}
  TARGET_GOLDEN="$golden"
  local work="$BUILD/$target/$(basename "$src" .c)"
  mkdir -p "$work/base" "$work/opt" "$work/base_rnd" "$work/opt_rnd"

  local ld="$work/../$(basename "$src" .c)"
  echo "--- $target: $(basename "$src")"

  # 1. build ELF with the target's own flags
  "$TARGET_CC" -I "$ROOT/include" "${TARGET_FLAGS[@]}" \
    -g "${OPT_FLAGS[@]}" -ffreestanding -fno-stack-protector -fno-common \
    -nostdlib -static -ffunction-sections -fdata-sections \
    -fno-tree-vectorize -Wl,--gc-sections "${TARGET_LINK[@]}" \
    -T "$TARGET_LD" -Wl,-u,"$entry_sym" \
    "$src" "${TARGET_LIBS[@]}" -o "$work/gc.o"

  # 2. disassemble
  local dump_src="$work/gc.o"
  if [[ $TARGET_ID == msp430 ]]; then
    dump_src="$work/gc.dump.elf"
    "$TARGET_OBJCOPY" -X "$work/gc.o" "$dump_src"
  fi
  "$TARGET_OBJDUMP" -d --no-show-raw-insn "$dump_src" \
    | sed -E 's/([0-9a-f]+) </ 0x\1 </g' > "$work/gc.o.s"

  # 3. data window image
  local mem_base=$("$TARGET_OBJDUMP" -t "$work/gc.o" \
    | awk '$NF == "__c2hdl_mem_base" { print $1; exit }')
  [[ $mem_base =~ ^[0-9a-fA-F]+$ ]] || { echo "no __c2hdl_mem_base in $work/gc.o" >&2; exit 1; }
  local bin_base=$("$TARGET_OBJDUMP" -h "$work/gc.o" | awk '
      /^ *[0-9]+ / { vma=$4; next } /LOAD/ { print vma; exit }')
  [[ $bin_base =~ ^[0-9a-fA-F]+$ ]] || bin_base=0
  "$TARGET_OBJCOPY" -O binary "$work/gc.o" "$work/gc.bin"
  local offset=$(( 16#$mem_base - 16#$bin_base ))
  local width=$TARGET_WORD_BYTES
  hexdump -s "$offset" -v -e "/$width \"%0$((width*2))x\\n\"" "$work/gc.bin" \
    > "$work/gc.memh"

  local entry=$("$TARGET_OBJDUMP" -t "$work/gc.o" \
    | awk -v s="$entry_sym" '$NF == s { print "0x"$1; exit }')
  [[ -n $entry ]] || { echo "entry symbol $entry_sym missing" >&2; exit 1; }

  # 4. convert + simulate: base/opt, each fixed and random ready
  local mode dir flag
  for mode in base opt; do
    if [[ $mode == base ]]; then flag=--no-opt; else flag=--opt; fi
    for variant in fixed rnd; do
      dir="$work/${mode}${variant/fixed/}"
      [[ $variant == rnd ]] && dir="${work}/${mode}_rnd"
      "$C2HDL" "$flag" --mem-base "0x$mem_base" --init-mem "$work/gc.memh" \
        -g -s "$work/gc.o.s" -t "$TARGET_C2HDL_TYPE" -o "$dir/gc.v" \
        -top "gcdut" -tb "$dir/tb.sv" -entry "$entry" \
        2> "$dir/convert.log"
      if grep -Eq "warning: [0-9]+ instructions were emitted as NOP" "$dir/convert.log"; then
        echo "FAIL $target $(basename "$src") $mode: unmapped instruction(s)" >&2
        cat "$dir/convert.log" >&2
        exit 1
      fi
      local defs=()
      [[ $variant == rnd ]] && defs=(-DRANDOM_READY)
      (cd "$dir" && "$IVERILOG" -g2012 "${defs[@]}" -s gcdut_tb -o sim.vvp tb.sv \
        >/dev/null 2>&1 && timeout "${TIMEOUT}s" "$VVP" sim.vvp) \
        > "$dir/sim.log" 2>&1
      grep -q "^PASS:" "$dir/sim.log" || {
        echo "FAIL $target $(basename "$src") $mode/$variant: simulation failed" >&2
        tail -20 "$dir/sim.log" >&2
        exit 1
      }
    done
  done

  # 5. compare base vs opt, fixed vs random ready
  if ! diff -q "$work/base/final.memh" "$work/opt/final.memh" >/dev/null; then
    echo "FAIL $target $(basename "$src"): --opt final RAM differs from --no-opt" >&2
    exit 1
  fi
  if ! diff -q "$work/base/final.memh" "$work/base_rnd/final.memh" >/dev/null; then
    echo "FAIL $target $(basename "$src"): random ready changed the result" >&2
    exit 1
  fi
  local bc oc br
  bc=$(sed -n 's/^PASS: *\([0-9]*\) cycles/\1/p' "$work/base/sim.log" | tail -1)
  oc=$(sed -n 's/^PASS: *\([0-9]*\) cycles/\1/p' "$work/opt/sim.log" | tail -1)
  br=$(sed -n 's/^PASS: *\([0-9]*\) cycles/\1/p' "$work/base_rnd/sim.log" | tail -1)
  echo "PASS $target $(basename "$src"): cyc base=$bc opt=$oc rnd=$br; RAM identical"

  # Golden check: the very same source file, built for the host, produces the
  # architectural expected values -- no per-target C copy is involved.  Only
  # the width of one RAM word differs between targets, and it is already known
  # here as TARGET_WORD_BYTES.
  if [[ -n ${TARGET_GOLDEN:-} ]]; then
    local out_sym=${TARGET_GOLDEN%%:*}
    local rest=${TARGET_GOLDEN#*:}
    local count=${rest%%:*}
    local width=${rest##*:}
    local out_addr
    out_addr=$("$TARGET_OBJDUMP" -t "$work/gc.o" \
      | awk -v s="$out_sym" '$NF == s { print $1; exit }')
    [[ -n $out_addr ]] || { echo "golden symbol $out_sym missing" >&2; exit 1; }
    # No -I include here: the project's freestanding headers shadow the host
    # libc ones (stdio.h has no write/fwrite), and the golden build uses the
    # real host libc.
    "$HOSTCC" -std=c99 -O1 -w \
      "$ROOT/tests/golden_directed_out.c" "$src" -o "$work/golden" || {
        echo "FAIL $target: cannot build the host reference" >&2
        exit 1
      }
    "$work/golden" > "$work/golden.txt"
    python3 - "$work/base/final.memh" "$work/golden.txt" "$mem_base" \
      "$out_addr" "$count" "$width" "$TARGET_WORD_BYTES" <<'PYH'
import sys
memh, gold, mem_base, out_addr, count, width, word_bytes = sys.argv[1:]
mem_base, out_addr = int(mem_base, 16), int(out_addr, 16)
count, width, word_bytes = int(count), int(width), int(word_bytes)
# Rebuild the byte-addressed memory image: every line of the dump is one
# architectural data word, little-endian, and the RAM behind it is byte
# addressed on every target.
image = bytearray()
for line in open(memh):
    line = line.split("//")[0].strip()
    if not line or line.startswith("@"):
        continue
    value = int(line, 16)
    for byte in range(word_bytes):
        image.append((value >> (8 * byte)) & 0xFF)
offset = out_addr - mem_base
mask = (1 << (8 * width)) - 1
got = []
for i in range(count):
    base = offset + i * width
    value = 0
    for byte in range(width):
        value |= image[base + byte] << (8 * byte)
    got.append(value & mask)
expected = [int(x, 16) & mask for x in open(gold).read().split()]
if len(expected) < count:
    raise SystemExit("golden file has %d values, expected %d" % (len(expected), count))
diff = [(i, got[i], expected[i]) for i in range(count) if got[i] != expected[i]]
if diff:
    for i, g, e in diff:
        print("golden mismatch at %d: got %x expected %x" % (i, g, e))
    raise SystemExit(1)
print("PASS golden: %d values of %s match the same source built for the host"
      % (count, hex(out_addr)))
PYH
  fi
  grep -h "instructions" "$work/base/convert.log" "$work/opt/convert.log" \
    | sed 's/^c2hdl: /    /'
}

# ------------------------------------------------------------------ targets
OPT_FLAGS=(-Os -fno-omit-frame-pointer -fno-schedule-insns -fno-schedule-insns2
           -fno-rename-registers -fno-unroll-loops)

# Sets TARGET_* and the list of test sources for the requested target.
target_setup() {
  case $1 in
  rv32)
    TARGET_ID=rv32
    TARGET_C2HDL_TYPE=rv32e
    TARGET_CC="${RISCV_PREFIX}-gcc"
    TARGET_OBJDUMP="${RISCV_PREFIX}-objdump"
    TARGET_OBJCOPY="${RISCV_PREFIX}-objcopy"
    TARGET_LD="$ROOT/mem.ld"
    TARGET_FLAGS=(-march=rv32e -mabi=ilp32e)
    TARGET_LINK=(-Wl,--no-relax)
    TARGET_LIBS=()
    TARGET_WORD_BYTES=4
    TARGET_TESTS=("$ROOT/example/fibonacci.c:fibonacci"
                  "$ROOT/example/directed.c:directed:directed_out:29:4")
    ;;
  msp430)
    TARGET_ID=msp430
    TARGET_C2HDL_TYPE=msp430
    TARGET_CC="${MSP430_PREFIX}-gcc"
    TARGET_OBJDUMP="${MSP430_PREFIX}-objdump"
    TARGET_OBJCOPY="${MSP430_PREFIX}-objcopy"
    TARGET_LD="$ROOT/msp430.ld"
    TARGET_FLAGS=(-mcpu=msp430 -mhwmult=none)
    TARGET_LINK=()
    local libg
    libg=$("$TARGET_CC" -mcpu=msp430 -mhwmult=none -print-libgcc-file-name)
    TARGET_LIBS=("$(dirname "$libg")/libmul_none.a" "$libg")
    TARGET_WORD_BYTES=2
    TARGET_TESTS=("$ROOT/example/directed.c:directed:directed_out:29:4")
    ;;
  arm)
    TARGET_ID=arm
    TARGET_C2HDL_TYPE=arm
    TARGET_CC="${ARM_PREFIX}-gcc"
    TARGET_OBJDUMP="${ARM_PREFIX}-objdump"
    TARGET_OBJCOPY="${ARM_PREFIX}-objcopy"
    TARGET_LD="$ROOT/arm.ld"
    TARGET_FLAGS=(-march=armv4t -marm -mfloat-abi=soft -fno-pic -fno-pie)
    TARGET_LINK=()
    TARGET_LIBS=()
    TARGET_WORD_BYTES=4
    TARGET_TESTS=("$ROOT/example/directed.c:directed:directed_out:29:4")
    ;;
  esac
}

# arm_coverage <dir>: print the distinct mnemonics of every ARM device image
# under <dir> and fail on anything c2hdl cannot decode, on a non-32-bit
# encoding (Thumb), or on an ARMv5+/VFP/NEON instruction that armv4t cannot
# contain.  The decode table here must mirror arm_is_base() in c2hdl.c.
arm_coverage() {
  local dir=$1
  python3 - "$dir" <<'PY'
import glob, re, sys
root = sys.argv[1]
BASES = ("and eor sub rsb add adc sbc rsc tst teq cmp cmn orr mov bic mvn "
         "lsl lsr asr ror rrx mul mla "
         "ldr str ldrb strb ldrh strh ldrsb ldrsh "
         "ldm ldmia ldmib ldmda ldmdb stm stmia stmib stmda stmdb "
         "push pop b bl bx").split()
CONDS = "eq ne cs hs cc lo mi pl vs vc hi ls ge lt gt le".split()
FORBIDDEN = ("blx", "ldrd", "strd", "pld", "swp", "clz", "qadd", "qsub",
             "smla", "smul", "umaal", "mcr", "mrc", "cdp", "ldc", "stc",
             "setend", "sdiv", "udiv", "mls", "movw", "movt", "bfi", "sbfx",
             "ubfx", "rev", "rbit", "smc", "bkpt")
def ok(m):
    if m in BASES:
        return True
    if len(m) > 1 and m.endswith("s") and m[:-1] in BASES and m[:-1] != "bl":
        return True
    for c in CONDS:
        if m.endswith(c) and len(m) > len(c):
            b = m[:-len(c)]
            if b in BASES or (len(b) > 1 and b.endswith("s") and b[:-1] in BASES):
                return True
    return False
mnems = {}
bad, forbidden, widths = [], [], []
words = 0
for path in sorted(glob.glob(root + "/**/gc.o.s", recursive=True)):
    addrs = []
    word_addrs = set()
    for line in open(path):
        m = re.match(r"\s+([0-9a-f]+):\t+(\S+)", line)
        if not m:
            continue
        # A literal pool is emitted as ".word" inside .text; it is data, not
        # an instruction, so remember where it sits and skip it.
        if m.group(2) == ".word":
            words += 1
            word_addrs.add(int(m.group(1), 16))
            continue
        mm = re.match(r"[A-Za-z][A-Za-z0-9]*", m.group(2))
        if not mm:
            continue
        addrs.append(int(m.group(1), 16))
        mnems[mm.group(0)] = mnems.get(mm.group(0), 0) + 1
        if mm.group(0) in FORBIDDEN:
            forbidden.append((path, mm.group(0)))
    # Every instruction must be exactly 4 bytes wide.  The only legal gap is a
    # literal pool sitting inside .text, so require that every 4-byte slot the
    # stride skips is in fact a .word line.  Anything else means a Thumb or
    # variable-length encoding slipped in.
    for a, b in zip(addrs, addrs[1:]):
        slot = a + 4
        while slot < b:
            if slot not in word_addrs:
                widths.append((path, a, b - a))
                break
            slot += 4
for m in sorted(mnems):
    if not ok(m):
        bad.append(m)
print("ARM mnemonics: %d distinct, %d instructions total, %d literal-pool words"
      % (len(mnems), sum(mnems.values()), words))
print("  " + " ".join("%s=%d" % (m, mnems[m]) for m in sorted(mnems)))
if forbidden:
    print("FAIL: ARMv5+/VFP/NEON mnemonic present: %r" % forbidden)
if widths:
    print("FAIL: Thumb or variable-width encodings: %r" % widths)
if bad:
    print("FAIL: mnemonics c2hdl cannot decode: %r" % bad)
if bad or forbidden or widths:
    raise SystemExit(1)
print("PASS arm coverage: every mnemonic is decoded explicitly, all 32-bit ARMv4T")
PY
}

run_selected() {
  local which=$1 target
  local targets=()
  case $which in
  all) targets=(rv32 msp430 arm) ;;
  *)   targets=("$which") ;;
  esac
  for target in "${targets[@]}"; do
    target_setup "$target" || {
      echo "usage: $0 rv32|msp430|arm|all" >&2
      exit 2
    }
    for tool in "$TARGET_CC" "$TARGET_OBJDUMP" "$TARGET_OBJCOPY"; do
      need "$tool"
    done
    echo "=== toolchain: $("$TARGET_CC" --version | head -1) ==="
    if [[ $target == msp430 ]]; then
      echo "    libgcc: $("$TARGET_CC" -mcpu=msp430 -mhwmult=none -print-libgcc-file-name)"
    fi
    for item in "${TARGET_TESTS[@]}"; do
      IFS=: read -r src sym golden <<< "$item"
      run_one "$target" "$src" "$sym" "$golden"
    done
    # (b) all eight examples through their deterministic drivers.  rv32 is the
    # rv32e target in tests/regress.sh, which is what step (a) converts here.
    local regress_target=$target
    [[ $target == rv32 ]] && regress_target=rv32e
    echo "=== drivers: bash tests/regress.sh $regress_target ==="
    BUILD_DIR="$BUILD/drivers-$regress_target" bash "$ROOT/tests/regress.sh" "$regress_target"
    if [[ $target == arm ]]; then
      echo "=== arm mnemonic coverage ==="
      arm_coverage "$BUILD/drivers-arm"
    fi
  done
}

run_selected "$SELECT"
echo "ALL $SELECT TESTS PASSED"
