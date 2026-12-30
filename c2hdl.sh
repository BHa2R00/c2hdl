#!/bin/bash
# DEPRECATED: backup shell/Lisp flow. Use c2hdl.c for the current C route.
ARCH=rv32e
MABI=ilp32e
CC=${CC:-riscv32-linux-gnu-gcc}
OBJDUMP=${OBJDUMP:-riscv32-linux-gnu-objdump}
OBJCOPY=${OBJCOPY:-riscv32-linux-gnu-objcopy}
HOSTCC=${HOSTCC:-cc}
C2HDLC=${C2HDLC:-./.c2hdl-host}
C_FILES=()
LD_ARGS=()
U_NAMES=()
OUTPUT_NAME="a.out.v"
LD_SCRIPT="mem.ld"
ILP=0
show_help() {
  echo "Usage: $0 [options] -c <file.c> -u <symbol>"
  echo ""
  echo "Options:"
  echo "  -h, --help       Show this help message"
  echo "  -arch <arch>     RISC-V architecture (default: rv32e)"
  echo "  -mabi <abi>      RISC-V ABI (default: ilp32e)"
  echo "  -cc <compiler>   Compiler path (default: riscv32-linux-gnu-gcc)"
  echo "  -o <file.o>      Output object file name"
  echo "  -ld <file.ld>   Linker script for -T (default: mem.ld)"
  echo "  -c <file.c>      Source file to compile (can be used multiple times)"
  echo "  -u <symbol>      Keep symbol/entry point (can be used multiple times)"
  echo "  -objdump <cmd>   Path to objdump utility"
  echo "  -ilp        Enable GCC ILP flags and compact the FSM into superstates"
  echo ""
  echo "Example:"
  echo "  $0 -c example/fibonacci.c -o example/fibonacci.o -u fibonacci"
  exit 0
}
while [[ $# -gt 0 ]]; do
  case "$1" in
    -h|--help)
      show_help
      ;;
    -arch)
      ARCH="$2"
      shift 2
      ;;
    -mabi)
      MABI="$2"
      shift 2
      ;;
    -cc)
      CC="$2"
      shift 2
      ;;
    -objdump)
      OBJDUMP="$2"
      shift 2
      ;;
    -ilp)
      ILP=1
      shift
      ;;
    -ld)
      LD_SCRIPT="$2"
      shift 2
      ;;
    -c)
      C_FILES+=("$2")
      shift 2
      ;;
    -u)
      # We pass -u to the linker via -Wl
      LD_ARGS+=("-Wl,-u,$2")
      U_NAMES+=("$2")
      shift 2
      ;;
    -o)
      OUTPUT_NAME="$2"
      shift 2
      ;;
    *)
      # Any other flags like -L or -T
      LD_ARGS+=("-Wl,$1")
      shift
      ;;
  esac
done

if [[ "$ILP" -eq 1 ]]; then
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
  echo "GCC optimization policy: ILP"
else
  OPT_FLAGS=(
    -Os
    -fno-omit-frame-pointer
    -fno-schedule-insns
    -fno-schedule-insns2
    -fno-rename-registers
    -fno-unroll-loops
  )
  echo "GCC optimization policy: minimum ROM"
fi

if [ ! -f "$LD_SCRIPT" ]; then
  echo "c2hdl.sh: linker script not found: $LD_SCRIPT" >&2
  exit 1
fi

if [ -n "$OUTPUT_NAME" ]; then
    BASE=$(basename "$OUTPUT_NAME" .o)
else
    BASE=$(basename "${C_FILES[0]}" .c)
fi
#GCOBJ="${BASE}.${ARCH}.gc.o"
GCOBJ=$OUTPUT_NAME
DUMP="${GCOBJ}.s"
echo "Processing list: ${C_FILES[*]} -> $GCOBJ"
$CC \
  -I ./include \
  -march=${ARCH} \
  -mabi=${MABI} \
  -g "${OPT_FLAGS[@]}" \
  -ffreestanding \
  -fno-stack-protector \
  -fno-common \
  -nostdlib \
  -static \
  -ffunction-sections \
  -fdata-sections \
  -fno-stack-protector \
  -fno-common \
  -fno-tree-vectorize \
  -Wl,--gc-sections \
  -Wl,--no-relax \
  -T "$LD_SCRIPT" \
  "${LD_ARGS[@]}" \
  "${C_FILES[@]}" \
  -o "$GCOBJ" || exit 1
$OBJDUMP -S "$GCOBJ" \
  | sed -E 's/([0-9a-f]+) </ 0x\1 </g' \
  | sed -E 's/jal\s+(0x[0-9a-f]+)/jal\tra,\1/g' \
  | tee "$DUMP"
$OBJCOPY -O binary "$GCOBJ" "${GCOBJ}.bin"
DATA_BASE_HEX=$("$OBJDUMP" -t "$GCOBJ" | awk '$NF == "__c2hdl_mem_base" { print $1; exit }')
if [[ ! "$DATA_BASE_HEX" =~ ^[0-9a-fA-F]+$ ]]; then
    echo "c2hdl.sh: __c2hdl_mem_base is missing from $GCOBJ" >&2
    exit 1
fi
DATA_BASE=$((16#$DATA_BASE_HEX))
DATA_BASE_HEX=$(printf '%x' "$DATA_BASE")
echo "Data RAM base: 0x${DATA_BASE_HEX}"
hexdump -s "$DATA_BASE" -v -e '1/1 "%02x\n"' "${GCOBJ}.bin" > "${GCOBJ}.memh"
hexdump -s "$DATA_BASE" -v -e '/4 "%08x\n"' "${GCOBJ}.bin" > "${GCOBJ}_32.memh"
awk 'BEGIN { 
    print "WIDTH=32;"; 
    print "DEPTH=1024;"; 
    print "ADDRESS_RADIX=HEX;"; 
    print "DATA_RADIX=HEX;"; 
    print "CONTENT BEGIN"; 
} 
{ printf "%X : %s;\n", NR-1, $0 } 
END { print "END;"; }' "${GCOBJ}_32.memh" > "${GCOBJ}.mif"
for name in "${U_NAMES[@]}"; do
    echo "Generating Verilog for entry: $name"
    sbcl --script asm2hdl.lisp -g -s "$DUMP" -t "$ARCH" -o "${GCOBJ}.v" -top "$BASE"
    if [[ "$ILP" -eq 1 ]]; then
      if [[ ! -x "$C2HDLC" ]]; then
        "$HOSTCC" -std=c99 -O2 -Wall -Wextra -Werror -o "$C2HDLC" c2hdl.c || exit 1
      fi
      "$C2HDLC" --opt --mem-base "0x${DATA_BASE_HEX}" -g -s "$DUMP" -t "$ARCH" -o "${GCOBJ}.ilp.v" -top "$BASE" || exit 1
      mv "${GCOBJ}.ilp.v" "${GCOBJ}.v"
    fi
done
