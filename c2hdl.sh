#!/bin/bash
# DEPRECATED: backup shell/Lisp flow. Use c2hdl.c for the current C route.
ARCH=rv32e
MABI=ilp32e
MABI_SET=""
# Explicit -cc/-objdump/-objcopy win; otherwise the toolchain is chosen from the
# target after the arguments are parsed (see the resolution below).
CC=${CC:-}
OBJDUMP=${OBJDUMP:-}
OBJCOPY=${OBJCOPY:-}
HOSTCC=${HOSTCC:-cc}
C2HDLC=${C2HDLC:-./.c2hdl-host}
C_FILES=()
LD_ARGS=()
# Archives must come *after* the objects that reference them, so they are kept
# apart from the other linker flags.
POST_LIBS=()
U_NAMES=()
OUTPUT_NAME="a.out.v"
LD_SCRIPT="mem.ld"
LD_SCRIPT_SET=""
ILP=0
show_help() {
  echo "Usage: $0 [options] -c <file.c> -u <symbol>"
  echo ""
  echo "Options:"
  echo "  -h, --help       Show this help message"
  echo "  -arch <arch>     rv32e (default), msp430 or arm"
  echo "  -mabi <abi>      RISC-V ABI (default: ilp32e); rejected for msp430/arm"
  echo "  -cc <compiler>   Compiler path (default: from -arch)"
  echo "  -o <file.o>      Output object file name"
  echo "  -ld <file.ld>   Linker script for -T (default: mem.ld)"
  echo "  -c <file.c>      Source file to compile (can be used multiple times)"
  echo "  -u <symbol>      Keep symbol/entry point (can be used multiple times)"
  echo "  -objdump <cmd>   Path to objdump utility"
  echo "  -objcopy <cmd>   Path to objcopy utility"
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
      MABI_SET=1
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
    -objcopy)
      OBJCOPY="$2"
      shift 2
      ;;
    -ilp)
      ILP=1
      shift
      ;;
    -ld)
      LD_SCRIPT="$2"
      LD_SCRIPT_SET=1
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
    *.a|*.o)
      # An archive or object passed on the command line: hand it to the compiler
      # unwrapped and after the sources, so its symbols resolve.
      POST_LIBS+=("$1")
      shift
      ;;
    *)
      # Any other flags like -L or -T
      LD_ARGS+=("-Wl,$1")
      shift
      ;;
  esac
done

# Resolve the toolchain from the target.  Explicit -cc/-objdump/-objcopy and the
# corresponding environment variables take priority.
if [[ "$ARCH" == "msp430" ]]; then
  : "${CC:=${MSP430_PREFIX:-msp430-elf}-gcc}"
  : "${OBJDUMP:=${MSP430_PREFIX:-msp430-elf}-objdump}"
  : "${OBJCOPY:=${MSP430_PREFIX:-msp430-elf}-objcopy}"
  DEFAULT_LD_SCRIPT="msp430.ld"
elif [[ "$ARCH" == "arm" || "$ARCH" == "armv4t-a32" ]]; then
  : "${CC:=${ARM_PREFIX:-arm-none-eabi}-gcc}"
  : "${OBJDUMP:=${ARM_PREFIX:-arm-none-eabi}-objdump}"
  : "${OBJCOPY:=${ARM_PREFIX:-arm-none-eabi}-objcopy}"
  DEFAULT_LD_SCRIPT="arm.ld"
else
  : "${CC:=riscv32-linux-gnu-gcc}"
  : "${OBJDUMP:=riscv32-linux-gnu-objdump}"
  : "${OBJCOPY:=riscv32-linux-gnu-objcopy}"
  DEFAULT_LD_SCRIPT="mem.ld"
fi
if [[ -z "$LD_SCRIPT_SET" ]]; then
  LD_SCRIPT="$DEFAULT_LD_SCRIPT"
fi
if [[ ( "$ARCH" == "msp430" || "$ARCH" == "arm" || "$ARCH" == "armv4t-a32" ) && -n "$MABI_SET" ]]; then
  echo "c2hdl.sh: -mabi is a RISC-V option and does not apply to $ARCH" >&2
  exit 2
fi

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
# Per-target compile options.  MSP430 has no -march/-mabi and needs its CPU and
# software-multiply selection spelled out; RISC-V keeps the existing pair and
# its --no-relax linker flag.
if [[ "$ARCH" == "msp430" ]]; then
  TARGET_FLAGS=(-mcpu=msp430 -mhwmult=none)
  LINK_RELAX=()
elif [[ "$ARCH" == "arm" || "$ARCH" == "armv4t-a32" ]]; then
  # ARMv4T A32 only: fixed 32-bit instructions, AAPCS, soft float, no PIC.  The
  # disassembly is checked for Thumb/ARMv5+ instructions by the ARM parser, which
  # rejects anything it does not model instead of emitting a NOP.
  TARGET_FLAGS=(-march=armv4t -marm -mfloat-abi=soft -fno-pic -fno-pie)
  LINK_RELAX=()
else
  TARGET_FLAGS=(-march=${ARCH} -mabi=${MABI})
  LINK_RELAX=(-Wl,--no-relax)
fi
$CC \
  -I ./include \
  "${TARGET_FLAGS[@]}" \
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
  "${LINK_RELAX[@]}" \
  -T "$LD_SCRIPT" \
  "${LD_ARGS[@]}" \
  "${C_FILES[@]}" \
  "${POST_LIBS[@]}" \
  -o "$GCOBJ" || exit 1
# MSP430: GCC emits local CFI labels (.LCFIxx) that land *inside* a multi-byte
# instruction.  objdump restarts decoding at such a label, dropping the real
# instruction head (e.g. 'mov #3, 0(r1)' becomes the phantom 'mova @r0, r3').
# Removing just the .L local symbols with -X keeps the debug info the C probes
# need while restoring a correct disassembly; RISC-V has fixed 4-byte
# instructions so a label can never split one.
if [[ "$ARCH" == "msp430" ]]; then
  DUMP_SRC="${GCOBJ}.dump.elf"
  $OBJCOPY -X "$GCOBJ" "$DUMP_SRC" || exit 1
else
  DUMP_SRC="$GCOBJ"
fi
# -S interleaves source lines, but objdump restarts decoding at each DWARF line
# table entry.  On MSP430 a line can point *inside* a multi-byte instruction, so
# -S splits it and drops the head (e.g. "mov #-13, &0x1002" loses its second
# word).  -d decodes only from symbol boundaries and is complete; the converter
# does not need the source lines, they only became -g comments in the HDL.
if [[ "$ARCH" == "msp430" || "$ARCH" == "arm" || "$ARCH" == "armv4t-a32" ]]; then
  $OBJDUMP -d --no-show-raw-insn "$DUMP_SRC" \
    | sed -E 's/([0-9a-f]+) </ 0x\1 </g' \
    | tee "$DUMP"
else
  $OBJDUMP -S "$DUMP_SRC" \
    | sed -E 's/([0-9a-f]+) </ 0x\1 </g' \
    | sed -E 's/jal\s+(0x[0-9a-f]+)/jal\tra,\1/g' \
    | tee "$DUMP"
fi
$OBJCOPY -O binary "$GCOBJ" "${GCOBJ}.bin"
DATA_BASE_HEX=$("$OBJDUMP" -t "$GCOBJ" | awk '$NF == "__c2hdl_mem_base" { print $1; exit }')
if [[ ! "$DATA_BASE_HEX" =~ ^[0-9a-fA-F]+$ ]]; then
    echo "c2hdl.sh: __c2hdl_mem_base is missing from $GCOBJ" >&2
    exit 1
fi
DATA_BASE=$((16#$DATA_BASE_HEX))
DATA_BASE_HEX=$(printf '%x' "$DATA_BASE")
echo "Data RAM base: 0x${DATA_BASE_HEX}"
# objcopy's binary starts at the first loadable section's VMA, which is 0 for
# RISC-V but 0x200 for MSP430.  The data window offset inside the binary is
# therefore relative to that origin, not the absolute address.
BIN_BASE_HEX=$("$OBJDUMP" -h "$GCOBJ" | awk '
  /^ *[0-9]+ / { vma=$4; next }
  /LOAD/ { print vma; exit }')
if [[ ! "$BIN_BASE_HEX" =~ ^[0-9a-fA-F]+$ ]]; then
  BIN_BASE_HEX=0
fi
DATA_OFFSET=$(( DATA_BASE - 16#$BIN_BASE_HEX ))
echo "Binary origin: 0x${BIN_BASE_HEX}, data offset: 0x$(printf '%x' "$DATA_OFFSET")"
hexdump -s "$DATA_OFFSET" -v -e '1/1 "%02x\n"' "${GCOBJ}.bin" > "${GCOBJ}.memh"
if [[ "$ARCH" == "msp430" ]]; then
  # 16-bit data path, byte addresses: one line per 16-bit word.
  hexdump -s "$DATA_OFFSET" -v -e '/2 "%04x\n"' "${GCOBJ}.bin" > "${GCOBJ}_16.memh"
else
  hexdump -s "$DATA_OFFSET" -v -e '/4 "%08x\n"' "${GCOBJ}.bin" > "${GCOBJ}_32.memh"
  awk 'BEGIN { 
      print "WIDTH=32;"; 
      print "DEPTH=1024;"; 
      print "ADDRESS_RADIX=HEX;"; 
      print "DATA_RADIX=HEX;"; 
      print "CONTENT BEGIN"; 
  } 
  { printf "%X : %s;\n", NR-1, $0 } 
  END { print "END;"; }' "${GCOBJ}_32.memh" > "${GCOBJ}.mif"
fi
if [[ ! -x "$C2HDLC" ]]; then
  "$HOSTCC" -std=c99 -O2 -Wall -Wextra -Werror -o "$C2HDLC" c2hdl.c || exit 1
fi
for name in "${U_NAMES[@]}"; do
    echo "Generating Verilog for entry: $name"
    if [[ "$ARCH" == "msp430" || "$ARCH" == "arm" || "$ARCH" == "armv4t-a32" ]]; then
      # asm2hdl.lisp is the deprecated RISC-V flow, so MSP430 and ARM always use
      # the C route: --no-opt unless -ilp asked for the merged superstates.
      if [[ "$ILP" -eq 1 ]]; then
        M2HDLC_FLAG="--opt"
      else
        M2HDLC_FLAG="--no-opt"
      fi
      "$C2HDLC" "$M2HDLC_FLAG" --mem-base "0x${DATA_BASE_HEX}" -g -s "$DUMP" -t "$ARCH" -o "${GCOBJ}.v" -top "$BASE" || exit 1
      continue
    fi
    sbcl --script asm2hdl.lisp -g -s "$DUMP" -t "$ARCH" -o "${GCOBJ}.v" -top "$BASE"
    if [[ "$ILP" -eq 1 ]]; then
      "$C2HDLC" --opt --mem-base "0x${DATA_BASE_HEX}" -g -s "$DUMP" -t "$ARCH" -o "${GCOBJ}.ilp.v" -top "$BASE" || exit 1
      mv "${GCOBJ}.ilp.v" "${GCOBJ}.v"
    fi
done
