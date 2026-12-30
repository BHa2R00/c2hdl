#!/usr/bin/env bash
# Linker/data-window regression for programs whose .text crosses 0x1000.
set -euo pipefail

ROOT=$(cd "$(dirname "$0")" && pwd)
BUILD=${BUILD_DIR:-"$ROOT/.c2hdl-layout-test"}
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

for tool in "$HOSTCC" "$CC" "$OBJDUMP" "$OBJCOPY" "$IVERILOG" "$VVP" \
  hexdump python3; do
  command -v "$tool" >/dev/null 2>&1 || {
    echo "missing regression dependency: $tool" >&2
    exit 2
  }
done

rm -rf "$WORK"
mkdir -p "$WORK"
C2HDL="$BUILD/c2hdl"
"$HOSTCC" -std=c99 -O2 -Wall -Wextra -Werror \
  -o "$C2HDL" "$ROOT/c2hdl.c"

cat > "$WORK/small.c" <<'EOF'
unsigned int small_data[4] = { 0x11111111u, 0x22222222u,
                               0x33333333u, 0x44444444u };
unsigned int small_bss[8];
unsigned int layout_small(unsigned int x)
{
  small_bss[0] = x;
  return small_data[2] + small_bss[0];
}
EOF

python3 - "$WORK/large.c" <<'PY'
import sys
with open(sys.argv[1], "w") as out:
    out.write("unsigned int large_data[4] = { 0x11111111u, 0x22222222u,\n")
    out.write("                               0x33333333u, 0x44444444u };\n")
    out.write("unsigned int large_bss[8];\n")
    out.write("unsigned int layout_large(unsigned int x)\n{\n")
    for index in range(600):
        out.write("  x = (x ^ (x << 3)) + 0x00001234u;\n")
        if index % 16 == 15:
            out.write("  if (x == 0xdeadbeefu) large_bss[1] += 1;\n")
    out.write("  large_bss[0] = x;\n")
    out.write("  return large_data[2] + large_bss[0];\n}\n")
PY

# Keep this profile in sync with c2hdl.sh -ilp and the quicksort regression.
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

build_one() {
  local name=$1
  local symbol=$2
  "$CC" -I "$ROOT/include" -march=rv32e -mabi=ilp32e -g \
    "${OPT_FLAGS[@]}" -ffreestanding -fno-stack-protector -fno-common \
    -nostdlib -static -ffunction-sections -fdata-sections \
    -fno-tree-vectorize -Wl,--gc-sections -Wl,--no-relax \
    -Wl,-Map="$WORK/$name.map" -T "$ROOT/mem.ld" -Wl,-u,"$symbol" \
    "$WORK/$name.c" -o "$WORK/$name.o"
  "$OBJDUMP" -S "$WORK/$name.o" \
    | sed -E 's/([0-9a-f]+) </ 0x\1 </g' \
    | sed -E 's/jal\s+(0x[0-9a-f]+)/jal\tra,\1/g' \
    > "$WORK/$name.o.s"
  "$OBJCOPY" -O binary "$WORK/$name.o" "$WORK/$name.bin"
}

symbol_hex() {
  local elf=$1
  local symbol=$2
  "$OBJDUMP" -t "$elf" | awk -v symbol="$symbol" \
    '$NF == symbol { print $1; exit }'
}

build_one small layout_small
build_one large layout_large
SMALL_BASE_HEX=$(symbol_hex "$WORK/small.o" __c2hdl_mem_base)
LARGE_BASE_HEX=$(symbol_hex "$WORK/large.o" __c2hdl_mem_base)
if [[ ! "$SMALL_BASE_HEX" =~ ^[0-9a-fA-F]+$ ]] || \
   [[ ! "$LARGE_BASE_HEX" =~ ^[0-9a-fA-F]+$ ]]; then
  echo "FAIL layout: missing __c2hdl_mem_base" >&2
  exit 1
fi
SMALL_BASE=$((16#$SMALL_BASE_HEX))
LARGE_BASE=$((16#$LARGE_BASE_HEX))
LARGE_BASE_HEX=$(printf '%x' "$LARGE_BASE")
TEXT_SIZE_HEX=$("$OBJDUMP" -h "$WORK/large.o" | awk '$2 == ".text" { print $3; exit }')
TEXT_VMA_HEX=$("$OBJDUMP" -h "$WORK/large.o" | awk '$2 == ".text" { print $4; exit }')
TEXT_END=$((16#$TEXT_VMA_HEX + 16#$TEXT_SIZE_HEX))

if (( SMALL_BASE != 0x1000 )); then
  printf 'FAIL layout: small program base is 0x%x, expected 0x1000\n' \
    "$SMALL_BASE" >&2
  exit 1
fi
if (( LARGE_BASE <= SMALL_BASE || LARGE_BASE % 4096 != 0 )); then
  printf 'FAIL layout: large program base 0x%x was not advanced/aligned\n' \
    "$LARGE_BASE" >&2
  exit 1
fi
if (( TEXT_END > LARGE_BASE )); then
  printf 'FAIL layout: .text end 0x%x exceeds data base 0x%x\n' \
    "$TEXT_END" "$LARGE_BASE" >&2
  exit 1
fi

# Export exactly as c2hdl.sh does, then check that initialized data starts at
# the exported ELF offset rather than at the former hard-coded 0x1000.
hexdump -s "$LARGE_BASE" -v -e '/4 "%08x\n"' "$WORK/large.bin" \
  > "$WORK/large_32.memh"
LARGE_DATA_HEX=$(symbol_hex "$WORK/large.o" large_data)
python3 - "$WORK/large.bin" "$LARGE_BASE" "$((16#$LARGE_DATA_HEX))" \
  "$WORK/large_32.memh" <<'PY'
import struct
import sys
binary = open(sys.argv[1], "rb").read()
base, address = int(sys.argv[2]), int(sys.argv[3])
expected = [0x11111111, 0x22222222, 0x33333333, 0x44444444]
actual = list(struct.unpack_from("<4I", binary, address))
if actual != expected:
    raise SystemExit("initialized data is not at the exported RAM base: %r" % actual)
words = [line.strip() for line in open(sys.argv[4]) if line.strip()][:4]
if words != ["%08x" % value for value in expected]:
    raise SystemExit("memh used the wrong binary offset: %r" % words)
PY

for mode in base opt opt1 axi; do
  mkdir -p "$WORK/$mode"
  case "$mode" in
    base) flags=(--no-opt) ;;
    opt) flags=(--opt) ;;
    opt1) flags=(--opt1) ;;
    axi) flags=(--axi --opt) ;;
  esac
  "$C2HDL" "${flags[@]}" --mem-base "0x$LARGE_BASE_HEX" -g \
    -s "$WORK/large.o.s" -t rv32e -top layout_large \
    -o "$WORK/$mode/layout_large.v" -tb "$WORK/$mode/layout_large_tb.sv"
  grep -F "localparam [31:0] MEM_BASE = 32'h${LARGE_BASE_HEX^^};" \
    "$WORK/$mode/layout_large_tb.sv" >/dev/null
  (cd "$WORK/$mode" && "$IVERILOG" -g2012 -s layout_large_tb \
    -o sim.vvp layout_large_tb.sv && timeout "${TIMEOUT}s" "$VVP" sim.vvp) \
    > "$WORK/$mode.log" 2>&1
  grep -E 'PASS: [0-9]+ cycles' "$WORK/$mode.log" >/dev/null
done

printf 'PASS linker data window: small=0x%x large=0x%x text_end=0x%x\n' \
  "$SMALL_BASE" "$LARGE_BASE" "$TEXT_END"
echo "PASS linker data window: memh offset and native/AXI base/opt/opt1 simulations"
echo "Artifacts: $WORK"
