/*
 * c2hdl.c -- RISC-V objdump to Mealy FSM and parallel superstate HDL.
 *
 * Default output uses basic-block superstates.  --no-opt preserves the
 * original one-instruction-per-state machine for differential regression.
 * Only ISO C99 and the C standard library are required.
 */
#include <ctype.h>
#include <stdarg.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#define LINE_CAP 4096
#define OP_CAP 24
#define ARG_CAP 64
#define MAX_ARGS 8
#define BODY_CAP 256
#define REG_COUNT 31
#define PROBE_NAME_CAP 256
#define OPT1_EXPR_CAP 8192
#define MSP_REG_COUNT 21
#define MSP_OPERAND_MAX 2
/* Extra microsteps beyond the head: read source + read destination + store. */
#define MSP_MAX_SUBSTEPS 15
#define ARM_REG_COUNT 15
/* Reserved range for the internal states that perform the store half of a
 * memory-to-memory move.  They live above the image so they cannot collide with
 * a real instruction address. */
#define MSP_STEP_PC_BIAS 0x80000000u

#define INS_MEMORY 1u
#define INS_CONTROL 2u
#define INS_LINK 4u

typedef struct {
    char *s;
    size_t len;
    size_t cap;
} StrBuf;

typedef enum {
    MSP_OPERAND_NONE = 0, MSP_OPERAND_REGISTER, MSP_OPERAND_IMMEDIATE,
    MSP_OPERAND_INDIRECT, MSP_OPERAND_INDIRECT_AUTO, MSP_OPERAND_INDEXED,
    MSP_OPERAND_ABSOLUTE,
    /* A bare symbol/address operand ("mov table, r12"): objdump prints the
     * encoded displacement, and the resolved absolute address lives in the
     * trailing ";PC rel. 0x...." comment. */
    MSP_OPERAND_SYMBOLIC
} MspOperandKind;

typedef struct {
    MspOperandKind kind;
    int reg;
    char reg_name[ARG_CAP];
    long long value;
    int has_value;
    uint32_t address;
    int has_address;
    char text[ARG_CAP];
} MspOperand;

/* One extra microstep of an architectural PC: a single memory transaction plus
 * the register/flag effect that runs when it completes.  A memory-to-memory
 * move, a memory-destination ALU form and a two-memory add all expand into a
 * head state plus these, so no FSM state ever owns two transactions. */
typedef struct {
    int write;                  /* 1 = store, 0 = load */
    int size;                   /* memory 'size' code */
    char of[ARG_CAP];
    char base[ARG_CAP];
    char rd[ARG_CAP];           /* load destination, empty -> msp_ld */
    char wdata[ARG_CAP];        /* store data, empty -> msp_tmp */
    char effect[BODY_CAP];      /* statements run when the transfer completes */
    char custom[BODY_CAP * 3];  /* target-specific full body override */
    /* The final substep redirects pc from the register named in rd (the
     * MSP430 call through a memory operand) instead of falling through. */
    int pc_load;
} MspSubstep;

typedef struct {
    uint32_t pc;
    uint32_t next_pc;
    uint32_t target;
    int has_target;
    unsigned flags;
    int leader;
    char op[OP_CAP];
    char arg[MAX_ARGS][ARG_CAP];
    int argc;
    char *body;
    int mem_load;
    int mem_write;
    int mem_size;
    char mem_rd[ARG_CAP];
    char mem_of[ARG_CAP];
    char mem_base[ARG_CAP];
    char mem_expr[ARG_CAP];
    /* The objdump trailing comment.  MSP430 carries the resolved absolute branch
     * target here (";abs 0x21a"), which normalize_args() would drop. */
    char comment[ARG_CAP];
    /* A store source that is not a register, e.g. MSP430 "mov #imm, dst". */
    char mem_wdata[ARG_CAP];
    /* A pure register side effect completing with the transfer, such as an @Rn+
     * pointer update.  Built once so both emitter paths agree. */
    char mem_after[BODY_CAP];
    MspOperand msp_ops[MSP_OPERAND_MAX];
    int msp_argc;
    /* Extra microsteps of this architectural PC; the head's own transfer is
     * item->body.  They become further arms selected by msp_step, so the dense
     * state table still maps one PC to one instruction. */
    MspSubstep substep[MSP_MAX_SUBSTEPS];
    int substep_count;
    /* The store half is emitted as its own FSM state but keeps the parent's
     * architectural PC, so the dense state table never maps one PC to two
     * instructions.  These fields link the pair. */
    int is_second_step;
    int substep_index;      /* 1-based index of this extra substep */
    uint32_t parent_pc;
    /* Successor architectural address of a paired step.  Its pc carries the
     * reserved bias, so the delta cannot be recovered by subtraction. */
    uint32_t successor_pc;
    /* Byte length of this instruction.  A call must push the architectural
     * fallthrough address, and lowering runs before next_pc is assigned. */
    uint32_t length;
    /* ARM deferred-lowering raw operand text (objdump text after the mnemonic)
     * and whether --opt may fold this instruction into a blocking chain. */
    char raw[256];
    int arm_mergeable;
    /* ARM: a flag-free unconditional data-processing instruction whose whole
     * effect is one register write is also a plain assignment for --opt1.
     * NULL for anything else (flag writers, memory, control, shifter forms). */
    char *opt1_rhs;
    int opt1_rd;
} Instruction;

typedef struct {
    uint32_t start;
    uint32_t end;
    int reg;
} CLocation;

typedef struct {
    char *function_name;
    char *name;
    char probe_name[PROBE_NAME_CAP];
    uint32_t location_offset;
    int has_location_list;
    CLocation *locations;
    size_t location_count;
    size_t location_cap;
} CVariable;

typedef struct {
    const char *input;
    const char *output;
    const char *tb;
    const char *debug_info;
    const char *init_mem;
    const char *top;
    const char *cpu;
    const char *clk;
    const char *rstb;
    const char *setb;
    const char *idle;
    const char *pc;
    uint32_t mem_base;
    int debug;
    int optimize;
    int opt1;
    int axi;
    int has_entry_pc;
    uint32_t entry_pc;
} Config;

/* Target description.  Everything that used to be a hardwired RISC-V constant
 * now reads from the selected spec, so the RISC-V initializers below reproduce
 * the previous single-target behaviour exactly. */
typedef enum {
    TARGET_RV32E, TARGET_RV32EM, TARGET_RV32I, TARGET_RV32IM, TARGET_RV64I,
    TARGET_MSP430, TARGET_ARM
} TargetId;

typedef struct {
    TargetId id;
    const char *name;
    const char *display;
    int data_bits;
    int data_msb;
    int reg_count;
    const char *const *reg_names;
    const char *const *reg_aliases;
    const char *const *dwarf_registers;
    int zero_register;
    int entry_register;
    int stack_register;
    int argument_register;
    int link_register;
    int sentinel_step;
    int flag_bits;
    int supports_axi;
} TargetSpec;

static const char *const rv_reg_names[REG_COUNT] = {
    "ra", "sp", "gp", "tp", "t0", "t1", "t2", "t3",
    "t4", "t5", "t6", "s0", "s1", "s2", "s3", "s4",
    "s5", "s6", "s7", "s8", "s9", "s10", "s11", "a0",
    "a1", "a2", "a3", "a4", "a5", "a6", "a7"
};

static const char *const rv_no_alias[REG_COUNT] = {
    "", "", "", "", "", "", "", "", "", "", "", "",
    "", "", "", "", "", "", "", "", "", "", "", "",
    "", "", "", "", "", "", ""
};

static const char *const rv_dwarf_registers[32] = {
    "zero", "ra", "sp", "gp", "tp", "t0", "t1", "t2",
    "s0", "s1", "a0", "a1", "a2", "a3", "a4", "a5",
    "a6", "a7", "s2", "s3", "s4", "s5", "s6", "s7",
    "s8", "s9", "s10", "s11", "t3", "t4", "t5", "t6"
};

/* MSP430: 16-bit data over byte-incrementing addresses.  r0 is the program
 * counter and r1 the stack pointer; r2/r3 are the status register and the
 * constant generator, which objdump never names as real operands.  msp_ret,
 * msp_tmp, msp_ld and msp_entry are internal carriers, not architectural
 * registers, so GCC never emits them. */
static const char *const msp430_reg_names[MSP_REG_COUNT] = {
    "r0", "r1", "r2", "r3",
    "r4", "r5", "r6", "r7", "r8", "r9", "r10", "r11",
    "r12", "r13", "r14", "r15",
    "msp_ret", "msp_tmp", "msp_ld", "msp_entry", "msp_sum"
};

static const char *const msp430_no_alias[MSP_REG_COUNT] = {
    "", "", "", "", "", "", "", "", "", "", "", "",
    "", "", "", "", "", "", "", "", ""
};

/* ARMv4T A32: r0..r12 are general, r13 the stack pointer, r14 the link
 * register and r15 the program counter.  objdump may spell r10-r12 as ip, sl
 * or fp. */
static const char *const arm_reg_names[ARM_REG_COUNT] = {
    "r0", "r1", "r2", "r3", "r4", "r5", "r6", "r7",
    "r8", "r9", "r10", "r11", "r12", "r13", "r14"
};

static const char *const arm_reg_aliases[ARM_REG_COUNT] = {
    "", "", "", "", "", "", "", "",
    "sb", "", "sl", "fp", "ip", "sp", "lr"
};

/* r15 is the architectural PC, which the generated module already exposes as
 * the state register, so it is deliberately outside the general register file. */
static int arm_register_index(const char *name);

static Instruction *ins;
static size_t ins_count;
static size_t ins_cap;
static uint32_t *labels;
static size_t label_count;
static size_t label_cap;
static const TargetSpec *tgt;
static int reg_used[32];
static int msb = 31;
static int unmapped_count;
static size_t scheduled_groups;
/* Set when --opt is used for MSP430: the state machine keeps `pc` as the state
 * register and merges pure instruction runs instead of using dense mealy_state
 * numbering (which MSP430's in-body pc handshakes do not fit). */
static int msp_optimize;
static uint32_t *opt1_live_out;
static uint32_t *opt1_exact_masks;
static uint32_t opt1_probe_mask;
static unsigned long opt1_forwarded;
static unsigned long opt1_eliminated;
static unsigned long opt1_changed_regions;
/* Literal pools parsed from ARM .word directives, keyed by address. */
typedef struct {
    uint32_t address;
    uint32_t value;
} LiteralEntry;
static LiteralEntry *arm_literals;
static size_t arm_literal_count;
static size_t arm_literal_cap;
static CVariable *c_variables;
static size_t c_variable_count;
static size_t c_variable_cap;

static const char *const *reg_names = rv_reg_names;

static void die(const char *message)
{
    fprintf(stderr, "c2hdl: %s\n", message);
    exit(1);
}

static void *xmalloc(size_t size)
{
    void *p = malloc(size);
    if (!p)
        die("out of memory");
    return p;
}

static void *xcalloc(size_t count, size_t size)
{
    void *p = calloc(count, size);
    if (!p)
        die("out of memory");
    return p;
}

static void *xrealloc(void *old, size_t size)
{
    void *p = realloc(old, size);
    if (!p)
        die("out of memory");
    return p;
}

static char *xstrdup(const char *s)
{
    size_t n = strlen(s) + 1;
    char *copy = xmalloc(n);
    memcpy(copy, s, n);
    return copy;
}

static void copy_string(char *dst, size_t cap, const char *src)
{
    size_t n = strlen(src);
    if (n >= cap) {
        fprintf(stderr, "c2hdl: token too long: %s\n", src);
        exit(1);
    }
    memcpy(dst, src, n + 1);
}

/* Copy [start, end) into a freshly allocated NUL-terminated string. */
static char *strndup_span(const char *start, const char *end)
{
    size_t length = (size_t)(end > start ? end - start : 0);
    char *out = xmalloc(length + 1);
    memcpy(out, start, length);
    out[length] = '\0';
    return out;
}

static char *trim(char *s)
{
    char *end;
    while (isspace((unsigned char)*s))
        ++s;
    end = s + strlen(s);
    while (end > s && isspace((unsigned char)end[-1]))
        --end;
    *end = '\0';
    return s;
}

static void sb_init(StrBuf *b)
{
    b->cap = BODY_CAP;
    b->len = 0;
    b->s = xmalloc(b->cap);
    b->s[0] = '\0';
}

static void sb_reserve(StrBuf *b, size_t extra)
{
    size_t need = b->len + extra + 1;
    if (need > b->cap) {
        while (b->cap < need)
            b->cap *= 2;
        b->s = xrealloc(b->s, b->cap);
    }
}

static void sb_printf(StrBuf *b, const char *fmt, ...)
{
    va_list ap;
    va_list copy;
    int n;
    va_start(ap, fmt);
    va_copy(copy, ap);
    n = vsnprintf(NULL, 0, fmt, copy);
    va_end(copy);
    if (n < 0)
        die("string formatting failed");
    sb_reserve(b, (size_t)n);
    (void)vsnprintf(b->s + b->len, b->cap - b->len, fmt, ap);
    va_end(ap);
    b->len += (size_t)n;
}

static int parse_integer(const char *s, long long *value)
{
    char *end;
    long long v;
    if (!s || !*s)
        return 0;
    v = strtoll(s, &end, 0);
    if (*end != '\0')
        return 0;
    *value = v;
    return 1;
}

static int streq(const char *a, const char *b)
{
    return strcmp(a, b) == 0;
}

static int op_in(const char *op, const char *const *list)
{
    size_t i;
    for (i = 0; list[i]; ++i)
        if (streq(op, list[i]))
            return 1;
    return 0;
}

static int arm_register_index(const char *name)
{
    int i;
    if (streq(name, "pc") || streq(name, "r15"))
        return 15;
    for (i = 0; i < ARM_REG_COUNT; ++i) {
        if (streq(name, arm_reg_names[i]) ||
            (arm_reg_aliases[i][0] && streq(name, arm_reg_aliases[i])))
            return i;
    }
    return -1;
}

/* One spec per accepted RISC-V name.  The 32E members share the register
 * layout; only the register_index() subset check and the rv64i data width
 * differ.  These initializers are the exact values that used to be hardwired. */
#define RV_SPEC(ID, NAME, MSB) \
    { ID, NAME, "RISC-V " NAME, MSB + 1, MSB, REG_COUNT, \
      rv_reg_names, rv_no_alias, rv_dwarf_registers, \
      0, 0, 1, 23, 0, 4, 0, 1 }

static const TargetSpec spec_rv32e  = RV_SPEC(TARGET_RV32E,  "rv32e",  31);
static const TargetSpec spec_rv32em = RV_SPEC(TARGET_RV32EM, "rv32em", 31);
static const TargetSpec spec_rv32i  = RV_SPEC(TARGET_RV32I,  "rv32i",  31);
static const TargetSpec spec_rv32im = RV_SPEC(TARGET_RV32IM, "rv32im", 31);
static const TargetSpec spec_rv64i  = RV_SPEC(TARGET_RV64I,  "rv64i",  63);

/* msp_ret carries a popped return address, msp_tmp the ALU result, msp_ld a
 * fused memory operand, msp_entry the return sentinel and msp_sum the loaded
 * destination of a two-memory ALU; none is an architectural register.  The
 * entry register is named explicitly rather than derived from the register
 * count, so adding another carrier cannot silently move it. */
#define MSP_ENTRY_REG 19

static const TargetSpec spec_msp430 = {
    TARGET_MSP430, "msp430", "MSP430 baseline", 16, 15, MSP_REG_COUNT,
    msp430_reg_names, msp430_no_alias, NULL,
    -1, MSP_ENTRY_REG, 1, -1, -1, 2, 4, 1
};

static const TargetSpec spec_arm = {
    TARGET_ARM, "arm", "ARMv4T A32", 32, 31, ARM_REG_COUNT,
    arm_reg_names, arm_reg_aliases, NULL,
    -1, 14, 13, -1, 14, 4, 4, 1
};

static int select_target(const char *name)
{
    const TargetSpec *spec;
    if (streq(name, "rv32e"))       spec = &spec_rv32e;
    else if (streq(name, "rv32em")) spec = &spec_rv32em;
    else if (streq(name, "rv32i"))  spec = &spec_rv32i;
    else if (streq(name, "rv32im")) spec = &spec_rv32im;
    else if (streq(name, "rv64i"))  spec = &spec_rv64i;
    else if (streq(name, "msp430")) spec = &spec_msp430;
    else if (streq(name, "arm") || streq(name, "armv4t-a32")) spec = &spec_arm;
    else                            return 0;
    tgt = spec;
    msb = spec->data_msb;
    reg_names = spec->reg_names;
    return 1;
}

static int target_is_riscv(void)
{
    return tgt && tgt->id >= TARGET_RV32E && tgt->id <= TARGET_RV64I;
}

static int target_is_msp430(void)
{
    return tgt && tgt->id == TARGET_MSP430;
}

static int target_is_arm(void)
{
    return tgt && tgt->id == TARGET_ARM;
}

/* "_init" only for MSP430: its r1/r10 pair makes the bare "<reg>0" form
 * ambiguous, while RISC-V keeps its historical names because the checked-in
 * example testbenches bind them. */
static const char *initial_suffix(void)
{
    return (target_is_msp430() || target_is_arm()) ? "_init" : "0";
}

static void emit_initial_port(FILE *out, const char *name)
{
    fprintf(out, "%s%s", name, initial_suffix());
}

/* Distance from the last instruction to the architectural sentinel.  MSP430
 * instructions are not a uniform length, so a hardwired +4 would be wrong. */
static int sentinel_step(void)
{
    return tgt && tgt->sentinel_step > 0 ? tgt->sentinel_step : 4;
}

static int reg_count(void)
{
    return tgt ? tgt->reg_count : REG_COUNT;
}

static int target_uses_e_register_subset(void)
{
    return tgt && (tgt->id == TARGET_RV32E || tgt->id == TARGET_RV32EM);
}

/* The optimized emitter merges straight-line instruction groups and gives each
 * group a dense `mealy_state`.  MSP430/ARM use the same dense scheduling under
 * --opt (selected by `msp_optimize`); in --no-opt they keep the flat pc-valued
 * state register, where `pc` itself is the case selector. */
static int use_optimized(const Config *cfg)
{
    if (!cfg->optimize)
        return 0;
    if (target_is_msp430() || target_is_arm())
        return msp_optimize;
    return 1;
}

static int target_has_flags(void)
{
    return tgt && tgt->flag_bits > 0;
}

static int entry_register_index(void)
{
    return tgt && tgt->entry_register >= 0 ? tgt->entry_register : 0;
}

static int register_index(const char *name)
{
    int i;
    int limit = reg_count();
    if (target_is_arm())
        return arm_register_index(name);
    for (i = 0; i < limit; ++i) {
        const char *alias = tgt ? tgt->reg_aliases[i] : "";
        if (streq(name, reg_names[i]) || (alias && *alias && streq(name, alias))) {
            if (target_uses_e_register_subset() &&
                ((i >= 7 && i <= 10) || (i >= 13 && i <= 22) || i >= 29))
                return -1;
            return i;
        }
    }
    return -1;
}

static void mark_register(const char *name)
{
    int index = register_index(name);
    if (index >= 0)
        reg_used[index] = 1;
}

static int is_hex(char c)
{
    return isdigit((unsigned char)c) || (c >= 'a' && c <= 'f') || (c >= 'A' && c <= 'F');
}

static int parse_label_address(const char *line, uint32_t *address)
{
    const char *p = line;
    char *end;
    unsigned long value;
    if (p[0] == '0' && p[1] == 'x')
        p += 2;
    if (!is_hex(*p))
        return 0;
    value = strtoul(p, &end, 16);
    while (isspace((unsigned char)*end))
        ++end;
    if (*end != '<')
        return 0;
    *address = (uint32_t)value;
    return 1;
}

static int parse_instruction_address(const char *line, const char **after, uint32_t *address)
{
    const char *p = line;
    char *end;
    unsigned long value;
    if (!is_hex(*p))
        return 0;
    value = strtoul(p, &end, 16);
    if (*end != ':')
        return 0;
    *address = (uint32_t)value;
    *after = end + 1;
    return 1;
}

static int direct_control_op(const char *op)
{
    static const char *const names[] = {
        "jal", "j", "b", "beqz", "bnez", "bltz", "bgez", "blez", "bgtz",
        "beq", "bne", "blt", "bge", "ble", "bgt", "bltu", "bgeu", "bleu", "bgtu", NULL
    };
    return op_in(op, names);
}

static void normalize_args(Instruction *item, char *text)
{
    char *p;
    char *token;
    int preserve_control_tokens = direct_control_op(item->op);
    for (p = text; *p; ++p) {
        if (*p == ',' || *p == '(' || *p == ')')
            *p = ' ';
    }
    item->argc = 0;
    token = strtok(text, " \t\r\n");
    while (token && item->argc < MAX_ARGS) {
        long long value;
        /* Objdump appends <symbol> annotations after the numeric operands. */
        if (token[0] == '#' || token[0] == '<')
            break;
        if (streq(token, "fp"))
            token = (char *)"s0";
        if (parse_integer(token, &value) && !preserve_control_tokens)
            (void)snprintf(item->arg[item->argc], ARG_CAP, "%lld", value);
        else
            copy_string(item->arg[item->argc], ARG_CAP, token);
        ++item->argc;
        token = strtok(NULL, " \t\r\n");
    }
}

static const char *arg_at(const Instruction *item, int index)
{
    return index < item->argc ? item->arg[index] : "";
}

static void add_label(uint32_t address)
{
    if (label_count == label_cap) {
        label_cap = label_cap ? label_cap * 2 : 32;
        labels = xrealloc(labels, label_cap * sizeof(*labels));
    }
    labels[label_count++] = address;
}

static Instruction *add_instruction(uint32_t pc)
{
    Instruction *item;
    if (ins_count == ins_cap) {
        ins_cap = ins_cap ? ins_cap * 2 : 128;
        ins = xrealloc(ins, ins_cap * sizeof(*ins));
    }
    item = &ins[ins_count++];
    memset(item, 0, sizeof(*item));
    item->pc = pc;
    return item;
}

static void memory_body(Instruction *item, const char *rd, const char *of,
                        const char *base, int load, int size, const char *expr)
{
    StrBuf b;
    item->flags |= INS_MEMORY;
    item->mem_load = load;
    item->mem_write = !load;
    item->mem_size = size;
    copy_string(item->mem_rd, ARG_CAP, rd);
    copy_string(item->mem_of, ARG_CAP, of);
    copy_string(item->mem_base, ARG_CAP, base);
    copy_string(item->mem_expr, ARG_CAP, expr ? expr : "");
    sb_init(&b);
    sb_printf(&b, "if(!valid) begin addr = $signed(%s) + $signed(%s); valid <= 1; write <= %d; size <= %d; ",
              of, base, !load, size);
    if (!load) {
        if (item->mem_wdata[0])
            sb_printf(&b, "wdata <= %s; ", item->mem_wdata);
        else
            sb_printf(&b, "wdata <= %s%s; ", rd,
                      size == 2 ? "" : size == 1 ? "[15:0]" : "[7:0]");
    }
    sb_printf(&b, "pc <= pc; end else if(valid && !ready) begin pc <= pc; end ");
    sb_printf(&b, "else if(valid && ready) begin valid <= 0; end");
    if (load)
        sb_printf(&b, " if(ready) %s <= %s;", rd, expr);
    item->body = b.s;
}

static void simple_body(Instruction *item, const char *fmt,
                        const char *a, const char *b, const char *c)
{
    StrBuf body;
    sb_init(&body);
    sb_printf(&body, fmt, a, b, c);
    item->body = body.s;
}

static int parse_hex_address(const char *text, uint32_t *value)
{
    const char *p = text;
    char *end;
    unsigned long parsed;
    if (p[0] == '0' && p[1] == 'x')
        p += 2;
    if (!*p)
        return 0;
    while (is_hex((unsigned char)*p))
        ++p;
    if (*p)
        return 0;
    parsed = strtoul(text, &end, 0);
    if (text[0] == '0' && text[1] == 'x') {
        *value = (uint32_t)parsed;
        return 1;
    }
    parsed = strtoul(text, &end, 16);
    if (*end)
        return 0;
    *value = (uint32_t)parsed;
    return 1;
}

static void set_target(Instruction *item, const char *text)
{
    uint32_t value;
    /* Objdump control-flow targets are hexadecimal even without a 0x prefix. */
    if (parse_hex_address(text, &value)) {
        item->target = value;
        item->has_target = 1;
    } else {
        fprintf(stderr, "c2hdl: invalid direct target at %08X: %s %s\n",
                item->pc, item->op, text);
        exit(1);
    }
}

static const char *target_literal(const Instruction *item, const char *fallback,
                                  char buffer[32])
{
    if (item->has_target) {
        (void)snprintf(buffer, 32, "'h%X", item->target);
        return buffer;
    }
    return fallback;
}

/* --------------------------------------------------------------- MSP430
 * Objdump prints MSP430 two-operand instructions as
 *
 *     20c:  add  @r14+,  r12   ;
 *
 * with a trailing comment carrying the resolved absolute target for branches
 * (";abs 0x21a"), the immediate value (";#0x0292") or the constant-generator
 * hint (";r3 As==11").  Because '#' introduces a genuine immediate operand here,
 * normalize_args() -- which treats '#' as the start of an objdump comment --
 * must not be reused for this target.
 * --------------------------------------------------------------------- */
static void msp_unsupported(const Instruction *item, const char *reason)
{
    if (item)
        fprintf(stderr, "c2hdl: unsupported MSP430 instruction at %04X: %s -- %s\n",
                item->pc, item->op, reason);
    else
        fprintf(stderr, "c2hdl: unsupported MSP430 operand -- %s\n", reason);
    exit(1);
}

static void msp_parse_number(const char *text, long long *value, int *ok)
{
    char *end;
    long long parsed;
    *ok = 0;
    parsed = strtoll(text, &end, 0);
    if (end != text && *end == '\0') {
        *value = parsed;
        *ok = 1;
    }
}

static void msp_take_operand(const char **cursor, const char *end,
                             MspOperand *out)
{
    const char *p;
    const char *start;
    memset(out, 0, sizeof(*out));
    p = *cursor;
    while (p < end && isspace((unsigned char)*p))
        ++p;
    start = p;
    if (p >= end) {
        out->kind = MSP_OPERAND_NONE;
        return;
    }
    if (*p == '$') {
        /* Relative notation such as "$+4"; the resolved absolute target is in
         * the trailing comment, so this token carries no operand information. */
        while (p < end && (isalnum((unsigned char)*p) || *p == '+' || *p == '-'))
            ++p;
        if (p == start)
            ++p;
        copy_string(out->text, ARG_CAP, strndup_span(start, p));
        out->kind = MSP_OPERAND_NONE;
        *cursor = p;
        return;
    }
    if (*p == '#') {
        ++p;
        while (p < end && (isalnum((unsigned char)*p) || *p == '-'))
            ++p;
        copy_string(out->text, ARG_CAP, strndup_span(start, p));
        out->kind = MSP_OPERAND_IMMEDIATE;
        msp_parse_number(out->text + 1, &out->value, &out->has_value);
        *cursor = p;
        return;
    }
    if (*p == '@') {
        const char *reg_start;
        const char *reg_stop;
        ++p;
        reg_start = p;
        while (p < end && isalnum((unsigned char)*p))
            ++p;
        reg_stop = p;
        if (p < end && *p == '+') {
            out->kind = MSP_OPERAND_INDIRECT_AUTO;
            ++p;
        } else {
            out->kind = MSP_OPERAND_INDIRECT;
        }
        copy_string(out->text, ARG_CAP, strndup_span(start, p));
        /* reg_name holds only the register; the auto-increment '+' is part of
         * out->kind, so leaving it in the name would emit "r14+" as an lvalue. */
        copy_string(out->reg_name, ARG_CAP, strndup_span(reg_start, reg_stop));
        out->reg = register_index(out->reg_name);
        *cursor = p;
        return;
    }
    if (*p == '&') {
        ++p;
        while (p < end && (isalnum((unsigned char)*p) || *p == '_'))
            ++p;
        copy_string(out->text, ARG_CAP, strndup_span(start, p));
        out->kind = MSP_OPERAND_ABSOLUTE;
        msp_parse_number(out->text + 1, &out->value, &out->has_value);
        if (out->has_value) {
            out->address = (uint32_t)out->value;
            out->has_address = 1;
        }
        *cursor = p;
        return;
    }
    /* A displacement may be negative: objdump writes a stack slot below the
     * frame pointer as "-8(r13)".  The sign is part of the offset token. */
    if (p < end && (*p == '-' || *p == '+'))
        ++p;
    while (p < end && (isalnum((unsigned char)*p) || *p == '_' || *p == '.'))
        ++p;
    if (p < end && *p == '(') {
        const char *open = p++;
        const char *reg_start;
        const char *reg_end;
        copy_string(out->text, ARG_CAP, strndup_span(start, open));
        out->kind = MSP_OPERAND_INDEXED;
        reg_start = p;
        while (p < end && isalnum((unsigned char)*p))
            ++p;
        reg_end = p;
        if (p < end && *p == ')')
            ++p;
        copy_string(out->reg_name, ARG_CAP, strndup_span(reg_start, reg_end));
        out->reg = register_index(out->reg_name);
        msp_parse_number(out->text, &out->value, &out->has_value);
        *cursor = p;
        return;
    }
    if (p == start)
        ++p;
    copy_string(out->text, ARG_CAP, strndup_span(start, p));
    out->reg = register_index(out->text);
    if (out->reg >= 0) {
        out->kind = MSP_OPERAND_REGISTER;
    } else {
        /* A bare operand is a PC-relative reference: objdump prints the
         * encoded displacement here and the resolved effective address in the
         * trailing ";PC rel. 0x...." comment, which is applied later. */
        out->kind = MSP_OPERAND_SYMBOLIC;
        msp_parse_number(out->text, &out->value, &out->has_value);
    }
    *cursor = p;
}

/* objdump prints a PC-relative operand as its encoded displacement
 * ("mov 0x02fe, r12") and resolves it in the comment (";PC rel. 0x0300").  The
 * displacement alone addresses the instruction stream, so a bare operand is
 * only usable together with that comment.  Both operands can be PC-relative and
 * the comment lists them in operand order; an emulated instruction says "PC
 * rel. abs addr 0x0300" instead.  When the two lists disagree the operands are
 * left as printed and the normal unsupported-operand diagnostics apply. */
static void msp_resolve_pc_relative(Instruction *item)
{
    const char *p = item->comment;
    int printed = 0;
    int mentioned = 0;
    int i;
    for (i = 0; i < item->msp_argc; ++i)
        if (item->msp_ops[i].kind == MSP_OPERAND_SYMBOLIC)
            ++printed;
    for (p = item->comment; (p = strstr(p, "PC rel.")) != NULL; p += 8)
        ++mentioned;
    if (!printed || printed != mentioned)
        return;
    p = item->comment;
    for (i = 0; i < item->msp_argc; ++i) {
        MspOperand *op = &item->msp_ops[i];
        const char *hex;
        char *end;
        unsigned long value;
        if (op->kind != MSP_OPERAND_SYMBOLIC)
            continue;
        p = strstr(p, "PC rel.");
        hex = p + strlen("PC rel.");
        while (*hex && !(hex[0] == '0' && (hex[1] == 'x' || hex[1] == 'X')))
            ++hex;
        if (!hex[0])
            return;
        value = strtoul(hex, &end, 16);
        if (end == hex || (*end && *end != ',' && !isspace((unsigned char)*end)))
            return; /* an unresolved "0x05lx" placeholder: keep it unsupported */
        op->address = (uint32_t)value;
        op->has_address = 1;
        op->value = (long long)value;
        op->has_value = 1;
        p = end;
    }
}

static void parse_msp430_operands(Instruction *item, char *text)
{
    const char *cursor = text;
    const char *end = cursor + strlen(cursor);
    int index;
    item->msp_argc = 0;
    for (index = 0; index < MSP_OPERAND_MAX; ++index) {
        MspOperand *out = &item->msp_ops[index];
        const char *before = cursor;
        while (cursor < end && (*cursor == ',' || isspace((unsigned char)*cursor)))
            ++cursor;
        if (cursor >= end)
            break;
        msp_take_operand(&cursor, end, out);
        if (cursor == before)
            ++cursor;
        if (out->kind == MSP_OPERAND_NONE) {
            --index;
            continue;
        }
        ++item->msp_argc;
    }
    item->arg[0][0] = '\0';
    for (index = 0; index < item->msp_argc; ++index) {
        if (index != 0)
            strncat(item->arg[0], ",", ARG_CAP - strlen(item->arg[0]) - 1);
        strncat(item->arg[0], item->msp_ops[index].text,
                ARG_CAP - strlen(item->arg[0]) - 1);
    }
}

static void msp_mark_operands(const Instruction *item)
{
    int i;
    for (i = 0; i < item->msp_argc; ++i) {
        const MspOperand *op = &item->msp_ops[i];
        if (op->reg_name[0])
            mark_register(op->reg_name);
        if (op->kind == MSP_OPERAND_REGISTER || op->kind == MSP_OPERAND_INDEXED)
            mark_register(op->text);
    }
}

static void msp_mark_internal(const char *name)
{
    mark_register(name);
}

static int msp_operand_is_memory(const MspOperand *op)
{
    return op->kind == MSP_OPERAND_INDIRECT ||
           op->kind == MSP_OPERAND_INDIRECT_AUTO ||
           op->kind == MSP_OPERAND_INDEXED ||
           op->kind == MSP_OPERAND_ABSOLUTE ||
           op->kind == MSP_OPERAND_SYMBOLIC;
}

static const char *msp_stack_register(void)
{
    return tgt && tgt->stack_register >= 0 && tgt->stack_register < reg_count()
        ? reg_names[tgt->stack_register]
        : "r1";
}

static const char *msp_auto_step(const char *reg, int byte_form)
{
    /* SLAU445: @SP+ increments by 2 regardless of the .B/.W suffix, and PC
     * likewise.  Only the general registers step by the access width. */
    int index = register_index(reg);
    if (index == 0 || index == 1)
        return "2";
    return byte_form ? "1" : "2";
}

static void msp_effective_address(const MspOperand *op, char of[ARG_CAP],
                                  char base[ARG_CAP])
{
    const char *reg = op->reg_name[0] ? op->reg_name : "r0";
    switch (op->kind) {
    case MSP_OPERAND_INDIRECT:
    case MSP_OPERAND_INDIRECT_AUTO:
        copy_string(of, ARG_CAP, "0");
        copy_string(base, ARG_CAP, reg);
        break;
    case MSP_OPERAND_INDEXED:
        if (!op->has_value)
            msp_unsupported(NULL, "indexed operand without a numeric offset");
        (void)snprintf(of, ARG_CAP, "%d", (int)op->value);
        copy_string(base, ARG_CAP, reg);
        break;
    case MSP_OPERAND_ABSOLUTE:
    case MSP_OPERAND_SYMBOLIC:
        if (!op->has_address)
            msp_unsupported(NULL, op->kind == MSP_OPERAND_SYMBOLIC ?
                            "PC-relative operand with no resolved address in the disassembly comment" :
                            "absolute operand with an unresolved symbol");
        (void)snprintf(of, ARG_CAP, "%u", (unsigned)op->address);
        copy_string(base, ARG_CAP, "0");
        break;
    default:
        msp_unsupported(NULL, "operand is not a memory form");
        break;
    }
}

static void msp_memory_transfer(Instruction *item, const MspOperand *op,
                                int byte_form, int load, const char *reg_name)
{
    char of[ARG_CAP];
    char base[ARG_CAP];
    msp_effective_address(op, of, base);
    item->flags |= INS_MEMORY;
    item->mem_load = load;
    item->mem_write = !load;
    item->mem_size = byte_form ? 1 : 2;
    copy_string(item->mem_of, ARG_CAP, of);
    copy_string(item->mem_base, ARG_CAP, base);
    copy_string(item->mem_rd, ARG_CAP, reg_name);
    copy_string(item->mem_expr, ARG_CAP,
                byte_form ? "{{8{1'b0}},rdata_b}" : "rdata_w");
    item->mem_after[0] = '\0';
    mark_register(reg_name);
    mark_register(base);
    msp_mark_internal(reg_name);
}

static void msp_operand_expr(const Instruction *item, const MspOperand *op,
                             StrBuf *b)
{
    if (op->kind == MSP_OPERAND_IMMEDIATE) {
        long long value = op->has_value ? op->value : 0;
        sb_printf(b, "16'h%04X", (unsigned)(value & 0xFFFF));
    } else if (op->kind == MSP_OPERAND_REGISTER) {
        sb_printf(b, "%s", op->text);
    } else {
        msp_unsupported(item, "operand needs a register or immediate form");
    }
}

/* MSP430 condition codes.  A byte operation writes only the low byte of the
 * destination and clears the high byte, and its N/Z describe that byte, so the
 * width is a parameter here rather than something the caller post-hoc masks.
 *
 * The carry sum is widened to 17 bits before comparing: a plain 16-bit add
 * truncates and would make C permanently zero. */
/* Logical group: N and Z describe the result, V is cleared.  Unlike every
 * other architecture, MSP430 sets C from the logical result: C = 1 when the
 * result is not zero, C = 0 when it is.  GCC relies on this to build a sign
 * mask, e.g. "bit #0x8000, r13; subc r14, r14; inv r14" (TEST the sign bit,
 * carry = negative, then turn the carry into 0xffff).  Leaving C untouched
 * here made that sequence extend with zeros instead of ones. */
static void msp_flag_logical(StrBuf *b, const char *result, int byte_form)
{
    if (byte_form) {
        sb_printf(b, "sr_n <= %s[7]; ", result);
        sb_printf(b, "sr_z <= (%s[7:0] == 8'd0); ", result);
        sb_printf(b, "sr_c <= (%s[7:0] != 8'd0); ", result);
    } else {
        sb_printf(b, "sr_n <= %s[15]; ", result);
        sb_printf(b, "sr_z <= (%s == 16'd0); ", result);
        sb_printf(b, "sr_c <= (%s != 16'd0); ", result);
    }
    sb_printf(b, "sr_v <= 1'b0; ");
}

static void msp_flag_body_width(StrBuf *b, const char *result, const char *left,
                                const char *right, const char *right_byte,
                                const char *right_sign,
                                int subtraction, int byte_form,
                                const char *carry_in)
{
    int msb = byte_form ? 7 : 15;
    /* All four adder forms are one formula: add the (possibly inverted)
     * source to the destination with a carry-in.  SUB/CMP use carry-in 1,
     * SUBC/ADDC use the live carry.  The carry-out is the adder's bit 16 (bit
     * 8 for the byte form) rather than an unsigned compare, which could not
     * express SUBC's extra borrow. */
    const char *cin = carry_in ? carry_in : (subtraction ? "1'b1" : "1'b0");
    if (byte_form) {
        sb_printf(b, "sr_n <= %s[7]; ", result);
        sb_printf(b, "sr_z <= (%s[7:0] == 8'd0); ", result);
        if (subtraction)
            sb_printf(b, "sr_c <= ({1'b0,%s[7:0]} + {1'b0,~%s} + %s) > 9'h0ff; ",
                      left, right_byte, cin);
        else
            sb_printf(b, "sr_c <= ({1'b0,%s[7:0]} + {1'b0,%s} + %s) > 9'h0ff; ",
                      left, right_byte, cin);
        sb_printf(b, "sr_v <= (%s[7] != %s) && (%s[7] != %s[7]); ",
                  left, right_sign, left, result);
        return;
    }
    sb_printf(b, "sr_n <= %s[15]; ", result);
    sb_printf(b, "sr_z <= (%s == 16'd0); ", result);
    if (subtraction)
        sb_printf(b, "sr_c <= ({1'b0, %s} + {1'b0, ~%s} + %s) > 17'h0ffff; ",
                  left, right, cin);
    else
        sb_printf(b, "sr_c <= ({1'b0, %s} + {1'b0, %s} + %s) > 17'h0ffff; ",
                  left, right, cin);
    /* Addition overflows when both operands share a sign that the result does
     * not; subtraction when they differ and the result takes the source's
     * sign.  A shared formula would report 0x7FFF + 1 as no overflow. */
    sb_printf(b, "sr_v <= (%s[%d] %s %s) && (%s[%d] != %s[%d]); ",
              left, msb, subtraction ? "!=" : "==", right_sign,
              left, msb, result, msb);
}


static void msp_load_body(Instruction *item, int byte_form, const char *effect)
{
    StrBuf b;
    sb_init(&b);
    sb_printf(&b, "if(!valid) begin addr = $signed(%s) + $signed(%s); valid <= 1; write <= 0; size <= %d; ",
              item->mem_of, item->mem_base, byte_form ? 1 : 2);
    sb_printf(&b, "pc <= pc; end else if(valid && !ready) begin pc <= pc; end ");
    sb_printf(&b, "else if(valid && ready) begin valid <= 0; %s end", effect);
    if (item->mem_after[0])
        sb_printf(&b, " if(ready) begin %s end", item->mem_after);
    item->body = b.s;
}

static void msp_store_body(Instruction *item, int byte_form)
{
    StrBuf b;
    sb_init(&b);
    sb_printf(&b, "if(!valid) begin addr = $signed(%s) + $signed(%s); valid <= 1; write <= 1; size <= %d; ",
              item->mem_of, item->mem_base, byte_form ? 1 : 2);
    if (item->mem_wdata[0])
        sb_printf(&b, "wdata <= %s; ", item->mem_wdata);
    else
        sb_printf(&b, "wdata <= %s; ", item->mem_rd);
    sb_printf(&b, "pc <= pc; end else if(valid && !ready) begin pc <= pc; end ");
    sb_printf(&b, "else if(valid && ready) begin valid <= 0; end");
    if (item->mem_after[0])
        sb_printf(&b, " if(ready) begin %s end", item->mem_after);
    item->body = b.s;
}

static void msp_store_from_register(Instruction *item, const MspOperand *op,
                                    const char *reg_name, int byte_form)
{
    msp_memory_transfer(item, op, byte_form, 0, reg_name);
    item->mem_wdata[0] = '\0';
    if (op->kind == MSP_OPERAND_INDIRECT_AUTO)
        (void)snprintf(item->mem_after, sizeof(item->mem_after), "%s <= %s + %s;",
                       op->reg_name, op->reg_name, msp_auto_step(op->reg_name, byte_form));
    msp_store_body(item, byte_form);
}

static void msp_store_immediate(Instruction *item, const MspOperand *op,
                                const MspOperand *src, int byte_form)
{
    char wdata[ARG_CAP];
    msp_memory_transfer(item, op, byte_form, 0, "r0");
    (void)snprintf(wdata, sizeof(wdata), "16'h%04X",
                   (unsigned)(src->has_value ? src->value : 0) &
                   (byte_form ? 0xFFu : 0xFFFFu));
    copy_string(item->mem_wdata, ARG_CAP, wdata);
    msp_store_body(item, byte_form);
}

static int comment_absolute_target(const char *comment, const char **target)
{
    const char *p = comment;
    while (*p && !(isxdigit((unsigned char)*p) && p[1] == 'x'))
        ++p;
    if (!*p)
        return 0;
    *target = p;
    return 1;
}

static const char *const msp430_cc_names[] = {
    "jz", "jnz", "jn", "jge", "jl", "jc", "jnc", NULL
};

/* Append one extra microstep of this architectural PC. */
static void msp_add_substep(Instruction *item, int write, int size,
                            const char *of, const char *base,
                            const char *rd, const char *wdata,
                            const char *effect)
{
    MspSubstep *sub;
    if (item->substep_count >= MSP_MAX_SUBSTEPS)
        msp_unsupported(item, "more than two extra memory microsteps");
    sub = &item->substep[item->substep_count++];
    memset(sub, 0, sizeof(*sub));
    sub->write = write;
    sub->size = size;
    copy_string(sub->of, ARG_CAP, of);
    copy_string(sub->base, ARG_CAP, base);
    if (rd)
        copy_string(sub->rd, ARG_CAP, rd);
    if (wdata)
        copy_string(sub->wdata, ARG_CAP, wdata);
    copy_string(sub->effect, BODY_CAP, effect ? effect : "");
}

/* The store half of a read/modify/write pair: the same addressing mode as the
 * head, with the computed value in msp_tmp. */
static void msp_add_writeback(Instruction *item, const char *of, const char *base,
                              int byte_form)
{
    msp_add_substep(item, 1, byte_form ? 1 : 2, of, base, "", "msp_tmp", "");
}

static void translate_msp430(Instruction *item)
{
    const char *op = item->op;
    int byte_form = 0;
    size_t dot;
    char base_op[OP_CAP];
    MspOperand *src;
    MspOperand *dst;
    StrBuf b;
    StrBuf result;
    char literal_buf[32];
    int subtraction;
    int logical;

    copy_string(base_op, OP_CAP, op);
    dot = strlen(op);
    if (dot > 1 && op[dot - 2] == '.') {
        byte_form = streq(op + dot - 1, "b");
        if (streq(op + dot - 1, "w"))
            byte_form = 0;
        base_op[dot - 2] = '\0';
    }
    op = base_op;
    src = &item->msp_ops[0];
    dst = item->msp_argc >= 2 ? &item->msp_ops[1] : NULL;

    if (streq(op, "nop")) {
        item->body = xstrdup("");
        return;
    }
    /* ret, the branches, and the emulated status-register forms carry no
     * operand at all. */
    if (item->msp_argc < 1 && !streq(op, "ret") && !streq(op, "jmp") &&
        !op_in(op, msp430_cc_names) &&
        !op_in(op, (const char *const[]){"clrc", "setc", "clrn", "setn",
                                         "clrz", "setz", NULL}))
        msp_unsupported(item, "missing operands");
    if (item->msp_argc == 1)
        dst = src;

    if (streq(op, "ret")) {
        item->flags |= INS_CONTROL | INS_MEMORY;
        item->mem_load = 1;
        item->mem_write = 0;
        item->mem_size = 2;
        copy_string(item->mem_base, ARG_CAP, msp_stack_register());
        copy_string(item->mem_of, ARG_CAP, "0");
        copy_string(item->mem_rd, ARG_CAP, "msp_ret");
        copy_string(item->mem_expr, ARG_CAP, "rdata_w");
        msp_mark_internal("msp_ret");
        mark_register(msp_stack_register());
        sb_init(&b);
        sb_printf(&b, "if(!valid) begin addr = $signed(%s) + $signed(0); valid <= 1; write <= 0; size <= 2; ",
                  msp_stack_register());
        sb_printf(&b, "pc <= pc; end else if(valid && !ready) begin pc <= pc; end ");
        sb_printf(&b, "else if(valid && ready) begin valid <= 0; msp_ret = rdata_w; %s <= %s + 2; pc <= msp_ret; end",
                  msp_stack_register(), msp_stack_register());
        item->body = b.s;
        return;
    }
    if (streq(op, "push") || streq(op, "pop")) {
        int is_push = streq(op, "push");
        if (!src || src->kind != MSP_OPERAND_REGISTER)
            msp_unsupported(item, "push/pop needs a register operand");
        item->flags |= INS_MEMORY;
        item->mem_load = !is_push;
        item->mem_write = is_push;
        item->mem_size = byte_form ? 1 : 2;
        copy_string(item->mem_base, ARG_CAP, msp_stack_register());
        copy_string(item->mem_of, ARG_CAP, "0");
        copy_string(item->mem_rd, ARG_CAP, src->text);
        copy_string(item->mem_expr, ARG_CAP,
                    byte_form ? "{{8{1'b0}},rdata_b}" : "rdata_w");
        mark_register(msp_stack_register());
        mark_register(src->text);
        sb_init(&b);
        sb_printf(&b, "if(!valid) begin ");
        if (is_push)
            sb_printf(&b, "%s <= %s - 2; addr = $signed(%s) - $signed(2); ",
                      msp_stack_register(), msp_stack_register(),
                      msp_stack_register());
        else
            sb_printf(&b, "addr = $signed(%s); ", msp_stack_register());
        sb_printf(&b, "valid <= 1; write <= %d; size <= %d; ", is_push,
                  byte_form ? 1 : 2);
        if (is_push)
            /* PUSH.B stores only the low byte; the testbench RAM applies the
             * single-byte write from wdata[7:0]. */
            sb_printf(&b, "wdata <= %s%s%s; ", byte_form ? "{8'd0, " : "",
                      src->text, byte_form ? "[7:0]}" : "");
        sb_printf(&b, "pc <= pc; end else if(valid && !ready) begin pc <= pc; end ");
        sb_printf(&b, "else if(valid && ready) begin valid <= 0; ");
        if (!is_push)
            sb_printf(&b, "%s <= %s; %s <= %s + 2; ", src->text,
                      byte_form ? "{{8{1'b0}},rdata_b}" : "rdata_w",
                      msp_stack_register(), msp_stack_register());
        sb_printf(&b, "end");
        item->body = b.s;
        return;
    }
    if (streq(op, "clr")) {
        if (!dst || dst->kind != MSP_OPERAND_REGISTER)
            msp_unsupported(item, "clr needs a register destination");
        sb_init(&b);
        /* Both CLR and CLR.B write the whole register: the byte form clears the
         * high byte too. */
        sb_printf(&b, "%s <= 16'd0;", dst->text);
        item->body = b.s;
        return;
    }
    if (streq(op, "clrc") || streq(op, "clrn") || streq(op, "clrz") ||
        streq(op, "setc") || streq(op, "setn") || streq(op, "setz")) {
        /* The emulated status-register forms touch one condition bit and leave
         * everything else, including the destination register, alone. */
        sb_init(&b);
        if (streq(op, "clrc"))       sb_printf(&b, "sr_c <= 1'b0;");
        else if (streq(op, "setc"))  sb_printf(&b, "sr_c <= 1'b1;");
        else if (streq(op, "clrn"))  sb_printf(&b, "sr_n <= 1'b0;");
        else if (streq(op, "setn"))  sb_printf(&b, "sr_n <= 1'b1;");
        else if (streq(op, "clrz"))  sb_printf(&b, "sr_z <= 1'b0;");
        else                          sb_printf(&b, "sr_z <= 1'b1;");
        item->body = b.s;
        return;
    }
    if (streq(op, "inv")) {
        /* inv dst is "xor #0xffff, dst": it updates N/Z like xor and leaves
         * the carry and overflow bits untouched. */
        if (!dst || dst->kind != MSP_OPERAND_REGISTER)
            msp_unsupported(item, "inv needs a register destination");
        sb_init(&b);
        /* Verilog cannot bit-select a parenthesised expression, so the inverted
         * value goes through the carrier and the flags read that register. */
        sb_printf(&b, "msp_tmp = ~%s; ", dst->text);
        if (byte_form)
            sb_printf(&b, "%s <= {8'd0, msp_tmp[7:0]}; ", dst->text);
        else
            sb_printf(&b, "%s <= msp_tmp; ", dst->text);
        /* INV is "xor #0xffff, dst", and the logical group writes all four
         * flags: N, Z, V = 0 and C = (result != 0). */
        if (byte_form)
            sb_printf(&b, "sr_n <= msp_tmp[7]; sr_z <= (msp_tmp[7:0] == 8'd0); "
                          "sr_c <= (msp_tmp[7:0] != 8'd0); sr_v <= 1'b0;");
        else
            sb_printf(&b, "sr_n <= msp_tmp[15]; sr_z <= (msp_tmp == 16'd0); "
                          "sr_c <= (msp_tmp != 16'd0); sr_v <= 1'b0;");
        msp_mark_internal("msp_tmp");
        item->body = b.s;
        return;
    }
    if (streq(op, "sxt")) {
        if (!dst || dst->kind != MSP_OPERAND_REGISTER)
            msp_unsupported(item, "sxt needs a register destination");
        sb_init(&b);
        sb_printf(&b, "%s <= {{8{%s[7]}},%s[7:0]};", dst->text, dst->text, dst->text);
        item->body = b.s;
        return;
    }
    if (streq(op, "rla") || streq(op, "rra") ||
        streq(op, "rlc") || streq(op, "rrc")) {
        int left = op[1] == 'l';
        int through_carry = op[2] == 'c';
        const char *value;
        StrBuf eff;
        if (!dst || (! (dst->kind == MSP_OPERAND_REGISTER) &&
                     !msp_operand_is_memory(dst)))
            msp_unsupported(item, "rotate needs a register or memory operand");

        /* The rotated-out bit is read before the value is overwritten, and the
         * new value is computed in the carrier, so the arm is correct whether
         * the writes are blocking (optimized chain) or not (baseline).  The new
         * value consumes the *old* carry, so the carrier is computed before C
         * is overwritten. */
        sb_init(&eff);
        value = dst->kind == MSP_OPERAND_REGISTER ? dst->text : "msp_ld";
        if (left)
            /* RLA/RLC shift left: bit 15 rotates out into C, and the incoming
             * bit is 0 for RLA or the old carry for RLC. */
            sb_printf(&eff, "msp_tmp = { %s[14:0], %s }; ", value,
                      through_carry ? "sr_c" : "1'd0");
        else if (through_carry)
            /* RRC shifts right through the carry. */
            sb_printf(&eff, "msp_tmp = { sr_c, %s[15:1] }; ", value);
        else
            /* RRA is an *arithmetic* right shift: the sign bit is replicated,
             * it is not a zero-filled logical shift. */
            sb_printf(&eff, "msp_tmp = { %s[15], %s[15:1] }; ", value, value);
        sb_printf(&eff, "sr_c <= %s[%d]; ", value, left ? 15 : 0);
        sb_printf(&eff, "sr_n <= msp_tmp[15]; sr_z <= (msp_tmp == 16'd0);");
        msp_mark_internal("msp_tmp");

        if (dst->kind == MSP_OPERAND_REGISTER) {
            sb_init(&b);
            sb_printf(&b, "%s %s <= msp_tmp;", eff.s, dst->text);
            item->body = b.s;
            free(eff.s);
            return;
        }
        /* Memory operand: read it, rotate, write it back.  The compute runs in
         * the read's completion branch, so msp_tmp is already valid when the
         * writeback substep issues. */
        {
            char of[ARG_CAP];
            char base[ARG_CAP];
            msp_effective_address(dst, of, base);
            msp_memory_transfer(item, dst, byte_form, 1, "msp_ld");
            sb_init(&b);
            sb_printf(&b, "if(!valid) begin addr = $signed(%s) + $signed(%s); valid <= 1; write <= 0; size <= %d; pc <= pc; end ",
                      item->mem_of, item->mem_base, byte_form ? 1 : 2);
            sb_printf(&b, "else if(valid && !ready) begin pc <= pc; end ");
            sb_printf(&b, "else if(valid && ready) begin valid <= 0; msp_ld = rdata_w; %s ",
                      eff.s);
            sb_printf(&b, "msp_step <= 2'd1; end");
            item->body = b.s;
            msp_add_writeback(item, of, base, byte_form);
            msp_mark_internal("msp_ld");
            msp_mark_internal("msp_tmp");
            free(eff.s);
            return;
        }
    }
    if (streq(op, "inc") || streq(op, "dec") ||
        streq(op, "incd") || streq(op, "decd")) {
        int is_dec = op[0] == 'd'; /* "dec"/"decd", not "inc"/"incd" */
        int word_step = streq(op, "incd") || streq(op, "decd");
        const char *reg;
        if (dst && msp_operand_is_memory(dst)) {
            /* Memory-destination inc/dec reads the operand, adds or subtracts,
             * then writes it back: two memory transactions, so it is the same
             * read/store pairing as a memory-to-memory move. */
            char of[ARG_CAP];
            char base[ARG_CAP];
            msp_effective_address(dst, of, base);
            msp_memory_transfer(item, dst, byte_form, 1, "msp_ld");
            sb_init(&b);
            sb_printf(&b, "if(!valid) begin addr = $signed(%s) + $signed(%s); valid <= 1; write <= 0; size <= %d; pc <= pc; end ",
                      item->mem_of, item->mem_base, byte_form ? 1 : 2);
            sb_printf(&b, "else if(valid && !ready) begin pc <= pc; end ");
            sb_printf(&b, "else if(valid && ready) begin valid <= 0; msp_ld = rdata_w; ");
            sb_printf(&b, "msp_tmp = msp_ld %s %s; ", is_dec ? "-" : "+",
                      word_step ? "2" : "1");
            if (byte_form)
                sb_printf(&b, "msp_tmp = {8'd0, msp_tmp[7:0]}; ");
            sb_printf(&b, "sr_n <= msp_tmp[15]; sr_z <= (msp_tmp == 16'd0); ");
            if (is_dec) {
                sb_printf(&b, "sr_c <= ($unsigned(msp_ld) > 16'd%s); ",
                          word_step ? "2" : "1");
                sb_printf(&b, "sr_v <= (msp_ld[15] && !msp_tmp[15]); ");
            } else {
                sb_printf(&b, "sr_c <= 1'b1; ");
                sb_printf(&b, "sr_v <= (!msp_ld[15] && msp_tmp[15]); ");
            }
            sb_printf(&b, "msp_step <= 1; end");
            /* The store half is a separate microstep, so this state still owns
             * only the read transaction. */
            msp_add_writeback(item, of, base, byte_form);
            msp_mark_internal("msp_tmp");
            msp_mark_internal("msp_ld");
            item->body = b.s;
            return;
        }
        if (!dst || dst->kind != MSP_OPERAND_REGISTER)
            msp_unsupported(item, "inc/dec needs a register destination");
        reg = dst->text;
        sb_init(&b);
        /* N/Z describe the result, so the new value goes through the carrier
         * first: reading the register back after the write is wrong for a
         * blocking chain and, with a non-blocking write, reads the old value. */
        sb_printf(&b, "msp_tmp = %s %s %s; ", reg, is_dec ? "-" : "+",
                  word_step ? "2" : "1");
        /* Flags before the write: under --opt the destination assignment is
         * blocking, so afterwards <reg>[15] is the result, not the operand. */
        sb_printf(&b, "sr_n <= msp_tmp[15]; sr_z <= (msp_tmp == 16'd0); ");
        if (is_dec) {
            sb_printf(&b, "sr_c <= ($unsigned(%s) > 16'd%s); ", reg,
                      word_step ? "2" : "1");
            sb_printf(&b, "sr_v <= (%s[15] && !msp_tmp[15]); ", reg);
        } else {
            sb_printf(&b, "sr_c <= 1'b1; ");
            sb_printf(&b, "sr_v <= (!%s[15] && msp_tmp[15]); ", reg);
        }
        sb_printf(&b, "%s <= msp_tmp; ", reg);
        msp_mark_internal("msp_tmp");
        item->body = b.s;
        return;
    }
    if (streq(op, "mov")) {
        if (dst && dst->kind == MSP_OPERAND_REGISTER &&
            (src->kind == MSP_OPERAND_REGISTER || src->kind == MSP_OPERAND_IMMEDIATE)) {
            sb_init(&b);
            if (src->kind == MSP_OPERAND_IMMEDIATE)
                sb_printf(&b, "%s <= 16'h%04X;", dst->text,
                          (unsigned)(src->has_value ? src->value : 0) &
                          (byte_form ? 0xFFu : 0xFFFFu));
            else if (byte_form)
                /* MOV.B clears the destination's high byte. */
                sb_printf(&b, "%s <= {8'd0, %s[7:0]};", dst->text, src->text);
            else
                sb_printf(&b, "%s <= %s;", dst->text, src->text);
            item->body = b.s;
            return;
        }
        if (dst && dst->kind == MSP_OPERAND_REGISTER && msp_operand_is_memory(src)) {
            char effect[ARG_CAP * 2];
            msp_memory_transfer(item, src, byte_form, 1, "msp_ld");
            if (src->kind == MSP_OPERAND_INDIRECT_AUTO)
                (void)snprintf(item->mem_after, sizeof(item->mem_after),
                               "%s <= %s + %s;", src->reg_name, src->reg_name,
                               msp_auto_step(src->reg_name, byte_form));
            if (byte_form)
                (void)snprintf(effect, sizeof(effect), "%s <= {8'd0, rdata_b};",
                               dst->text);
            else
                (void)snprintf(effect, sizeof(effect), "%s <= rdata_w;", dst->text);
            msp_load_body(item, byte_form, effect);
            return;
        }
        if (src && src->kind == MSP_OPERAND_IMMEDIATE &&
            dst && msp_operand_is_memory(dst)) {
            msp_store_immediate(item, dst, src, byte_form);
            return;
        }
        if (src && src->kind == MSP_OPERAND_REGISTER &&
            dst && msp_operand_is_memory(dst)) {
            msp_store_from_register(item, dst, src->text, byte_form);
            return;
        }
        if (src && msp_operand_is_memory(src) && dst && msp_operand_is_memory(dst)) {
            /* Read into the carrier, then store from it.  Each half is its own
             * memory transaction, so neither state holds two of them, and both
             * still belong to this architectural PC. */
            char of[ARG_CAP];
            char base[ARG_CAP];
            msp_memory_transfer(item, src, byte_form, 1, "msp_ld");
            if (src->kind == MSP_OPERAND_INDIRECT_AUTO)
                (void)snprintf(item->mem_after, sizeof(item->mem_after),
                               "%s <= %s + %s;", src->reg_name, src->reg_name,
                               msp_auto_step(src->reg_name, byte_form));
            msp_effective_address(dst, of, base);
            /* The store half is its own microstep; the head only reads. */
            msp_add_writeback(item, of, base, byte_form);
            copy_string(item->substep[0].wdata, ARG_CAP, "msp_ld");
            sb_init(&b);
            sb_printf(&b, "if(!valid) begin addr = $signed(%s) + $signed(%s); valid <= 1; write <= 0; size <= %d; pc <= pc; end ",
                      item->mem_of, item->mem_base, byte_form ? 1 : 2);
            sb_printf(&b, "else if(valid && !ready) begin pc <= pc; end ");
            /* The source's @Rn+ post-increment completes with this read, not
             * with the unrelated store half, so it must run inside the ready
             * branch that consumes the read. */
            sb_printf(&b, "else if(valid && ready) begin valid <= 0; msp_ld = rdata_w; ");
            if (item->mem_after[0])
                sb_printf(&b, "%s ", item->mem_after);
            sb_printf(&b, "msp_step <= 2'd1; end");
            item->body = b.s;
            mark_register("msp_ld");
            return;
        }
        msp_unsupported(item, "mov with this operand combination");
    }
    if (streq(op, "br")) {
        /* "br #0x21c" is objdump's spelling of "mov #imm, pc", an unconditional
         * jump whose target is in the operand rather than a comment.  The
         * register form is an indirect jump through an architectural PC. */
        item->flags |= INS_CONTROL;
        sb_init(&b);
        if (!src || src->kind != MSP_OPERAND_IMMEDIATE || !src->has_value)
            msp_unsupported(item, "br needs a numeric immediate target");
        item->target = (uint32_t)src->value;
        item->has_target = 1;
        sb_printf(&b, "pc <= %s;", target_literal(item, NULL, literal_buf));
        item->body = b.s;
        return;
    }
    if (streq(op, "jmp") || op_in(op, msp430_cc_names) != 0) {
        const char *target = NULL;
        item->flags |= INS_CONTROL;
        if (!comment_absolute_target(item->comment, &target))
            msp_unsupported(item, "branch without a resolved absolute target");
        set_target(item, target);
        sb_init(&b);
        if (streq(op, "jmp"))
            sb_printf(&b, "pc <= %s;", target_literal(item, target, literal_buf));
        else if (streq(op, "jz"))
            sb_printf(&b, "if(sr_z) pc <= %s;", target_literal(item, target, literal_buf));
        else if (streq(op, "jnz"))
            sb_printf(&b, "if(!sr_z) pc <= %s;", target_literal(item, target, literal_buf));
        else if (streq(op, "jn"))
            sb_printf(&b, "if(sr_n) pc <= %s;", target_literal(item, target, literal_buf));
        else if (streq(op, "jge"))
            sb_printf(&b, "if(sr_n == sr_v) pc <= %s;", target_literal(item, target, literal_buf));
        else if (streq(op, "jl"))
            sb_printf(&b, "if(sr_n != sr_v) pc <= %s;", target_literal(item, target, literal_buf));
        else if (streq(op, "jc"))
            sb_printf(&b, "if(sr_c) pc <= %s;", target_literal(item, target, literal_buf));
        else
            sb_printf(&b, "if(!sr_c) pc <= %s;", target_literal(item, target, literal_buf));
        item->body = b.s;
        return;
    }
    if (streq(op, "call")) {
        /* call #imm is direct; call Rn jumps through the register; a memory
         * operand (call @Rn, X(Rn), &addr, or the symbolic PC-relative form)
         * loads the new PC from that address, which needs a second memory
         * transaction after the return address is pushed.  Every form pushes
         * first, so the return address is in memory before pc moves. */
        int indirect = src && src->kind == MSP_OPERAND_REGISTER;
        int memory_target = src && msp_operand_is_memory(src);
        char call_target[ARG_CAP];
        if (!indirect && !memory_target &&
            (!src || src->kind != MSP_OPERAND_IMMEDIATE || !src->has_value))
            msp_unsupported(item, "call needs an immediate, register or memory target");
        if (indirect) {
            copy_string(call_target, ARG_CAP, src->text);
            mark_register(src->text);
        } else if (!memory_target) {
            copy_string(call_target, ARG_CAP, src->text + 1);
        } else {
            char of[ARG_CAP];
            char base[ARG_CAP];
            msp_effective_address(src, of, base);
            copy_string(call_target, ARG_CAP, "msp_ret");
            msp_add_substep(item, 0, 2, of, base, "msp_ret", "", NULL);
            item->substep[item->substep_count - 1].pc_load = 1;
            if (src->kind == MSP_OPERAND_INDIRECT_AUTO) {
                /* @Rn+ steps the pointer when the read completes, as in every
                 * other post-increment operand. */
                StrBuf inc;
                sb_init(&inc);
                sb_printf(&inc, "%s <= %s + %s; ", src->reg_name, src->reg_name,
                          msp_auto_step(src->reg_name, 0));
                copy_string(item->substep[item->substep_count - 1].effect,
                            BODY_CAP, inc.s);
                free(inc.s);
            }
            mark_register("msp_ret");
            msp_mark_internal("msp_ret");
        }
        item->flags |= INS_CONTROL | INS_LINK | INS_MEMORY;
        item->mem_load = 0;
        item->mem_write = 1;
        item->mem_size = 2;
        copy_string(item->mem_base, ARG_CAP, msp_stack_register());
        copy_string(item->mem_of, ARG_CAP, "-2");
        copy_string(item->mem_rd, ARG_CAP, "msp_entry");
        copy_string(item->mem_expr, ARG_CAP, "rdata_w");
        mark_register("msp_entry");
        mark_register(msp_stack_register());
        item->target = (uint32_t)src->value;
        /* `call r4` and `call @r4` have no literal target: the operand's
         * unused value field would otherwise become a bogus address 0 and send
         * the liveness analysis down a nonexistent edge. */
        item->has_target = !indirect && !memory_target;
        sb_init(&b);
        sb_printf(&b, "if(!valid) begin %s <= %s - 2; addr = $signed(%s) - $signed(2); valid <= 1; write <= 1; size <= 2; wdata <= pc + %d; ",
                  msp_stack_register(), msp_stack_register(), msp_stack_register(),
                  item->length ? (int)item->length : sentinel_step());
        sb_printf(&b, "pc <= pc; end else if(valid && !ready) begin pc <= pc; end ");
        if (memory_target)
            /* The pushed return address is only half the call: hand over to the
             * substep that reads the target from memory. */
            sb_printf(&b, "else if(valid && ready) begin valid <= 0; msp_step <= 2'd1; pc <= pc; end");
        else if (indirect)
            sb_printf(&b, "else if(valid && ready) begin valid <= 0; pc <= %s; end",
                      call_target);
        else
            sb_printf(&b, "else if(valid && ready) begin valid <= 0; pc <= %s; end",
                      target_literal(item, call_target, literal_buf));
        item->body = b.s;
        return;
    }
    /* addc/subc are add/sub with the carry bit folded into the second operand,
     * so the result expression adds or subtracts sr_c as well. */
    subtraction = streq(op, "sub") || streq(op, "subc");
    logical = op_in(op, (const char *const[]){"and", "bis", "bic", "xor", "bit", NULL}) != 0;
    if (streq(op, "cmp")) {
        subtraction = 1;
        logical = 0;
    }
    {
        StrBuf srcbuf;
        StrBuf src_sign;
        StrBuf srcbyte;
        StrBuf dstbuf;
        StrBuf effect;
        int has_effect = 0;
        int fused_load = 0;
        const char *carry = (streq(op, "subc") || streq(op, "addc")) ? "sr_c" : NULL;
        sb_init(&srcbuf);
        sb_init(&src_sign);
        sb_init(&srcbyte);
        sb_init(&dstbuf);
        sb_init(&effect);
        if (msp_operand_is_memory(src)) {
            fused_load = 1;
            msp_memory_transfer(item, src, byte_form, 1, "msp_ld");
            if (src->kind == MSP_OPERAND_INDIRECT_AUTO) {
                (void)snprintf(effect.s, BODY_CAP, " %s <= %s + %s;",
                               src->reg_name, src->reg_name,
                               msp_auto_step(src->reg_name, byte_form));
                has_effect = 1;
            }
            sb_printf(&srcbuf, "%s", "msp_ld");
            sb_printf(&src_sign, "%s[15]", "msp_ld");
            sb_printf(&srcbyte, "%s[7:0]", "msp_ld");
        } else {
            msp_operand_expr(item, src, &srcbuf);
            if (src->kind == MSP_OPERAND_REGISTER) {
                sb_printf(&src_sign, "%s[15]", src->text);
                sb_printf(&srcbyte, "%s[7:0]", src->text);
            } else {
                long long value = src->has_value ? src->value : 0;
                sb_printf(&src_sign, "1'b%s", (value & 0x8000) ? "1" : "0");
                /* No bit-select of an immediate literal, so the low byte is
                 * emitted whole. */
                sb_printf(&srcbyte, "8'h%02X", (unsigned)(value & 0xFF));
            }
        }
        if (fused_load && dst && msp_operand_is_memory(dst)) {
            /* cmp with both operands in memory reads each and only keeps the
             * flags: the difference is discarded, so there is no store half. */
            /* Both the source and the destination are in memory.  That needs
             * two reads and a write: the head reads the source, substep 1 reads
             * the destination and computes, substep 2 writes the result back.
             * Three transactions, never more than one per state. */
            char dof[ARG_CAP];
            char dbase[ARG_CAP];
            msp_effective_address(dst, dof, dbase);
            sb_init(&result);
            if (streq(op, "cmp"))
                sb_printf(&result, "(msp_sum - %s)", srcbuf.s);
            else if (streq(op, "add"))
                sb_printf(&result, "(msp_sum + %s)", srcbuf.s);
            else if (streq(op, "addc"))
                sb_printf(&result, "(msp_sum + %s + sr_c)", srcbuf.s);
            else if (streq(op, "sub"))
                sb_printf(&result, "(msp_sum - %s)", srcbuf.s);
            else if (streq(op, "subc"))
                /* SUBC adds ~src + C: one borrow more than SUB. */
                sb_printf(&result, "(msp_sum - %s - 16'd1 + sr_c)", srcbuf.s);
            else
                msp_unsupported(item, "two-memory form of this operation");
            /* Head: read the source.  The @Rn+ increment of the source is the
             * side effect that completes with this transfer. */
            sb_init(&b);
            sb_printf(&b, "if(!valid) begin addr = $signed(%s) + $signed(%s); valid <= 1; write <= 0; size <= %d; pc <= pc; end ",
                      item->mem_of, item->mem_base, byte_form ? 1 : 2);
            sb_printf(&b, "else if(valid && !ready) begin pc <= pc; end ");
            sb_printf(&b, "else if(valid && ready) begin valid <= 0; msp_ld = rdata_w;%s msp_step <= 2'd1; end",
                      has_effect ? effect.s : "");
            item->body = b.s;
            /* Substep 1: read the destination into the second carrier, then
             * compute the result and the condition codes. */
            {
                StrBuf eff;
                sb_init(&eff);
                sb_printf(&eff, "msp_tmp = %s; ", result.s);
                if (byte_form)
                    sb_printf(&eff, "msp_tmp = {8'd0, msp_tmp[7:0]}; ");
                if (logical)
                    msp_flag_logical(&eff, "msp_tmp", byte_form);
                else
                    msp_flag_body_width(&eff, "msp_tmp", "msp_sum", srcbuf.s,
                                        srcbyte.s, src_sign.s, subtraction,
                                        byte_form, carry);
                msp_add_substep(item, 0, byte_form ? 1 : 2, dof, dbase, "msp_sum",
                                "", eff.s);
                free(eff.s);
            }
            /* Substep 2: write the result back, with the destination's @Rn+
             * increment as its side effect.  cmp has no result to store. */
            if (!streq(op, "cmp")) {
                StrBuf eff;
                sb_init(&eff);
                if (dst->kind == MSP_OPERAND_INDIRECT_AUTO)
                    sb_printf(&eff, "%s <= %s + %s; ", dst->reg_name,
                              dst->reg_name, msp_auto_step(dst->reg_name, byte_form));
                msp_add_substep(item, 1, byte_form ? 1 : 2, dof, dbase, "",
                                "msp_tmp", eff.s);
                free(eff.s);
            }
            msp_mark_internal("msp_ld");
            msp_mark_internal("msp_sum");
            msp_mark_internal("msp_tmp");
            free(srcbuf.s);
            free(src_sign.s);
            free(srcbyte.s);
            free(dstbuf.s);
            free(effect.s);
            free(result.s);
            return;
        }
        if (dst && msp_operand_is_memory(dst) &&
            (streq(op, "cmp") || streq(op, "bit")) &&
            (src->kind == MSP_OPERAND_REGISTER || src->kind == MSP_OPERAND_IMMEDIATE)) {
            /* cmp and bit only read the memory destination: the result is
             * discarded, so there is no store half to pair with. */
            char of[ARG_CAP];
            char base[ARG_CAP];
            msp_effective_address(dst, of, base);
            msp_memory_transfer(item, dst, byte_form, 1, "msp_ld");
            sb_init(&b);
            sb_printf(&b, "if(!valid) begin addr = $signed(%s) + $signed(%s); valid <= 1; write <= 0; size <= %d; pc <= pc; end ",
                      item->mem_of, item->mem_base, byte_form ? 1 : 2);
            sb_printf(&b, "else if(valid && !ready) begin pc <= pc; end ");
            sb_printf(&b, "else if(valid && ready) begin valid <= 0; msp_ld = rdata_w; msp_tmp = (msp_ld %s %s); ",
                      streq(op, "bit") ? "&" : "-", srcbuf.s);
            if (byte_form)
                sb_printf(&b, "msp_tmp = {8'd0, msp_tmp[7:0]}; ");
            if (streq(op, "bit"))
                msp_flag_logical(&b, "msp_tmp", byte_form);
            else
                msp_flag_body_width(&b, "msp_tmp", "msp_ld", srcbuf.s,
                                    srcbyte.s, src_sign.s, 1, byte_form, NULL);
            sb_printf(&b, "pc <= 'h%X; end",
                      item->length ? item->pc + item->length : item->pc);
            item->body = b.s;
            free(srcbuf.s);
            free(src_sign.s);
            free(srcbyte.s);
            free(dstbuf.s);
            free(effect.s);
            /* This branch never builds `result`, so there is nothing to free. */
            return;
        }
        if (dst && msp_operand_is_memory(dst) &&
            (src->kind == MSP_OPERAND_REGISTER || src->kind == MSP_OPERAND_IMMEDIATE)) {
            /* Read the destination, apply the operation, then write it back.
             * The read and the write are separate memory transactions, so the
             * pair is split across two microsteps of one architectural PC. */
            char of[ARG_CAP];
            char base[ARG_CAP];
            msp_effective_address(dst, of, base);
            msp_memory_transfer(item, dst, byte_form, 1, "msp_ld");
            sb_init(&result);
            if (streq(op, "add"))
                sb_printf(&result, "(msp_ld + %s)", srcbuf.s);
            else if (streq(op, "addc"))
                sb_printf(&result, "(msp_ld + %s + sr_c)", srcbuf.s);
            else if (streq(op, "sub"))
                sb_printf(&result, "(msp_ld - %s)", srcbuf.s);
            else if (streq(op, "subc"))
                sb_printf(&result, "(msp_ld - %s - 16'd1 + sr_c)", srcbuf.s);
            else if (streq(op, "and"))
                sb_printf(&result, "(msp_ld & %s)", srcbuf.s);
            else if (streq(op, "bis"))
                sb_printf(&result, "(msp_ld | %s)", srcbuf.s);
            else if (streq(op, "bic"))
                sb_printf(&result, "(msp_ld & ~%s)", srcbuf.s);
            else if (streq(op, "xor"))
                sb_printf(&result, "(msp_ld ^ %s)", srcbuf.s);
            else
                msp_unsupported(item, "memory-destination form of this operation");
            msp_add_writeback(item, of, base, byte_form);
            sb_init(&b);
            sb_printf(&b, "if(!valid) begin addr = $signed(%s) + $signed(%s); valid <= 1; write <= 0; size <= %d; pc <= pc; end ",
                      item->mem_of, item->mem_base, byte_form ? 1 : 2);
            sb_printf(&b, "else if(valid && !ready) begin pc <= pc; end ");
            sb_printf(&b, "else if(valid && ready) begin valid <= 0; msp_ld = rdata_w; msp_tmp = %s; ",
                      result.s);
            if (byte_form)
                sb_printf(&b, "msp_tmp = {8'd0, msp_tmp[7:0]}; ");
            /* The operation still updates the condition codes, exactly like its
             * register-destination form. */
            if (logical)
                msp_flag_logical(&b, "msp_tmp", byte_form);
            else
                msp_flag_body_width(&b, "msp_tmp", "msp_ld", srcbuf.s, srcbyte.s,
                                    src_sign.s, subtraction, byte_form, carry);
            sb_printf(&b, "msp_step <= 2'd1; end");
            item->body = b.s;
            free(srcbuf.s);
            free(src_sign.s);
            free(srcbyte.s);
            free(dstbuf.s);
            free(effect.s);
            free(result.s);
            return;
        }
        if (!dst || dst->kind != MSP_OPERAND_REGISTER)
            msp_unsupported(item, "destination must be a register");
        sb_printf(&dstbuf, "%s", dst->text);
        sb_init(&result);
        if (streq(op, "cmp") || streq(op, "sub"))
            sb_printf(&result, "(%s - %s)", dstbuf.s, srcbuf.s);
        else if (streq(op, "subc"))
            /* SUBC adds ~src + C: one borrow more than SUB. */
            sb_printf(&result, "(%s - %s - 16'd1 + sr_c)", dstbuf.s, srcbuf.s);
        else if (streq(op, "add"))
            sb_printf(&result, "(%s + %s)", dstbuf.s, srcbuf.s);
        else if (streq(op, "addc"))
            sb_printf(&result, "(%s + %s + sr_c)", dstbuf.s, srcbuf.s);
        else if (streq(op, "and") || streq(op, "bit"))
            /* bit is the test-only form of and. */
            sb_printf(&result, "(%s & %s)", dstbuf.s, srcbuf.s);
        else if (streq(op, "bis"))
            sb_printf(&result, "(%s | %s)", dstbuf.s, srcbuf.s);
        else if (streq(op, "bic"))
            /* bic clears the bits set in the source: dst & ~src. */
            sb_printf(&result, "(%s & ~%s)", dstbuf.s, srcbuf.s);
        else if (streq(op, "xor"))
            sb_printf(&result, "(%s ^ %s)", dstbuf.s, srcbuf.s);
        else
            msp_unsupported(item, "unhandled arithmetic mnemonic");
        msp_mark_internal("msp_tmp");
        sb_init(&b);
        if (fused_load) {
            sb_printf(&b, "if(!valid) begin addr = $signed(%s) + $signed(%s); valid <= 1; write <= 0; size <= %d; pc <= pc; end ",
                      item->mem_of, item->mem_base, byte_form ? 1 : 2);
            sb_printf(&b, "else if(valid && !ready) begin pc <= pc; end ");
            sb_printf(&b, "else if(valid && ready) begin valid <= 0; msp_ld = rdata_w; ");
        }
        sb_printf(&b, "msp_tmp = %s; ", result.s);
        if (byte_form)
            /* The byte form clears the high byte, and a bit-select of the
             * parenthesised result above would not be legal Verilog. */
            sb_printf(&b, "msp_tmp = {8'd0, msp_tmp[7:0]}; ");
        /* Flags first: the destination write is a blocking assignment under
         * --opt, so after it the old destination value the carry/overflow
         * formulas need would already be gone. */
        if (logical)
            msp_flag_logical(&b, "msp_tmp", byte_form);
        else if (subtraction || streq(op, "add"))
            msp_flag_body_width(&b, "msp_tmp", dstbuf.s, srcbuf.s, srcbyte.s,
                                src_sign.s, subtraction, byte_form, carry);
        if (!streq(op, "cmp") && !streq(op, "bit"))
            sb_printf(&b, "%s <= msp_tmp; ", dstbuf.s);
        if (fused_load) {
            if (has_effect)
                sb_printf(&b, "%s", effect.s);
            sb_printf(&b, "end");
        } else if (has_effect) {
            sb_printf(&b, "if(ready) begin%s end", effect.s);
        }
        item->body = b.s;
        free(srcbuf.s);
        free(src_sign.s);
        free(srcbyte.s);
        free(dstbuf.s);
        free(effect.s);
        free(result.s);
        return;
    }
    msp_unsupported(item, "mnemonic not modelled by this backend");
}

/* ---------------------------------------------------------------- ARM
 *
 * Input is objdump -d [--no-show-raw-insn] for the ARMv4T A32 state.  A32 has
 * fixed four-byte instructions, little-endian data and a 32-bit data path.
 * '@' starts the objdump comment and '#' introduces a real immediate, so the
 * RISC-V tokenizer cannot be reused.  r15 is the architectural program counter;
 * an instruction that reads it observes pc+8.  The generated machine keeps the
 * architectural address in the `pc` register (the flat scheme MSP430 also uses)
 * and selects an instruction's microsteps with `msp_step`.
 * ---------------------------------------------------------------- */

static void arm_unsupported(const Instruction *item, const char *reason)
{
    fprintf(stderr, "c2hdl: unsupported ARM instruction at %08X: %s %s -- %s\n",
            item ? item->pc : 0u, item ? item->op : "",
            item ? item->raw : "", reason);
    exit(1);
}

typedef struct {
    char base[OP_CAP];
    char cond[4];
    int has_s;
} ArmOpcode;

static const char *const arm_cond_suffixes[] = {
    "eq", "ne", "cs", "hs", "cc", "lo", "mi", "pl", "vs", "vc",
    "hi", "ls", "ge", "lt", "gt", "le", NULL
};

static int arm_is_base(const char *name)
{
    static const char *const bases[] = {
        "and", "eor", "sub", "rsb", "add", "adc", "sbc", "rsc",
        "tst", "teq", "cmp", "cmn", "orr", "mov", "bic", "mvn",
        "lsl", "lsr", "asr", "ror", "rrx",
        "mul", "mla",
        "ldr", "str", "ldrb", "strb", "ldrh", "strh", "ldrsb", "ldrsh",
        "ldm", "ldmia", "ldmib", "ldmda", "ldmdb",
        "stm", "stmia", "stmib", "stmda", "stmdb",
        "push", "pop", "b", "bl", "bx", NULL
    };
    return op_in(name, bases);
}

/* GNU objdump prints the condition after the optional 's' ("addeq", "addseq",
 * "subsne", "ldreq", "bllt").  The bare mnemonic is tried first so that "b",
 * "bl", "ldr" and friends stay unambiguous. */
static int arm_decode_opcode(const char *mnem, ArmOpcode *out)
{
    size_t len = strlen(mnem);
    int i;
    memset(out, 0, sizeof(*out));
    if (arm_is_base(mnem)) {
        copy_string(out->base, OP_CAP, mnem);
        return 1;
    }
    if (len > 1 && mnem[len - 1] == 's') {
        char trial[OP_CAP];
        if (len < OP_CAP) {
            memcpy(trial, mnem, len - 1);
            trial[len - 1] = '\0';
            /* BL has no S variant in ARMv4T, so "bls" is B with the LS
             * condition, not a flag-setting BL. */
            if (arm_is_base(trial) && !streq(trial, "bl")) {
                copy_string(out->base, OP_CAP, trial);
                out->has_s = 1;
                return 1;
            }
        }
    }
    for (i = 0; arm_cond_suffixes[i]; ++i) {
        const char *c = arm_cond_suffixes[i];
        size_t cl = strlen(c);
        size_t bl;
        char trial[OP_CAP];
        if (len <= cl || !streq(mnem + len - cl, c))
            continue;
        bl = len - cl;
        if (bl >= OP_CAP)
            continue;
        memcpy(trial, mnem, bl);
        trial[bl] = '\0';
        if (arm_is_base(trial)) {
            copy_string(out->base, OP_CAP, trial);
            copy_string(out->cond, sizeof(out->cond), c);
            return 1;
        }
        if (bl > 1 && trial[bl - 1] == 's') {
            trial[bl - 1] = '\0';
            if (arm_is_base(trial)) {
                copy_string(out->base, OP_CAP, trial);
                out->has_s = 1;
                copy_string(out->cond, sizeof(out->cond), c);
                return 1;
            }
        }
    }
    return 0;
}

static const char *arm_cond_expression(const char *cond)
{
    if (!cond || !*cond)
        return NULL;
    if (streq(cond, "eq")) return "sr_z";
    if (streq(cond, "ne")) return "(!sr_z)";
    if (streq(cond, "cs") || streq(cond, "hs")) return "sr_c";
    if (streq(cond, "cc") || streq(cond, "lo")) return "(!sr_c)";
    if (streq(cond, "mi")) return "sr_n";
    if (streq(cond, "pl")) return "(!sr_n)";
    if (streq(cond, "vs")) return "sr_v";
    if (streq(cond, "vc")) return "(!sr_v)";
    if (streq(cond, "hi")) return "(sr_c && !sr_z)";
    if (streq(cond, "ls")) return "((!sr_c) || sr_z)";
    if (streq(cond, "ge")) return "(sr_n == sr_v)";
    if (streq(cond, "lt")) return "(sr_n != sr_v)";
    if (streq(cond, "gt")) return "((!sr_z) && (sr_n == sr_v))";
    if (streq(cond, "le")) return "(sr_z || (sr_n != sr_v))";
    return NULL;
}

static int arm_cond_begin(StrBuf *b, const char *cond)
{
    const char *expr = arm_cond_expression(cond);
    if (expr) {
        sb_printf(b, "if(%s) begin ", expr);
        return 1;
    }
    return 0;
}

static void arm_cond_end(StrBuf *b, int guarded)
{
    if (guarded)
        sb_printf(b, " end");
}

static int arm_literal_lookup(uint32_t address, uint32_t *value)
{
    size_t i;
    for (i = 0; i < arm_literal_count; ++i)
        if (arm_literals[i].address == address) {
            *value = arm_literals[i].value;
            return 1;
        }
    return 0;
}

static void arm_add_literal(uint32_t address, uint32_t value)
{
    if (arm_literal_count == arm_literal_cap) {
        arm_literal_cap = arm_literal_cap ? arm_literal_cap * 2 : 32;
        arm_literals = xrealloc(arm_literals,
                                arm_literal_cap * sizeof(*arm_literals));
    }
    arm_literals[arm_literal_count].address = address;
    arm_literals[arm_literal_count].value = value;
    ++arm_literal_count;
}

static int arm_reg_of(const char *text)
{
    char buf[ARG_CAP];
    copy_string(buf, ARG_CAP, text);
    return arm_register_index(trim(buf));
}

static void arm_mark(int reg)
{
    if (reg >= 0 && reg < ARM_REG_COUNT)
        mark_register(reg_names[reg]);
}

static void arm_span_copy(char *dst, size_t cap, const char *begin, const char *end)
{
    size_t n = (size_t)(end > begin ? end - begin : 0);
    if (n >= cap)
        n = cap - 1;
    memcpy(dst, begin, n);
    dst[n] = '\0';
}

typedef struct {
    char text[12][ARG_CAP];
    int count;
} ArmTokens;

/* Split at commas that are not inside [...] or {...}. */
static void arm_split_commas(const char *text, ArmTokens *t)
{
    const char *p = text;
    int depth = 0;
    t->count = 0;
    while (*p && t->count < 12) {
        const char *start = p;
        char token[ARG_CAP];
        char *tr;
        while (*p) {
            if (*p == '[' || *p == '{')
                ++depth;
            else if (*p == ']' || *p == '}')
                --depth;
            else if (*p == ',' && depth == 0)
                break;
            ++p;
        }
        arm_span_copy(token, sizeof(token), start, p);
        tr = trim(token);
        if (*tr)
            copy_string(t->text[t->count++], ARG_CAP, tr);
        if (*p == ',')
            ++p;
    }
}

typedef struct {
    int given;   /* 0 none, 1 parsed, 2 invalid */
    int type;    /* 0 lsl, 1 lsr, 2 asr, 3 ror, 4 rrx */
    int is_reg;
    int amount;
    int reg;
} ArmShift;

static int arm_shift_type_of(const char *name)
{
    if (streq(name, "lsl")) return 0;
    if (streq(name, "lsr")) return 1;
    if (streq(name, "asr")) return 2;
    if (streq(name, "ror")) return 3;
    if (streq(name, "rrx")) return 4;
    return -1;
}

static void arm_parse_shift_text(const char *text, ArmShift *sh)
{
    char name[16];
    char rest[ARG_CAP];
    const char *p = text;
    size_t n = 0;
    memset(sh, 0, sizeof(*sh));
    while (*p && isalpha((unsigned char)*p) && n + 1 < sizeof(name))
        name[n++] = *p++;
    name[n] = '\0';
    sh->type = arm_shift_type_of(name);
    if (sh->type < 0) {
        sh->given = 0;
        return;
    }
    sh->given = 1;
    if (sh->type == 4)
        return;
    while (*p == ' ' || *p == '\t')
        ++p;
    arm_span_copy(rest, sizeof(rest), p, p + strlen(p));
    trim(rest);
    if (*rest == '#') {
        long long value;
        sh->is_reg = 0;
        if (!parse_integer(rest + 1, &value)) {
            sh->given = 2;
            return;
        }
        sh->amount = (int)value;
    } else if (*rest) {
        int reg = arm_register_index(rest);
        if (reg < 0) {
            sh->given = 2;
            return;
        }
        sh->is_reg = 1;
        sh->reg = reg;
    } else {
        sh->given = 2;
    }
}

/* arm_op2 <- shifted value, arm_shc <- shifter carry out (or carry in). */
static void arm_emit_shifter(StrBuf *b, const char *value_expr, const ArmShift *sh)
{
    if (!sh->given) {
        sb_printf(b, "arm_op2 = %s; arm_shc = sr_c; ", value_expr);
    } else if (sh->type == 4) {
        sb_printf(b, "{arm_shc, arm_op2} = arm_shift_fn(%s, 3'd4, 8'd0, sr_c); ",
                  value_expr);
    } else if (sh->is_reg) {
        sb_printf(b, "{arm_shc, arm_op2} = arm_shift_fn(%s, 3'd%d, %s[7:0], sr_c); ",
                  value_expr, sh->type, reg_names[sh->reg]);
    } else {
        sb_printf(b, "{arm_shc, arm_op2} = arm_shift_fn(%s, 3'd%d, 8'd%d, sr_c); ",
                  value_expr, sh->type, sh->amount);
    }
}

/* Emit arm_op2/arm_shc for one operand string with an optional shift text.
 * An immediate is direct; the ARM assembler encodes anything wider than 8
 * bits rotated, in which case the rotated-out bit (bit 31) is the shifter
 * carry, while an 8-bit immediate leaves the carry unchanged. */
/* True when an operand reads pc, i.e. the generated text contains `pc + 8`
 * read against the *state* address.  Such an instruction cannot share a state
 * with its neighbours, because a merged group is emitted at its leader's pc. */
static int arm_operand_reads_pc(const char *text)
{
    return arm_reg_of(text) == 15;
}

static void arm_emit_operand2(Instruction *item, StrBuf *b, const char *text,
                              const char *shift_text)
{
    ArmShift sh;
    char expr[ARG_CAP];
    int reg;
    if (text[0] == '#') {
        long long value;
        uint32_t v;
        if (!parse_integer(text + 1, &value))
            arm_unsupported(item, "unparsable immediate");
        v = (uint32_t)value;
        sb_printf(b, "arm_op2 = 32'h%08X; ", v);
        if (v <= 0xFFu)
            sb_printf(b, "arm_shc = sr_c; ");
        else
            sb_printf(b, "arm_shc = 1'b%c; ", (v & 0x80000000u) ? '1' : '0');
        return;
    }
    reg = arm_reg_of(text);
    if (reg < 0)
        arm_unsupported(item, "operand is neither immediate nor register");
    if (reg == 15) {
        copy_string(expr, ARG_CAP, "(pc + 8)");
    } else {
        copy_string(expr, ARG_CAP, reg_names[reg]);
        arm_mark(reg);
    }
    memset(&sh, 0, sizeof(sh));
    if (shift_text) {
        arm_parse_shift_text(shift_text, &sh);
        if (sh.given != 1)
            arm_unsupported(item, "unparsable shift operand");
        if (sh.is_reg) {
            if (sh.reg == 15)
                arm_unsupported(item, "pc used as a shift amount");
            arm_mark(sh.reg);
        }
    }
    arm_emit_shifter(b, expr, &sh);
}

/* The --opt1 plain-assignment form of an ARM data-processing instruction: an
 * unconditional, flag-free operation whose operand2 is an immediate or a bare
 * register.  Anything that writes flags or shifts through arm_shift_fn keeps
 * its full body text and stays a non-simple atom. */
static int arm_plain_operand2(Instruction *item, const char *text,
                              const char *shift_text, char *out, size_t cap)
{
    long long value;
    int reg;
    (void)item;
    if (text[0] == '#') {
        if (!parse_integer(text + 1, &value))
            return 0;
        (void)snprintf(out, cap, "32'h%08X", (uint32_t)value);
        return 1;
    }
    if (shift_text)
        return 0;
    reg = arm_reg_of(text);
    if (reg < 0 || reg == 15)
        return 0;
    copy_string(out, cap, reg_names[reg]);
    return 1;
}

static void arm_dp(Instruction *item, const ArmOpcode *op, ArmTokens *t)
{
    const char *base = op->base;
    int is_mov = streq(base, "mov") || streq(base, "mvn");
    int is_test = streq(base, "tst") || streq(base, "teq");
    int is_cmp = streq(base, "cmp") || streq(base, "cmn");
    int setflags = op->has_s || is_test || is_cmp;
    int arithmetic = 0;
    int rd = -1, rn = -1, op2_index;
    StrBuf b;
    int guarded;

    if (is_mov) {
        if (t->count < 2)
            arm_unsupported(item, "missing second operand");
        rd = arm_reg_of(t->text[0]);
        if (rd < 0)
            arm_unsupported(item, "destination is not a register");
        op2_index = 1;
    } else if (is_test || is_cmp) {
        if (t->count < 2)
            arm_unsupported(item, "missing second operand");
        rn = arm_reg_of(t->text[0]);
        if (rn < 0)
            arm_unsupported(item, "first operand is not a register");
        op2_index = 1;
    } else {
        if (t->count < 2)
            arm_unsupported(item, "missing second operand");
        rd = arm_reg_of(t->text[0]);
        if (rd < 0)
            arm_unsupported(item, "destination is not a register");
        if (t->count >= 3) {
            rn = arm_reg_of(t->text[1]);
            if (rn < 0)
                arm_unsupported(item, "first source operand is not a register");
            op2_index = 2;
        } else {
            rn = rd;
            op2_index = 1;
        }
    }
    if (op2_index + 2 < t->count)
        arm_unsupported(item, "unexpected extra operand");
    if (rd == 15 && setflags)
        arm_unsupported(item, "S-bit with a pc destination restores the CPSR");

    sb_init(&b);
    guarded = arm_cond_begin(&b, op->cond);
    if (rn >= 0) {
        if (rn == 15) {
            sb_printf(&b, "arm_op1 = (pc + 8); ");
        } else {
            sb_printf(&b, "arm_op1 = %s; ", reg_names[rn]);
            arm_mark(rn);
        }
    }
    arm_emit_operand2(item, &b, t->text[op2_index],
                      op2_index + 1 < t->count ? t->text[op2_index + 1] : NULL);

    if (streq(base, "and") || streq(base, "tst")) {
        sb_printf(&b, "arm_tmp = arm_op1 & arm_op2; ");
    } else if (streq(base, "eor") || streq(base, "teq")) {
        sb_printf(&b, "arm_tmp = arm_op1 ^ arm_op2; ");
    } else if (streq(base, "orr")) {
        sb_printf(&b, "arm_tmp = arm_op1 | arm_op2; ");
    } else if (streq(base, "bic")) {
        sb_printf(&b, "arm_tmp = arm_op1 & ~arm_op2; ");
    } else if (streq(base, "mov")) {
        sb_printf(&b, "arm_tmp = arm_op2; ");
    } else if (streq(base, "mvn")) {
        sb_printf(&b, "arm_tmp = ~arm_op2; ");
    } else if (streq(base, "add") || streq(base, "cmn") || streq(base, "adc")) {
        arithmetic = 1;
        if (streq(base, "adc"))
            sb_printf(&b, "arm_wide = {1'b0, arm_op1} + {1'b0, arm_op2} + {32'd0, sr_c}; arm_tmp = arm_wide[31:0]; ");
        else
            sb_printf(&b, "arm_wide = {1'b0, arm_op1} + {1'b0, arm_op2}; arm_tmp = arm_wide[31:0]; ");
        if (setflags) {
            sb_printf(&b, "sr_c <= arm_wide[32]; ");
            sb_printf(&b, "sr_v <= (arm_op1[31] == arm_op2[31]) && (arm_tmp[31] != arm_op1[31]); ");
        }
    } else if (streq(base, "sub") || streq(base, "cmp") || streq(base, "sbc")) {
        arithmetic = 1;
        if (streq(base, "sbc"))
            sb_printf(&b, "arm_wide = {1'b0, arm_op1} - {1'b0, arm_op2} - {32'd0, ~sr_c}; arm_tmp = arm_wide[31:0]; ");
        else
            sb_printf(&b, "arm_wide = {1'b0, arm_op1} - {1'b0, arm_op2}; arm_tmp = arm_wide[31:0]; ");
        if (setflags) {
            sb_printf(&b, "sr_c <= (arm_wide[32] == 1'b0); ");
            sb_printf(&b, "sr_v <= (arm_op1[31] != arm_op2[31]) && (arm_tmp[31] != arm_op1[31]); ");
        }
    } else if (streq(base, "rsb") || streq(base, "rsc")) {
        arithmetic = 1;
        if (streq(base, "rsc"))
            sb_printf(&b, "arm_wide = {1'b0, arm_op2} - {1'b0, arm_op1} - {32'd0, ~sr_c}; arm_tmp = arm_wide[31:0]; ");
        else
            sb_printf(&b, "arm_wide = {1'b0, arm_op2} - {1'b0, arm_op1}; arm_tmp = arm_wide[31:0]; ");
        if (setflags) {
            sb_printf(&b, "sr_c <= (arm_wide[32] == 1'b0); ");
            sb_printf(&b, "sr_v <= (arm_op2[31] != arm_op1[31]) && (arm_tmp[31] != arm_op2[31]); ");
        }
    } else {
        arm_unsupported(item, "data-processing mnemonic not modelled");
    }

    if (rd == 15) {
        sb_printf(&b, "pc <= arm_tmp; ");
        item->flags |= INS_CONTROL;
    } else if (rd >= 0) {
        sb_printf(&b, "%s <= arm_tmp; ", reg_names[rd]);
    }
    if (setflags) {
        sb_printf(&b, "sr_n <= arm_tmp[31]; sr_z <= (arm_tmp == 32'd0); ");
        if (!arithmetic)
            sb_printf(&b, "sr_c <= arm_shc; ");
    }
    arm_cond_end(&b, guarded);
    item->body = b.s;
    /* An instruction that reads pc emits `pc + 8` read as the *state* address,
     * so it may not share a state with its neighbours: a merged group is
     * emitted at its leader's pc, which would be that neighbour's address.
     * tst/teq/cmp/cmn read pc through arm_op1 only, which the same test covers. */
    item->arm_mergeable = (op->cond[0] == '\0') && rd != 15 &&
                          rn != 15 &&
                          !(t->count > op2_index && arm_operand_reads_pc(t->text[op2_index]));
    if (!setflags && op->cond[0] == '\0' && rd >= 0 && rd != 15 &&
        (rn < 0 || rn != 15)) {
        char op2_expr[ARG_CAP];
        const char *shift_text = op2_index + 1 < t->count ? t->text[op2_index + 1] : NULL;
        if (arm_plain_operand2(item, t->text[op2_index], shift_text,
                               op2_expr, sizeof(op2_expr))) {
            const char *rn_expr = rn >= 0 ? reg_names[rn] : "";
            StrBuf p;
            sb_init(&p);
            if (streq(base, "mov"))
                sb_printf(&p, "%s", op2_expr);
            else if (streq(base, "mvn"))
                sb_printf(&p, "~%s", op2_expr);
            else if (streq(base, "and"))
                sb_printf(&p, "(%s & %s)", rn_expr, op2_expr);
            else if (streq(base, "eor"))
                sb_printf(&p, "(%s ^ %s)", rn_expr, op2_expr);
            else if (streq(base, "orr"))
                sb_printf(&p, "(%s | %s)", rn_expr, op2_expr);
            else if (streq(base, "bic"))
                sb_printf(&p, "(%s & ~%s)", rn_expr, op2_expr);
            else if (streq(base, "add"))
                sb_printf(&p, "(%s + %s)", rn_expr, op2_expr);
            else if (streq(base, "sub"))
                sb_printf(&p, "(%s - %s)", rn_expr, op2_expr);
            else if (streq(base, "rsb"))
                sb_printf(&p, "(%s - %s)", op2_expr, rn_expr);
            /* adc/sbc/rsc read the carry flag, which is not a register the
             * forwarding analysis tracks, so they stay non-simple. */
            if (p.len) {
                item->opt1_rd = rd;
                item->opt1_rhs = p.s;
            } else {
                free(p.s);
            }
        }
    }
}

/* lsl/lsr/asr/ror/rrx are the canonical objdump spellings of mov-with-shift. */
static void arm_shift_alias(Instruction *item, const ArmOpcode *op, ArmTokens *t)
{
    const char *base = op->base;
    int setflags = op->has_s;
    int rd, rm;
    char shift_text[ARG_CAP];
    StrBuf b;
    int guarded;

    if (streq(base, "rrx")) {
        if (t->count != 2)
            arm_unsupported(item, "rrx expects Rd, Rm");
        copy_string(shift_text, ARG_CAP, "rrx");
    } else {
        if (t->count != 3)
            arm_unsupported(item, "shift expects Rd, Rm, #imm|Rs");
        {
            size_t blen = strlen(base);
            size_t alen = strlen(t->text[2]);
            if (blen + 1 + alen >= sizeof(shift_text))
                arm_unsupported(item, "shift amount text is too long");
            memcpy(shift_text, base, blen);
            shift_text[blen] = ' ';
            memcpy(shift_text + blen + 1, t->text[2], alen + 1);
        }
    }
    rd = arm_reg_of(t->text[0]);
    rm = arm_reg_of(t->text[1]);
    if (rd < 0 || rd == 15)
        arm_unsupported(item, "shift destination must be a general register");
    if (rm < 0)
        arm_unsupported(item, "shift source must be a register");
    {
        ArmShift sh;
        ArmTokens synth;
        arm_parse_shift_text(shift_text, &sh);
        if (sh.given != 1)
            arm_unsupported(item, "unparsable shift");
        if (sh.is_reg && sh.reg == 15)
            arm_unsupported(item, "pc used as a shift amount");
        memset(&synth, 0, sizeof(synth));
        sb_init(&b);
        guarded = arm_cond_begin(&b, op->cond);
        if (sh.is_reg)
            arm_mark(sh.reg);
        if (rm == 15)
            arm_emit_shifter(&b, "(pc + 8)", &sh);
        else {
            arm_mark(rm);
            arm_emit_shifter(&b, reg_names[rm], &sh);
        }
        sb_printf(&b, "arm_tmp = arm_op2; %s <= arm_tmp; ", reg_names[rd]);
        if (setflags)
            sb_printf(&b, "sr_n <= arm_tmp[31]; sr_z <= (arm_tmp == 32'd0); sr_c <= arm_shc; ");
        arm_cond_end(&b, guarded);
        item->body = b.s;
        item->arm_mergeable = (op->cond[0] == '\0') && rm != 15;
        /* A flag-free shift is a plain assignment.  arm_shift_fn's amount
         * rules (0 leaves the value, >=32 clears or sign-fills) coincide with
         * Verilog's for `<<`, `>>` and `$signed >>>`, and only a flag-setting
         * instruction consumes the shifter carry this form drops. */
        if (!setflags && op->cond[0] == '\0' && rm != 15 && sh.given == 1 &&
            sh.type >= 0 && sh.type <= 2 &&
            !(sh.is_reg && sh.reg == 15)) {
            char amount[ARG_CAP];
            StrBuf p;
            const char *plain = sh.type == 0 ? "<<" : sh.type == 1 ? ">>" : ">>>";
            if (sh.is_reg)
                (void)snprintf(amount, sizeof(amount), "%s[7:0]", reg_names[sh.reg]);
            else
                (void)snprintf(amount, sizeof(amount), "%d", (int)sh.amount);
            sb_init(&p);
            if (sh.type == 2)
                sb_printf(&p, "($signed(%s) >>> %s)", reg_names[rm], amount);
            else
                sb_printf(&p, "(%s %s %s)", reg_names[rm], plain, amount);
            item->opt1_rd = rd;
            item->opt1_rhs = p.s;
        }
    }
}

static void arm_mul(Instruction *item, const ArmOpcode *op, ArmTokens *t)
{
    int is_mla = streq(op->base, "mla");
    int rd, rm, rs, rn = -1;
    StrBuf b;
    int guarded;
    if (t->count != (is_mla ? 4 : 3))
        arm_unsupported(item, is_mla ? "mla expects Rd, Rm, Rs, Rn" : "mul expects Rd, Rm, Rs");
    rd = arm_reg_of(t->text[0]);
    rm = arm_reg_of(t->text[1]);
    rs = arm_reg_of(t->text[2]);
    if (is_mla)
        rn = arm_reg_of(t->text[3]);
    if (rd < 0 || rm < 0 || rs < 0 || (is_mla && rn < 0))
        arm_unsupported(item, "mul/mla operands must be registers");
    if (rd == 15 || rm == 15 || rs == 15 || (is_mla && rn == 15))
        arm_unsupported(item, "pc in a multiply operand");
    arm_mark(rd); arm_mark(rm); arm_mark(rs);
    if (is_mla)
        arm_mark(rn);
    sb_init(&b);
    guarded = arm_cond_begin(&b, op->cond);
    if (is_mla)
        sb_printf(&b, "arm_tmp = %s * %s + %s; ", reg_names[rm], reg_names[rs], reg_names[rn]);
    else
        sb_printf(&b, "arm_tmp = %s * %s; ", reg_names[rm], reg_names[rs]);
    sb_printf(&b, "%s <= arm_tmp; ", reg_names[rd]);
    /* ARMv4T defines only N and Z for MUL/MLA with the S bit; C is
     * unpredictable and V is unchanged. */
    if (op->has_s)
        sb_printf(&b, "sr_n <= arm_tmp[31]; sr_z <= (arm_tmp == 32'd0); ");
    arm_cond_end(&b, guarded);
    item->body = b.s;
    item->arm_mergeable = op->cond[0] == '\0';
    if (!op->has_s && op->cond[0] == '\0' && rd != 15 && rm != 15 && rs != 15 &&
        (!is_mla || rn != 15)) {
        StrBuf p;
        sb_init(&p);
        if (is_mla)
            sb_printf(&p, "(%s * %s + %s)", reg_names[rm], reg_names[rs], reg_names[rn]);
        else
            sb_printf(&p, "(%s * %s)", reg_names[rm], reg_names[rs]);
        item->opt1_rd = rd;
        item->opt1_rhs = p.s;
    }
}

typedef struct {
    int present;    /* 0 none, 1 parsed, -1 invalid */
    int is_imm;
    long long imm;
    int reg;
    int neg;
    ArmShift sh;
    int has_shift;
} ArmOffset;

static void arm_parse_offset(const char *text, const char *shift_text, ArmOffset *o)
{
    const char *p;
    memset(o, 0, sizeof(*o));
    if (!text || !*text)
        return;
    o->present = 1;
    o->reg = -1;
    p = text;
    if (*p == '-') {
        o->neg = 1;
        ++p;
    }
    if (*p == '#') {
        long long value;
        if (!parse_integer(p + 1, &value)) {
            o->present = -1;
            return;
        }
        o->is_imm = 1;
        o->imm = value;
    } else {
        o->reg = arm_reg_of(p);
        if (o->reg < 0) {
            o->present = -1;
            return;
        }
    }
    if (shift_text && *shift_text) {
        arm_parse_shift_text(shift_text, &o->sh);
        if (o->sh.given != 1) {
            o->present = -1;
            return;
        }
        if (o->sh.is_reg && o->sh.reg == 15) {
            o->present = -1;
            return;
        }
        o->has_shift = 1;
    }
}

/* Emit the statements that compute arm_op2 for a register offset. */
static void arm_emit_offset_value(Instruction *item, StrBuf *b, const ArmOffset *o)
{
    (void)item;
    if (o->sh.is_reg)
        arm_mark(o->sh.reg);
    if (o->reg == 15)
        arm_unsupported(item, "pc as a register offset");
    arm_mark(o->reg);
    arm_emit_shifter(b, reg_names[o->reg], &o->sh);
}

static void arm_load_store(Instruction *item, const ArmOpcode *op, ArmTokens *t)
{
    const char *base = op->base;
    int is_load = streq(base, "ldr") || streq(base, "ldrb") || streq(base, "ldrh") ||
                  streq(base, "ldrsb") || streq(base, "ldrsh");
    int size = 2;
    const char *load_expr = "rdata_w";
    int rd;
    const char *addr_text;
    const char *open;
    const char *close;
    char inside[ARG_CAP];
    char after[ARG_CAP];
    ArmTokens parts, ott;
    ArmOffset off;
    int post = 0;
    int pre_wb = 0;
    int base_reg;
    StrBuf b;
    int guarded;
    char delta[ARG_CAP];

    if (streq(base, "ldrb") || streq(base, "strb")) {
        size = 0;
        load_expr = streq(base, "ldrb") ? "{24'b0, rdata_b}" : NULL;
    } else if (streq(base, "ldrh") || streq(base, "strh")) {
        size = 1;
        load_expr = streq(base, "ldrh") ? "{16'b0, rdata_h}" : NULL;
    } else if (streq(base, "ldrsb")) {
        size = 0;
        load_expr = "{{24{rdata_b[7]}}, rdata_b}";
    } else if (streq(base, "ldrsh")) {
        size = 1;
        load_expr = "{{16{rdata_h[15]}}, rdata_h}";
    }
    if (t->count < 2)
        arm_unsupported(item, "missing address operand");
    rd = arm_reg_of(t->text[0]);
    if (rd < 0)
        arm_unsupported(item, "load/store register is not a register");
    if (!is_load && rd == 15)
        arm_unsupported(item, "storing pc is not supported");
    addr_text = t->text[1];
    if (addr_text[0] != '[')
        arm_unsupported(item, "missing [Rn, ...] address");
    open = addr_text + 1;
    close = strchr(open, ']');
    if (!close)
        arm_unsupported(item, "unterminated address bracket");
    arm_span_copy(inside, sizeof(inside), open, close);
    arm_span_copy(after, sizeof(after), close + 1, close + 1 + strlen(close + 1));
    trim(after);
    if (streq(after, "!")) {
        pre_wb = 1;
        after[0] = '\0';
    }
    if (after[0])
        arm_unsupported(item, "unexpected text after the address bracket");
    if (t->count > 2) {
        if (pre_wb)
            arm_unsupported(item, "post-indexed address cannot also be pre-writeback");
        post = 1;
        if (t->count > 4)
            arm_unsupported(item, "too many post-index operands");
    }

    arm_split_commas(inside, &parts);
    if (parts.count < 1)
        arm_unsupported(item, "address bracket has no base register");
    base_reg = arm_reg_of(parts.text[0]);
    if (base_reg < 0)
        arm_unsupported(item, "address base is not a register");
    if (!post) {
        if (parts.count > 3)
            arm_unsupported(item, "too many address parts");
        arm_parse_offset(parts.count > 1 ? parts.text[1] : NULL,
                         parts.count > 2 ? parts.text[2] : NULL, &off);
    } else {
        memset(&ott, 0, sizeof(ott));
        ott.count = t->count - 2;
        if (ott.count >= 2 && t->count > 3)
            ott.count = 2;
        if (t->count >= 3)
            copy_string(ott.text[0], ARG_CAP, t->text[2]);
        if (t->count >= 4)
            copy_string(ott.text[1], ARG_CAP, t->text[3]);
        arm_parse_offset(ott.count >= 1 ? ott.text[0] : NULL,
                         ott.count >= 2 ? ott.text[1] : NULL, &off);
    }
    if (off.present < 0)
        arm_unsupported(item, "unsupported addressing form");
    if (pre_wb && !off.present)
        arm_unsupported(item, "writeback without an offset");

    /* PC-relative word/half/byte literal load: the literal pool lives in the
     * instruction stream and is never part of the data RAM, so resolve it. */
    if (base_reg == 15) {
        uint32_t literal;
        uint32_t address;
        long long delta_imm;
        if (post || pre_wb || !off.present || !off.is_imm || off.neg)
            arm_unsupported(item, "pc-relative address is not a literal load");
        delta_imm = off.imm;
        address = item->pc + 8 + (uint32_t)delta_imm;
        if (!is_load || size != 2)
            arm_unsupported(item, "only word loads may read the literal pool");
        if (!arm_literal_lookup(address, &literal))
            arm_unsupported(item, "pc-relative load outside the literal pool");
        sb_init(&b);
        guarded = arm_cond_begin(&b, op->cond);
        sb_printf(&b, "%s <= 32'h%08X; ", reg_names[rd], literal);
        arm_cond_end(&b, guarded);
        item->body = b.s;
        item->arm_mergeable = op->cond[0] == '\0';
        arm_mark(rd);
        return;
    }

    arm_mark(base_reg);
    arm_mark(rd);
    sb_init(&b);
    guarded = arm_cond_begin(&b, op->cond);
    sb_printf(&b, "if(!valid) begin ");
    if (!off.present) {
        sb_printf(&b, "arm_ea = %s; ", reg_names[base_reg]);
    } else if (off.is_imm) {
        long long d = off.neg ? -off.imm : off.imm;
        if (!post)
            sb_printf(&b, "arm_ea = %s %s %lld; ", reg_names[base_reg],
                      d < 0 ? "-" : "+", d < 0 ? -d : d);
        else {
            sb_printf(&b, "arm_ea = %s; ", reg_names[base_reg]);
            sb_printf(&b, "arm_wb = %s %s %lld; ", reg_names[base_reg],
                      d < 0 ? "-" : "+", d < 0 ? -d : d);
        }
    } else {
        arm_emit_offset_value(item, &b, &off);
        if (!post)
            sb_printf(&b, "arm_ea = %s %s arm_op2; ", reg_names[base_reg],
                      off.neg ? "-" : "+");
        else {
            sb_printf(&b, "arm_ea = %s; ", reg_names[base_reg]);
            sb_printf(&b, "arm_wb = %s %s arm_op2; ", reg_names[base_reg],
                      off.neg ? "-" : "+");
        }
    }
    sb_printf(&b, "addr = arm_ea; valid <= 1; write <= %d; size <= %d; ", !is_load, size);
    if (!is_load)
        sb_printf(&b, "wdata <= %s; ", reg_names[rd]);
    sb_printf(&b, "pc <= pc; end ");
    sb_printf(&b, "else if(valid && !ready) begin pc <= pc; end ");
    sb_printf(&b, "else if(valid && ready) begin valid <= 0; ");
    if (is_load) {
        if (rd == 15) {
            sb_printf(&b, "pc <= %s; ", load_expr);
            item->flags |= INS_CONTROL;
        } else {
            sb_printf(&b, "%s <= %s; ", reg_names[rd], load_expr);
        }
    }
    if (pre_wb)
        sb_printf(&b, "%s <= arm_ea; ", reg_names[base_reg]);
    else if (post)
        sb_printf(&b, "%s <= arm_wb; ", reg_names[base_reg]);
    sb_printf(&b, "end");
    arm_cond_end(&b, guarded);
    item->body = b.s;
    item->flags |= INS_MEMORY;
    item->arm_mergeable = 0;
    (void)delta;
}

static void arm_add_substep_body(Instruction *item, int write, int size,
                                 const char *body)
{
    MspSubstep *sub;
    if (item->substep_count >= MSP_MAX_SUBSTEPS)
        arm_unsupported(item, "more than fifteen register transfers");
    sub = &item->substep[item->substep_count++];
    memset(sub, 0, sizeof(*sub));
    sub->write = write;
    sub->size = size;
    copy_string(sub->custom, sizeof(sub->custom), body);
}

static int arm_multi_mode(const char *base, int *mode)
{
    /* 0 IA, 1 IB, 2 DA, 3 DB */
    if (streq(base, "ldm") || streq(base, "ldmia") || streq(base, "stm") ||
        streq(base, "stmia")) { *mode = 0; return 1; }
    if (streq(base, "ldmib") || streq(base, "stmib")) { *mode = 1; return 1; }
    if (streq(base, "ldmda") || streq(base, "stmda")) { *mode = 2; return 1; }
    if (streq(base, "ldmdb") || streq(base, "stmdb")) { *mode = 3; return 1; }
    return 0;
}

static void arm_multi(Instruction *item, const ArmOpcode *op, ArmTokens *t)
{
    const char *base = op->base;
    int is_load = base[0] == 'l' || streq(base, "pop");
    int is_pushpop = streq(base, "push") || streq(base, "pop");
    int mode = 0;
    int writeback = 0;
    int base_reg = 13;
    int regs[16];
    int n = 0;
    int i, j;
    ArmTokens list;
    const char *list_text;
    const char *base_text = NULL;
    int start_delta, wb_delta;
    const char *base_name;
    StrBuf b;
    int guarded;
    int pc_dest = 0;

    if (is_pushpop) {
        /* push {..} == stmdb sp!, {..}; pop {..} == ldmia sp!, {..} */
        if (streq(base, "push"))
            mode = 3;
        else
            mode = 0;
        writeback = 1;
        base_reg = 13;
        if (t->count != 1)
            arm_unsupported(item, "push/pop expects one register list");
        list_text = t->text[0];
    } else {
        if (!arm_multi_mode(base, &mode))
            arm_unsupported(item, "unknown multiple-transfer mnemonic");
        if (t->count != 2)
            arm_unsupported(item, "expected Rn[!], {reglist}");
        base_text = t->text[0];
        if (base_text[0] && base_text[strlen(base_text) - 1] == '!') {
            char tmp[ARG_CAP];
            arm_span_copy(tmp, sizeof(tmp), base_text, base_text + strlen(base_text) - 1);
            base_reg = arm_reg_of(tmp);
            writeback = 1;
        } else {
            base_reg = arm_reg_of(base_text);
        }
        if (base_reg < 0)
            arm_unsupported(item, "base is not a register");
        if (base_reg == 15)
            arm_unsupported(item, "pc as a multiple-transfer base");
        list_text = t->text[1];
    }
    if (list_text[0] != '{' || list_text[strlen(list_text) - 1] != '}')
        arm_unsupported(item, "expected a {reglist}");
    {
        char inner[ARG_CAP];
        arm_span_copy(inner, sizeof(inner), list_text + 1, list_text + strlen(list_text) - 1);
        arm_split_commas(inner, &list);
    }
    for (i = 0; i < list.count; ++i) {
        int reg = arm_reg_of(list.text[i]);
        if (reg < 0)
            arm_unsupported(item, "register list has an unknown register");
        if (n >= 16)
            arm_unsupported(item, "register list too long");
        regs[n++] = reg;
    }
    if (n == 0)
        arm_unsupported(item, "empty register list");
    /* Sort ascending: address order follows register number. */
    for (i = 1; i < n; ++i)
        for (j = i; j > 0 && regs[j - 1] > regs[j]; --j) {
            int tmp = regs[j];
            regs[j] = regs[j - 1];
            regs[j - 1] = tmp;
        }
    for (i = 0; i < n; ++i) {
        if (regs[i] == base_reg)
            arm_unsupported(item, "base register in the transfer list");
        if (regs[i] == 15 && !is_load)
            arm_unsupported(item, "storing pc is not supported");
    }
    base_name = reg_names[base_reg];
    arm_mark(base_reg);
    for (i = 0; i < n; ++i)
        if (regs[i] != 15)
            arm_mark(regs[i]);

    start_delta = (mode == 0) ? 0 : (mode == 1) ? 4 : (mode == 2) ? (4 - 4 * n) : (-4 * n);
    wb_delta = (mode == 0 || mode == 1) ? 4 * n : -4 * n;

    sb_init(&b);
    guarded = arm_cond_begin(&b, op->cond);
    sb_printf(&b, "if(!valid) begin arm_ea = %s %s %d; arm_wb = %s %s %d; addr = arm_ea; valid <= 1; write <= %d; size <= 2; ",
              base_name, start_delta < 0 ? "-" : "+",
              start_delta < 0 ? -start_delta : start_delta,
              base_name, wb_delta < 0 ? "-" : "+",
              wb_delta < 0 ? -wb_delta : wb_delta, !is_load);
    if (!is_load)
        sb_printf(&b, "wdata <= %s; ", reg_names[regs[0]]);
    sb_printf(&b, "pc <= pc; end ");
    sb_printf(&b, "else if(valid && !ready) begin pc <= pc; end ");
    sb_printf(&b, "else if(valid && ready) begin valid <= 0; ");
    if (is_load) {
        if (regs[0] == 15)
            sb_printf(&b, "pc <= rdata_w; ");
        else
            sb_printf(&b, "%s <= rdata_w; ", reg_names[regs[0]]);
    }
    if (n == 1) {
        if (writeback)
            sb_printf(&b, "%s <= arm_wb; ", base_name);
        if (is_load && regs[0] == 15)
            item->flags |= INS_CONTROL;
        else
            sb_printf(&b, "pc <= 'h%X; ", item->next_pc);
        sb_printf(&b, "end");
    } else {
        sb_printf(&b, "msp_step <= 4'd1; pc <= pc; end");
    }
    if (guarded && n > 1) {
        /* The head state holds pc while its microsteps run, so a conditional
         * instruction that fails its predicate must still fall through. */
        sb_printf(&b, " else pc <= 'h%X;", item->next_pc);
    } else {
        arm_cond_end(&b, guarded);
    }
    item->body = b.s;
    item->flags |= INS_MEMORY;
    item->arm_mergeable = 0;
    pc_dest = is_load && regs[n - 1] == 15;
    if (pc_dest)
        item->flags |= INS_CONTROL;

    for (i = 1; i < n; ++i) {
        StrBuf s;
        sb_init(&s);
        sb_printf(&s, "if(!valid) begin addr = arm_ea + %d; valid <= 1; write <= %d; size <= 2; ",
                  4 * i, !is_load);
        if (!is_load)
            sb_printf(&s, "wdata <= %s; ", reg_names[regs[i]]);
        sb_printf(&s, "pc <= pc; end ");
        sb_printf(&s, "else if(valid && !ready) begin pc <= pc; end ");
        sb_printf(&s, "else if(valid && ready) begin valid <= 0; ");
        if (is_load) {
            if (regs[i] == 15)
                sb_printf(&s, "pc <= rdata_w; ");
            else
                sb_printf(&s, "%s <= rdata_w; ", reg_names[regs[i]]);
        }
        if (i == n - 1) {
            if (writeback)
                sb_printf(&s, "%s <= arm_wb; ", base_name);
            sb_printf(&s, "msp_step <= 4'd0; ");
            if (!(is_load && regs[i] == 15))
                sb_printf(&s, "pc <= 'h%X; ", item->next_pc);
        } else {
            sb_printf(&s, "msp_step <= 4'd%d; pc <= pc; ", i + 1);
        }
        sb_printf(&s, "end");
        arm_add_substep_body(item, !is_load, 2, s.s);
        free(s.s);
    }
}

static void arm_branch(Instruction *item, const ArmOpcode *op, ArmTokens *t)
{
    const char *base = op->base;
    char token[ARG_CAP];
    StrBuf b;
    int guarded;

    sb_init(&b);
    guarded = arm_cond_begin(&b, op->cond);
    if (streq(base, "b") || streq(base, "bl")) {
        char *sp;
        if (t->count < 1)
            arm_unsupported(item, "branch without target");
        arm_span_copy(token, sizeof(token), t->text[0], t->text[0] + strlen(t->text[0]));
        sp = strpbrk(token, " \t");
        if (sp)
            *sp = '\0';
        set_target(item, token);
        item->flags |= INS_CONTROL;
        if (streq(base, "bl")) {
            /* The link register is r14 (objdump's "lr"); the alias must be
             * resolved so the generated module uses its architectural name. */
            arm_mark(14);
            sb_printf(&b, "pc <= 'h%X; %s <= pc + 4; ", item->target,
                      reg_names[14]);
        } else {
            sb_printf(&b, "pc <= 'h%X; ", item->target);
        }
    } else if (streq(base, "bx")) {
        int reg;
        if (t->count != 1)
            arm_unsupported(item, "bx expects one register");
        reg = arm_reg_of(t->text[0]);
        if (reg < 0)
            arm_unsupported(item, "bx target is not a register");
        if (reg == 15)
            arm_unsupported(item, "bx pc is not meaningful in ARM state");
        arm_mark(reg);
        sb_printf(&b, "pc <= %s; ", reg_names[reg]);
        item->flags |= INS_CONTROL;
    } else {
        arm_unsupported(item, "branch mnemonic not modelled");
    }
    arm_cond_end(&b, guarded);
    item->body = b.s;
    item->arm_mergeable = 0;
}

static void translate_arm(Instruction *item)
{
    ArmOpcode op;
    ArmTokens t;
    if (streq(item->op, "nop")) {
        item->body = xstrdup("");
        item->arm_mergeable = 1;
        return;
    }
    if (!arm_decode_opcode(item->op, &op))
        arm_unsupported(item, "mnemonic not modelled by the ARMv4T backend");
    arm_split_commas(item->raw, &t);
    if (t.count < 1 && !streq(op.base, "nop"))
        arm_unsupported(item, "missing operands");
    if (streq(op.base, "b") || streq(op.base, "bl") || streq(op.base, "bx"))
        arm_branch(item, &op, &t);
    else if (streq(op.base, "mul") || streq(op.base, "mla"))
        arm_mul(item, &op, &t);
    else if (streq(op.base, "lsl") || streq(op.base, "lsr") || streq(op.base, "asr") ||
             streq(op.base, "ror") || streq(op.base, "rrx"))
        arm_shift_alias(item, &op, &t);
    else if (op.base[0] == 'l' && !streq(op.base, "lsl") && !streq(op.base, "lsr") &&
             (streq(op.base, "ldm") || streq(op.base, "ldmia") ||
              streq(op.base, "ldmib") || streq(op.base, "ldmda") ||
              streq(op.base, "ldmdb")))
        arm_multi(item, &op, &t);
    else if (streq(op.base, "push") || streq(op.base, "pop") ||
             streq(op.base, "stm") || streq(op.base, "stmia") ||
             streq(op.base, "stmib") || streq(op.base, "stmda") ||
             streq(op.base, "stmdb"))
        arm_multi(item, &op, &t);
    else if (streq(op.base, "ldr") || streq(op.base, "str") ||
             streq(op.base, "ldrb") || streq(op.base, "strb") ||
             streq(op.base, "ldrh") || streq(op.base, "strh") ||
             streq(op.base, "ldrsb") || streq(op.base, "ldrsh"))
        arm_load_store(item, &op, &t);
    else
        arm_dp(item, &op, &t);
    if (t.count >= 1)
        copy_string(item->arg[0], ARG_CAP, item->raw);
    item->argc = t.count >= 1 && item->raw[0] ? 1 : 0;
}

static void arm_parse_line(Instruction *item, char *rest)
{
    char *at = strchr(rest, '@');
    if (at)
        *at = '\0';
    rest = trim(rest);
    copy_string(item->raw, sizeof(item->raw), rest);
}

static void translate_instruction(Instruction *item)
{
    if (target_is_msp430()) {
        translate_msp430(item);
        return;
    }
    if (target_is_arm()) {
        translate_arm(item);
        return;
    }
    static const char *const moves[] = {"mv", "li", "move", NULL};
    static const char *const unary[] = {"not", "neg", "negu", NULL};
    static const char *const binary_names[] = {
        "add", "addi", "addu", "addiu", "and", "andi", "nand", "nandi",
        "or", "ori", "nor", "nori", "xor", "xori", "sll", "slli",
        "sllv", "sllvi", "srl", "srli", "srlv", "srlvi", "sub", "subi",
        "subu", "subiu", "mul", "muli", "mulu", "div", "divi", "divu",
        "rem", "remu", NULL
    };
    static const char *const binary_symbols[] = {
        "+", "+", "+", "+", "&", "&", "~&", "~&",
        "|", "|", "~|", "~|", "^", "^", "<<", "<<",
        "<<", "<<", ">>", ">>", ">>", ">>", "-", "-",
        "-", "-", "*", "*", "*", "/", "/", "/",
        "%", "%", NULL
    };
    static const char *const br1_names[] = {"beqz", "bnez", "bltz", "bgez", "blez", "bgtz", NULL};
    static const char *const br1_ops[] = {" == 0", " != 0", " < 0", " >= 0", " <= 0", " > 0", NULL};
    static const char *const br2_names[] = {"beq", "bne", "blt", "bge", "ble", "bgt", NULL};
    static const char *const br2_ops[] = {"==", "!=", "<", ">=", "<=", ">", NULL};
    static const char *const br3_names[] = {"bltu", "bgeu", "bleu", "bgtu", NULL};
    static const char *const br3_ops[] = {"<", ">=", "<=", ">", NULL};
    const char *op = item->op;
    const char *a0 = arg_at(item, 0);
    const char *a1 = arg_at(item, 1);
    const char *a2 = arg_at(item, 2);
    StrBuf b;
    int i;

    if (op_in(op, moves)) {
        simple_body(item, "%s <= %s;", a0, a1, "");
    } else if (streq(op, "mtlo") || streq(op, "mthi")) {
        simple_body(item, streq(op, "mtlo") ? "LO <= %s;" : "HI <= %s;", a0, "", "");
    } else if (streq(op, "mflo") || streq(op, "mfhi")) {
        simple_body(item, streq(op, "mflo") ? "%s <= LO;" : "%s <= HI;", a0, "", "");
    } else if (streq(op, "zext.b") || streq(op, "zext.h")) {
        simple_body(item, streq(op, "zext.b") ? "%s <= 32'hff & %s;" : "%s <= 32'hffff & %s;", a0, a1, "");
    } else if (op_in(op, unary)) {
        simple_body(item, streq(op, "not") ? "%s <= ~%s;" : "%s <= 0-%s;", a0, a1, "");
    } else {
        for (i = 0; binary_names[i]; ++i) {
            if (streq(op, binary_names[i])) {
                int shifts = strncmp(op, "sl", 2) == 0 || strncmp(op, "sr", 2) == 0;
                int immediate = op[strlen(op) - 1] == 'i';
                /* Signed division and remainder need signed operands; the
                 * unsigned variants and the bitwise/arithmetic ops are the
                 * same bit pattern either way. */
                int signed_div = streq(op, "div") || streq(op, "divi") ||
                                 streq(op, "rem") || streq(op, "remi");
                sb_init(&b);
                if (shifts)
                    sb_printf(&b, "%s <= $unsigned(%s) %s %s;", a0, a1, binary_symbols[i], a2);
                else if (signed_div)
                    sb_printf(&b, "%s <= $signed(%s) %s $signed(%s);", a0, a1, binary_symbols[i], a2);
                else if (immediate)
                    sb_printf(&b, "%s <= $signed(%s) %s $signed(%s);", a0, a1, binary_symbols[i], a2);
                else
                    sb_printf(&b, "%s <= $unsigned(%s) %s $unsigned(%s);", a0, a1, binary_symbols[i], a2);
                item->body = b.s;
                return;
            }
        }
        if (streq(op, "mulh") || streq(op, "mulhu") || streq(op, "mulhsu")) {
            sb_init(&b);
            sb_printf(&b, "%s <= (%s(%s) * %s(%s))>>32;", a0,
                      streq(op, "mulhu") ? "$unsigned" : "$signed", a1,
                      streq(op, "mulh") ? "$signed" : "$unsigned", a2);
            item->body = b.s;
        } else if (streq(op, "sra") || streq(op, "srai") || streq(op, "srav")) {
            simple_body(item, "%s <= $signed(%s) >>> %s;", a0, a1, a2);
        } else if (op_in(op, (const char *const[]){"seq", "sequ", "seqi", "seqiu", "seqz", "sequz", NULL}) ||
                   op_in(op, (const char *const[]){"sne", "sneu", "snei", "sneiu", "snez", "sneuz", NULL}) ||
                   op_in(op, (const char *const[]){"slt", "sltu", "slti", "sltiu", "sltz", "sltuz", NULL}) ||
                   op_in(op, (const char *const[]){"sgt", "sgtu", "sgti", "sgtiu", "sgtz", "sgtuz", NULL})) {
            const char *relation = op[1] == 'e' ? "==" : op[1] == 'n' ? "!=" : op[1] == 'l' ? "<" : ">";
            const char *rhs = strlen(op) >= 3 && op[strlen(op) - 1] == 'z' ? "0" : a2;
            simple_body(item, op[1] == 'e' ? "%s <= (%s == %s) ? 1 : 0;" :
                              op[1] == 'n' ? "%s <= (%s != %s) ? 1 : 0;" :
                              op[1] == 'l' ? "%s <= (%s < %s) ? 1 : 0;" :
                              "%s <= (%s > %s) ? 1 : 0;", a0, a1, rhs);
            (void)relation;
        } else if (streq(op, "lui")) {
            simple_body(item, "%s <= %s << 12;", a0, a1, "");
        } else if (streq(op, "jal")) {
            const char *rd = item->argc >= 2 ? a0 : "ra";
            const char *target = item->argc >= 2 ? a1 : a0;
            char literal[32];
            item->flags |= INS_CONTROL | INS_LINK;
            set_target(item, target);
            simple_body(item, "pc <= %s;", target_literal(item, target, literal), "", "");
            {
                StrBuf link;
                sb_init(&link);
                sb_printf(&link, "%s %s <= pc + 4;", item->body, rd);
                free(item->body);
                item->body = link.s;
            }
        } else if (streq(op, "j") || streq(op, "b")) {
            char literal[32];
            item->flags |= INS_CONTROL;
            set_target(item, a0);
            simple_body(item, "pc <= %s;", target_literal(item, a0, literal), "", "");
        } else if (streq(op, "jalr")) {
            const char *rd, *of, *base;
            if (item->argc >= 3)      { rd = a0; of = a1; base = a2; }
            else if (item->argc == 2) { rd = a1; of = a0; base = a1; }
            else                      { rd = a0; of = "0"; base = "ra"; }
            item->flags |= INS_CONTROL | INS_LINK;
            sb_init(&b);
            sb_printf(&b, "pc <= $signed(%s) + $signed(%s); %s <= pc + 4;", of, base, rd);
            item->body = b.s;
        } else if (streq(op, "jr")) {
            /* `jr 20(t1)` jumps to an offset from a base register; the bare
             * `jr ra` form is just the register.  Only the former can express
             * a computed target, so both operands must survive here. */
            item->flags |= INS_CONTROL;
            if (item->argc >= 2) {
                sb_init(&b);
                sb_printf(&b, "pc <= $signed(%s) + $signed(%s);", a0, a1);
                item->body = b.s;
            } else {
                simple_body(item, "pc <= %s;", a0, "", "");
            }
        } else if (streq(op, "ret")) {
            item->flags |= INS_CONTROL;
            simple_body(item, "pc <= ra;", "", "", "");
        } else {
            for (i = 0; br1_names[i]; ++i) {
                if (streq(op, br1_names[i])) {
                    char literal[32];
                    item->flags |= INS_CONTROL;
                    set_target(item, a1);
                    sb_init(&b);
                    sb_printf(&b, "if($signed(%s)%s) pc <= %s;", a0, br1_ops[i],
                              target_literal(item, a1, literal));
                    item->body = b.s;
                    return;
                }
            }
            for (i = 0; br2_names[i]; ++i) {
                if (streq(op, br2_names[i])) {
                    char literal[32];
                    item->flags |= INS_CONTROL;
                    set_target(item, a2);
                    sb_init(&b);
                    sb_printf(&b, "if($signed(%s) %s $signed(%s)) pc <= %s;", a0, br2_ops[i], a1,
                              target_literal(item, a2, literal));
                    item->body = b.s;
                    return;
                }
            }
            for (i = 0; br3_names[i]; ++i) {
                if (streq(op, br3_names[i])) {
                    char literal[32];
                    item->flags |= INS_CONTROL;
                    set_target(item, a2);
                    sb_init(&b);
                    sb_printf(&b, "if($unsigned(%s) %s $unsigned(%s)) pc <= %s;", a0, br3_ops[i], a1,
                              target_literal(item, a2, literal));
                    item->body = b.s;
                    return;
                }
            }
            if (streq(op, "auipc")) {
                simple_body(item, "%s <= pc + (%s << 12);", a0, a1, "");
            } else if (streq(op, "lw") || streq(op, "lwu")) {
                memory_body(item, a0, a1, a2, 1, 2, "rdata_w");
            } else if (streq(op, "lh") || streq(op, "lhu")) {
                memory_body(item, a0, a1, a2, 1, 1,
                            streq(op, "lhu") ? "{{16{1'b0}},rdata_h}" : "{{16{rdata_h[15]}},rdata_h}");
            } else if (streq(op, "lb") || streq(op, "lbu")) {
                memory_body(item, a0, a1, a2, 1, 0,
                            streq(op, "lbu") ? "{{24{1'b0}},rdata_b}" : "{{24{rdata_b[7]}},rdata_b}");
            } else if (streq(op, "sw") || streq(op, "swu")) {
                memory_body(item, a0, a1, a2, 0, 2, NULL);
            } else if (streq(op, "sh") || streq(op, "shu")) {
                memory_body(item, a0, a1, a2, 0, 1, NULL);
            } else if (streq(op, "sb") || streq(op, "sbu")) {
                memory_body(item, a0, a1, a2, 0, 0, NULL);
            } else if (streq(op, "nop")) {
                item->body = xstrdup("");
            } else {
                fprintf(stderr, "c2hdl: warning: unmapped instruction at %08x: %s\n", item->pc, op);
                item->body = xstrdup("");
                ++unmapped_count;
            }
        }
    }
}

/* A raw encoding field.  RISC-V and ARM print it as one long hex token;
 * MSP430 prints it as space-separated bytes ("2d 4c"), so short even-length
 * tokens count too. */
static int all_hex_token(const char *s, size_t n)
{
    size_t i;
    if (n < 2 || (n % 2) != 0)
        return 0;
    for (i = 0; i < n; ++i)
        if (!is_hex(s[i]))
            return 0;
    return 1;
}

/* MSP430 emits one raw encoding byte per token, always exactly two hex digits.
 * Testing against that width keeps a mnemonic that happens to be all-hex
 * ("addc") from being mistaken for an encoding field. */
static int msp_encoding_token(const char *s, size_t n)
{
    return n == 2 && is_hex(s[0]) && is_hex(s[1]);
}



static void read_assembly(const Config *cfg)
{
    FILE *file = fopen(cfg->input, "r");
    char line[LINE_CAP];
    if (!file) {
        fprintf(stderr, "c2hdl: cannot open %s\n", cfg->input);
        exit(1);
    }
    select_target(cfg->cpu);
    if (!tgt) {
        fprintf(stderr, "c2hdl: unsupported target: %s\n", cfg->cpu);
        exit(2);
    }
    while (fgets(line, sizeof(line), file)) {
        char *text = trim(line);
        char *semi;
        const char *pending_comment = NULL;
        char saved_comment[ARG_CAP];
        const char *after;
        uint32_t address;
        char *p;
        char *token;
        char *rest;
        size_t token_len;
        Instruction *item;
        int i;

        semi = strchr(text, ';');
        if (semi && target_is_msp430()) {
            /* The annotation carries the resolved absolute branch target, the
             * immediate value or the constant-generator hint. */
            copy_string(saved_comment, ARG_CAP, trim(semi + 1));
            pending_comment = saved_comment;
            *semi = '\0';
        } else if (semi) {
            *semi = '\0';
        }
        text = trim(text);
        if (!*text)
            continue;
        if (parse_label_address(text, &address)) {
            add_label(address);
            continue;
        }
        if (!parse_instruction_address(text, &after, &address))
            continue;
        p = trim((char *)after);
        token = p;
        while (*p && !isspace((unsigned char)*p))
            ++p;
        token_len = (size_t)(p - token);
        /* Skip the encoding field before the mnemonic.  RISC-V and ARM emit it
         * as one long hex token; MSP430 emits one token per byte, so keep
         * consuming while the target is MSP430 and the token is still hex. */
        /* The gate itself must use the per-target test, or a mnemonic that is
         * all-hex ("addc") enters the loop and the following operand becomes
         * the opcode. */
        if (target_is_msp430() ? msp_encoding_token(token, token_len)
                               : all_hex_token(token, token_len)) {
            for (;;) {
                p = trim(p);
                token = p;
                while (*p && !isspace((unsigned char)*p))
                    ++p;
                token_len = (size_t)(p - token);
                if (!target_is_msp430() || !msp_encoding_token(token, token_len))
                    break;
            }
        }
        if (!token_len || token_len >= OP_CAP)
            continue;
        if (ins_count) {
            /* The previous instruction ends where this one begins, the only
             * reliable source of its length on a variable-length ISA. */
            ins[ins_count - 1].length = address - ins[ins_count - 1].pc;
            ins[ins_count - 1].next_pc = address;
        }
        rest = trim(p);
        if (target_is_arm() && token_len == 5 &&
            memcmp(token, ".word", 5) == 0) {
            /* Literal pool entry: the instruction stream holds the constant,
             * and a later ldr [pc, #n] resolves against this table. */
            long long value;
            if (!parse_integer(trim(rest), &value)) {
                fprintf(stderr, "c2hdl: unparsable ARM literal at %08X: %s\n",
                        address, rest);
                exit(1);
            }
            arm_add_literal(address, (uint32_t)value);
            continue;
        }
        item = add_instruction(address);
        memcpy(item->op, token, token_len);
        item->op[token_len] = '\0';
        if (streq(item->op, "ruipc"))
            copy_string(item->op, OP_CAP, "auipc");
        if (target_is_arm()) {
            arm_parse_line(item, rest);
            item->length = 4;
            item->next_pc = item->pc + 4;
        } else if (target_is_msp430()) {
            if (pending_comment)
                copy_string(item->comment, ARG_CAP, pending_comment);
            parse_msp430_operands(item, rest);
            msp_resolve_pc_relative(item);
            msp_mark_operands(item);
        } else {
            normalize_args(item, rest);
            for (i = 0; i < item->argc; ++i)
                mark_register(item->arg[i]);
            translate_instruction(item);
        }
    }
    if (ferror(file))
        die("failed while reading assembly");
    (void)fclose(file);
    if (!ins_count)
        die("no objdump instructions found");
    /* MSP430/ARM lowering waits for the parse pass: a call needs the length of
     * the following instruction to push the correct fallthrough address, and
     * multi-transfer ARM instructions expand into substeps here. */
    if (target_is_msp430() || target_is_arm()) {
        size_t i;
        /* The last instruction has no successor address to learn its length
         * from, and a multi-microstep body bakes its fallthrough address into
         * the generated text here.  Resolve it up front instead of in the
         * post-pass, or the last instruction falls through to address 0. */
        for (i = 0; i < ins_count; ++i) {
            if (ins[i].is_second_step || !ins[i].op[0])
                continue;
            if (!ins[i].length)
                ins[i].length = (uint32_t)sentinel_step();
            if (!ins[i].next_pc)
                ins[i].next_pc = ins[i].pc + ins[i].length;
        }
        for (i = 0; i < ins_count; ++i) {
            if (ins[i].is_second_step || ins[i].op[0] == '\0')
                continue; /* literal pool entry: data, not an instruction */
            translate_instruction(&ins[i]);
            if (ins[i].substep_count) {
                /* Each extra microstep becomes its own instruction entry right
                 * after the head, so the emitter folds them into one arm
                 * selected by msp_step.  A state therefore still owns at most
                 * one memory transaction, and the dense state table maps this
                 * PC to one instruction. */
                Instruction parent = ins[i];
                int k;
                for (k = 0; k < parent.substep_count; ++k) {
                    Instruction substep;
                    Instruction *step = &substep;
                    const MspSubstep *sub = &parent.substep[k];
                    StrBuf sb2;
                    memset(step, 0, sizeof(*step));
                    step->pc = parent.pc;
                    step->is_second_step = 1;
                    step->substep_index = k + 1;
                    step->parent_pc = parent.pc;
                    step->successor_pc = parent.next_pc;
                    step->length = parent.length;
                    step->next_pc = parent.next_pc;
                    step->flags |= INS_MEMORY;
                    step->mem_load = !sub->write;
                    step->mem_write = sub->write;
                    step->mem_size = sub->size;
                    copy_string(step->mem_of, ARG_CAP, sub->of);
                    copy_string(step->mem_base, ARG_CAP, sub->base);
                    copy_string(step->mem_rd, ARG_CAP, "msp_tmp");
                    if (sub->custom[0]) {
                        /* ARM builds the complete handshake itself. */
                        step->body = xstrdup(sub->custom);
                        step->mem_load = !sub->write;
                        step->mem_write = sub->write;
                        step->mem_size = sub->size;
                        if (ins_count == ins_cap) {
                            ins_cap = ins_cap ? ins_cap * 2 : 128;
                            ins = xrealloc(ins, ins_cap * sizeof(*ins));
                        }
                        memmove(&ins[i + 2 + k], &ins[i + 1 + k],
                                (ins_count - (i + 1 + k)) * sizeof(*ins));
                        ins[i + 1 + k] = substep;
                        ++ins_count;
                        mark_register("msp_ld");
                        mark_register("msp_tmp");
                        continue;
                    }
                    sb_init(&sb2);
                    /* Hold pc in the waiting branches; only the last microstep
                     * advances the architectural PC, and it clears the step
                     * selector so the next instruction starts at step 0. */
                    sb_printf(&sb2, "if(!valid) begin addr = $signed(%s) + $signed(%s); valid <= 1; write <= %d; size <= %d; ",
                              sub->of, sub->base, sub->write, sub->size);
                    if (sub->write)
                        sb_printf(&sb2, "wdata <= %s; ",
                                  sub->wdata[0] ? sub->wdata : "msp_tmp");
                    sb_printf(&sb2, "pc <= pc; end ");
                    sb_printf(&sb2, "else if(valid && !ready) begin pc <= pc; end ");
                    sb_printf(&sb2, "else if(valid && ready) begin valid <= 0; ");
                    if (!sub->write)
                        sb_printf(&sb2, "%s = rdata_w; ",
                                  sub->rd[0] ? sub->rd : "msp_ld");
                    sb_printf(&sb2, "%s ", sub->effect);
                    if (sub->pc_load)
                        /* The loaded value is the new architectural pc (a call
                         * through a memory operand), not the fallthrough. */
                        sb_printf(&sb2, "msp_step <= 2'd0; pc <= %s;", sub->rd);
                    else if (k + 1 == parent.substep_count)
                        sb_printf(&sb2, "msp_step <= 2'd0; pc <= 'h%X;",
                                  parent.next_pc);
                    else
                        sb_printf(&sb2, "msp_step <= 2'd%d;", k + 2);
                    sb_printf(&sb2, " end");
                    step->body = sb2.s;
                    /* Insert each substep directly after the head and any
                     * previous substep, so the emitter sees them in order. */
                    if (ins_count == ins_cap) {
                        ins_cap = ins_cap ? ins_cap * 2 : 128;
                        ins = xrealloc(ins, ins_cap * sizeof(*ins));
                    }
                    memmove(&ins[i + 2 + k], &ins[i + 1 + k],
                            (ins_count - (i + 1 + k)) * sizeof(*ins));
                    ins[i + 1 + k] = substep;
                    ++ins_count;
                    mark_register("msp_ld");
                    mark_register("msp_tmp");
                }
                i += parent.substep_count;
            }
        }
        /* Re-derive the sequential addresses now that the paired steps exist. */
        for (i = 0; i < ins_count; ++i)
            ins[i].next_pc = ins[i].parent_pc ? ins[i].next_pc
                                             : ins[i].pc + ins[i].length;
    }
    /* Idle detection and the return protocol read this register back. */
    reg_used[entry_register_index()] = 1;
    {
        size_t i;
        for (i = 0; i < ins_count; ++i) {
            /* Every earlier instruction already learned its length from the
             * following address; only the last one needs the sentinel. */
            if (!ins[i].length)
                ins[i].length = (uint32_t)sentinel_step();
            ins[i].next_pc = ins[i].pc + ins[i].length;
        }
    }
}

static void add_c_location(CVariable *variable, uint32_t start, uint32_t end, int reg)
{
    CLocation *location;
    if (reg < 0 || reg >= reg_count() || end <= start)
        return;
    if (variable->location_count == variable->location_cap) {
        variable->location_cap = variable->location_cap ? variable->location_cap * 2 : 4;
        variable->locations = xrealloc(variable->locations,
                                      variable->location_cap * sizeof(*variable->locations));
    }
    location = &variable->locations[variable->location_count++];
    location->start = start;
    location->end = end;
    location->reg = reg;
}

static void commit_c_variable(int kind, const char *function_name, const char *name,
                              int reg, int has_list, uint32_t location_offset,
                              uint32_t function_start, uint32_t function_end)
{
    CVariable *variable;
    if (kind != 2 || !*name || (reg < 0 && !has_list))
        return;
    if (c_variable_count == c_variable_cap) {
        c_variable_cap = c_variable_cap ? c_variable_cap * 2 : 32;
        c_variables = xrealloc(c_variables, c_variable_cap * sizeof(*c_variables));
    }
    variable = &c_variables[c_variable_count++];
    memset(variable, 0, sizeof(*variable));
    variable->function_name = xstrdup(function_name);
    variable->name = xstrdup(name);
    variable->has_location_list = has_list;
    variable->location_offset = location_offset;
    if (reg >= 0 && reg < reg_count())
        add_c_location(variable, function_start, function_end, reg);
}

static const char *readelf_value(char *text)
{
    char *colon = strrchr(text, ':');
    return colon ? trim(colon + 1) : trim(text);
}

static int parse_dwarf_register(const char *text)
{
    const char *op = strstr(text, "DW_OP_reg");
    char *end;
    long value;
    if (!op || !tgt || !tgt->dwarf_registers)
        return -1;
    op += 9;
    value = strtol(op, &end, 10);
    if (end == op || value < 1 || value > 31)
        return -1;
    return register_index(tgt->dwarf_registers[value]);
}

static int c_variable_usable(const CVariable *variable)
{
    size_t i;
    for (i = 0; i < variable->location_count; ++i)
        if (reg_used[variable->locations[i].reg])
            return 1;
    return 0;
}

static size_t usable_c_variable_count(void)
{
    size_t i;
    size_t count = 0;
    for (i = 0; i < c_variable_count; ++i)
        if (c_variable_usable(&c_variables[i]))
            ++count;
    return count;
}

static void assign_c_probe_names(void)
{
    size_t i;
    size_t j;
    for (i = 0; i < c_variable_count; ++i) {
        CVariable *variable = &c_variables[i];
        char *p;
        int suffix = 1;
        (void)snprintf(variable->probe_name, sizeof(variable->probe_name),
                       "c_probe_%s_%s", variable->function_name, variable->name);
        for (p = variable->probe_name; *p; ++p)
            if (!isalnum((unsigned char)*p))
                *p = '_';
        for (j = 0; j < i; ++j) {
            if (streq(variable->probe_name, c_variables[j].probe_name)) {
                char base[PROBE_NAME_CAP];
                char suffix_text[16];
                size_t base_length;
                size_t suffix_length;
                copy_string(base, sizeof(base), variable->probe_name);
                ++suffix;
                (void)snprintf(suffix_text, sizeof(suffix_text), "_%d", suffix);
                base_length = strlen(base);
                suffix_length = strlen(suffix_text);
                if (base_length + suffix_length >= sizeof(variable->probe_name))
                    base_length = sizeof(variable->probe_name) - suffix_length - 1;
                memmove(variable->probe_name, base, base_length);
                memcpy(variable->probe_name + base_length, suffix_text, suffix_length + 1);
                j = (size_t)-1;
            }
        }
    }
}

static int c_location_offset_used(uint32_t offset)
{
    size_t i;
    for (i = 0; i < c_variable_count; ++i)
        if (c_variables[i].has_location_list &&
            c_variables[i].location_offset == offset)
            return 1;
    return 0;
}

static void read_debug_info(const char *path)
{
    FILE *file = fopen(path, "r");
    char line[LINE_CAP];
    char function_name[PROBE_NAME_CAP] = "global";
    char variable_name[PROBE_NAME_CAP] = "";
    uint32_t location_offset = 0;
    uint32_t function_start = 0;
    uint32_t function_end = UINT32_MAX;
    uint32_t active_location_offset = 0;
    uint32_t pending_location_offset = 0;
    int active_location_valid = 0;
    int pending_location_valid = 0;
    int die_kind = 0;
    int direct_reg = -1;
    int has_list = 0;
    if (!file) {
        fprintf(stderr, "c2hdl: cannot open debug info %s\n", path);
        exit(1);
    }
    while (fgets(line, sizeof(line), file)) {
        char *text = trim(line);
        char *attribute;
        /* List separators are structural even when readelf translates its
         * human-readable <End of list> marker. */
        if (!*text) {
            active_location_valid = 0;
            pending_location_valid = 0;
            continue;
        }
        if (strstr(text, "Abbrev Number:") && strstr(text, "DW_TAG_")) {
            commit_c_variable(die_kind, function_name, variable_name, direct_reg,
                              has_list, location_offset, function_start, function_end);
            variable_name[0] = '\0';
            direct_reg = -1;
            has_list = 0;
            location_offset = 0;
            if (strstr(text, "DW_TAG_subprogram")) {
                die_kind = 1;
                function_start = 0;
                function_end = UINT32_MAX;
                copy_string(function_name, sizeof(function_name), "anonymous");
            } else if (strstr(text, "DW_TAG_variable") ||
                       strstr(text, "DW_TAG_formal_parameter")) {
                die_kind = 2;
            } else {
                die_kind = 0;
            }
            continue;
        }
        attribute = strstr(text, "DW_AT_name");
        if (attribute && (die_kind == 1 || die_kind == 2)) {
            const char *value = readelf_value(attribute);
            if (die_kind == 1)
                copy_string(function_name, sizeof(function_name), value);
            else
                copy_string(variable_name, sizeof(variable_name), value);
            continue;
        }
        attribute = strstr(text, "DW_AT_low_pc");
        if (attribute && die_kind == 1) {
            char *colon = strchr(attribute, ':');
            if (colon)
                function_start = (uint32_t)strtoul(colon + 1, NULL, 0);
            continue;
        }
        attribute = strstr(text, "DW_AT_high_pc");
        if (attribute && die_kind == 1) {
            char *colon = strchr(attribute, ':');
            if (colon)
                function_end = function_start + (uint32_t)strtoul(colon + 1, NULL, 0);
            continue;
        }
        attribute = strstr(text, "DW_AT_location");
        if (attribute && die_kind == 2) {
            if (strstr(attribute, "location list")) {
                char *colon = strchr(attribute, ':');
                char *end;
                unsigned long value;
                if (colon) {
                    value = strtoul(colon + 1, &end, 0);
                    if (end != colon + 1) {
                        location_offset = (uint32_t)value;
                        has_list = 1;
                    }
                }
            } else {
                direct_reg = parse_dwarf_register(attribute);
            }
            continue;
        }
        {
            unsigned long offset;
            unsigned long start;
            unsigned long end;
            int reg;
            size_t i;
            if (strstr(text, "<End of list>")) {
                active_location_valid = 0;
                continue;
            }
            /* binutils 2.47 prints DWARF view-based lists on separate lines.
             * Use numeric records and blank separators instead of requiring the
             * English base-address/end-of-list translations. */
            if (sscanf(text, "%lx", &offset) == 1 && strstr(text, "views at")) {
                if (pending_location_valid) {
                    active_location_offset = pending_location_offset;
                    active_location_valid = 1;
                } else if (c_location_offset_used((uint32_t)offset)) {
                    active_location_offset = (uint32_t)offset;
                    active_location_valid = 1;
                }
                pending_location_valid = 0;
                continue;
            }
            if (sscanf(text, "%lx %lx", &offset, &start) == 2 &&
                !strstr(text, "DW_OP_") && c_location_offset_used((uint32_t)offset)) {
                pending_location_offset = (uint32_t)offset;
                pending_location_valid = 1;
                continue;
            }
            if (sscanf(text, "%lx %lx %lx", &offset, &start, &end) == 3 &&
                (reg = parse_dwarf_register(text)) >= 0) {
                for (i = 0; i < c_variable_count; ++i)
                    if (c_variables[i].has_location_list &&
                        c_variables[i].location_offset == (uint32_t)offset)
                        add_c_location(&c_variables[i], (uint32_t)start,
                                       (uint32_t)end, reg);
                continue;
            }
            if (active_location_valid &&
                sscanf(text, "%lx %lx", &start, &end) == 2 &&
                (reg = parse_dwarf_register(text)) >= 0) {
                for (i = 0; i < c_variable_count; ++i)
                    if (c_variables[i].has_location_list &&
                        c_variables[i].location_offset == active_location_offset)
                        add_c_location(&c_variables[i], (uint32_t)start,
                                       (uint32_t)end, reg);
            }
        }
    }
    commit_c_variable(die_kind, function_name, variable_name, direct_reg,
                      has_list, location_offset, function_start, function_end);
    if (ferror(file))
        die("failed while reading debug info");
    (void)fclose(file);
    assign_c_probe_names();
}

static void mark_leaders(void)
{
    size_t i;
    size_t j;
    ins[0].leader = 1;
    for (i = 0; i < label_count; ++i)
        for (j = 0; j < ins_count; ++j)
            if (labels[i] == ins[j].pc)
                ins[j].leader = 1;
    for (i = 0; i < ins_count; ++i) {
        if (!(ins[i].flags & INS_CONTROL))
            continue;
        if (i + 1 < ins_count)
            ins[i + 1].leader = 1;
        if (ins[i].has_target)
            for (j = 0; j < ins_count; ++j)
                if (ins[j].pc == ins[i].target)
                    ins[j].leader = 1;
    }
}

static int pc_width(void)
{
    uint32_t max_pc = 0;
    uint64_t limit;
    int bits = 1;
    size_t i;
    for (i = 0; i < ins_count; ++i)
        if (ins[i].pc > max_pc)
            max_pc = ins[i].pc;
    limit = (uint64_t)max_pc + (uint64_t)sentinel_step();
    while (bits < 32 && ((uint64_t)1 << bits) <= limit)
        ++bits;
    return bits;
}

static uint32_t max_instruction_pc(void)
{
    uint32_t result = 0;
    size_t i;
    for (i = 0; i < ins_count; ++i)
        if (ins[i].pc > result)
            result = ins[i].pc;
    return result;
}

static size_t next_group(size_t first);
static void emit_next_state(FILE *out, const Instruction *item, int blocking, const char *indent);
/* One register definition inside a --opt1 group: the flat RHS text, the
 * destination register, whether it is a plain single assignment, and whether
 * its write still has to be emitted (it escaped, it is seen later, or it could
 * not be spliced). */
typedef struct {
    char *rhs;
    int rd;
    int simple;
    int emit;
} Opt1Atom;
static void emit_opt1_pure_group(FILE *out, const Config *cfg, size_t first,
                                 size_t last, size_t mask_first);
static Opt1Atom *opt1_build_atoms(size_t first, size_t last, size_t mask_first);
static uint32_t opt1_text_writes(const char *text);

/* Dense state index of an architectural pc.  A pc that is not a group leader
 * (a branch target inside a merged run, or a microstep pc) has no state of its
 * own and resolves to the sentinel, which the testbench treats as "run to the
 * next instruction". */
static size_t state_for_pc(uint32_t pc)
{
    size_t first = 0;
    size_t index = 0;
    while (first < ins_count) {
        size_t last = next_group(first);
        if (ins[first].pc == pc)
            return index;
        ++index;
        first = last;
    }
    return scheduled_groups; /* architectural return sentinel or invalid target */
}

static int state_width(void)
{
    int bits = 1;
    size_t states = scheduled_groups + 2; /* normal superstates + two sentinels */
    while (((size_t)1 << bits) < states)
        ++bits;
    return bits;
}

static void emit_state_value(FILE *out, size_t state)
{
    if (state == scheduled_groups)
        fprintf(out, "MEALY_SENTINEL");
    else if (state == scheduled_groups + 1)
        fprintf(out, "MEALY_RETURN");
    else
        fprintf(out, "%lu", (unsigned long)state);
}

static void emit_state_mapping(FILE *out, const Config *cfg, int pc_bits)
{
    size_t first = 0;
    size_t index = 0;
    uint32_t max_pc = max_instruction_pc();
    fprintf(out, "localparam integer MEALY_STATE_BITS = %d;\n", state_width());
    fprintf(out, "localparam [MEALY_STATE_BITS-1:0] MEALY_SENTINEL = %lu;\n",
            (unsigned long)scheduled_groups);
    fprintf(out, "localparam [MEALY_STATE_BITS-1:0] MEALY_RETURN = %lu;\n",
            (unsigned long)(scheduled_groups + 1));
    fprintf(out, "reg [MEALY_STATE_BITS-1:0] mealy_state;\n");
    fprintf(out, "function [%d:0] mealy_state_arch;\n", pc_bits - 1);
    fprintf(out, "  input [MEALY_STATE_BITS-1:0] value;\n  begin\n    case(value)\n");
    while (first < ins_count) {
        size_t last = next_group(first);
        fprintf(out, "      %lu: mealy_state_arch = 'h%X;\n",
                (unsigned long)index, ins[first].pc);
        ++index;
        first = last;
    }
    fprintf(out, "      MEALY_SENTINEL: mealy_state_arch = 'h%X;\n",
            max_pc + (uint32_t)sentinel_step());
    fprintf(out, "      MEALY_RETURN: mealy_state_arch = %s%s;\n",
            reg_names[entry_register_index()], initial_suffix());
    fprintf(out, "      default: mealy_state_arch = 'h%X;\n",
            max_pc + (uint32_t)sentinel_step());
    fprintf(out, "    endcase\n  end\nendfunction\n");
    fprintf(out, "assign %s = mealy_state_arch(mealy_state);\n", cfg->pc);
    fprintf(out, "function [MEALY_STATE_BITS-1:0] mealy_arch_state;\n");
    fprintf(out, "  input [%d:0] value;\n  begin\n    case(value)\n", pc_bits - 1);
    first = 0;
    index = 0;
    while (first < ins_count) {
        size_t last = next_group(first);
        fprintf(out, "      'h%X: mealy_arch_state = %lu;\n",
                ins[first].pc, (unsigned long)index);
        ++index;
        first = last;
    }
    fprintf(out, "      'h%X: mealy_arch_state = MEALY_SENTINEL;\n",
            max_pc + (uint32_t)sentinel_step());
    fprintf(out, "      default: mealy_arch_state = MEALY_SENTINEL;\n");
    fprintf(out, "    endcase\n  end\nendfunction\n");
}

static void emit_register_ports(FILE *out, int initial)
{
    int i;
    for (i = 0; i < reg_count(); ++i)
        if (reg_used[i]) {
            fputs(", ", out);
            if (initial)
                emit_initial_port(out, reg_names[i]);
            else
                fputs(reg_names[i], out);
        }
}

static void emit_initial_registers(FILE *out)
{
    int i;
    for (i = 0; i < reg_count(); ++i) {
        if (!reg_used[i])
            continue;
        fprintf(out, "      %s <= ", reg_names[i]);
        emit_initial_port(out, reg_names[i]);
        fprintf(out, ";\n");
    }
}

static void emit_declared_registers(FILE *out)
{
    int i;
    fprintf(out, "reg [%d:0] zero", msb);
    for (i = 0; i < reg_count(); ++i)
        if (reg_used[i])
            fprintf(out, ", %s", reg_names[i]);
    fprintf(out, ";\n");
    /* The condition codes are one bit each, not data-width registers. */
    if (target_has_flags())
        fprintf(out, "reg sr_n, sr_z, sr_c, sr_v;\n");
    /* Selects which microstep of a paired architectural PC is active. */
    if (target_is_msp430() || target_is_arm())
        fprintf(out, "reg [3:0] msp_step;\n");
    if (target_is_arm()) {
        fprintf(out, "reg [31:0] arm_tmp, arm_op2, arm_op1, arm_ea, arm_wb;\n");
        fprintf(out, "reg [32:0] arm_wide;\n");
        fprintf(out, "reg arm_shc;\n");
        fprintf(out, "function [32:0] arm_shift_fn;\n");
        fprintf(out, "  input [31:0] value;\n  input [2:0] kind;\n");
        fprintf(out, "  input [7:0] amt;\n  input carry_in;\n");
        fprintf(out, "  reg [31:0] r;\n  reg c;\n  integer n;\n  begin\n");
        fprintf(out, "    r = value; c = carry_in; n = 0;\n");
        fprintf(out, "    if (kind == 3'd0) begin\n");
        fprintf(out, "      if (amt == 0) begin r = value; c = carry_in; end\n");
        fprintf(out, "      else if (amt < 32) begin r = value << amt; c = (value >> (32 - amt)) & 1; end\n");
        fprintf(out, "      else if (amt == 32) begin r = 0; c = value[0]; end\n");
        fprintf(out, "      else begin r = 0; c = 0; end\n");
        fprintf(out, "    end else if (kind == 3'd1) begin\n");
        fprintf(out, "      if (amt == 0) begin r = value; c = carry_in; end\n");
        fprintf(out, "      else if (amt < 32) begin r = value >> amt; c = (value >> (amt - 1)) & 1; end\n");
        fprintf(out, "      else if (amt == 32) begin r = 0; c = value[31]; end\n");
        fprintf(out, "      else begin r = 0; c = 0; end\n");
        fprintf(out, "    end else if (kind == 3'd2) begin\n");
        fprintf(out, "      if (amt == 0) begin r = value; c = carry_in; end\n");
        fprintf(out, "      else if (amt < 32) begin r = $signed(value) >>> amt; c = (value >> (amt - 1)) & 1; end\n");
        fprintf(out, "      else begin r = {32{value[31]}}; c = value[31]; end\n");
        fprintf(out, "    end else if (kind == 3'd3) begin\n");
        fprintf(out, "      if (amt == 0) begin r = value; c = carry_in; end\n");
        fprintf(out, "      else begin n = amt & 31;\n");
        fprintf(out, "        if (n == 0) begin r = value; c = value[31]; end\n");
        fprintf(out, "        else begin r = (value >> n) | (value << (32 - n)); c = value[n-1]; end\n");
        fprintf(out, "      end\n");
        fprintf(out, "    end else begin\n");
        fprintf(out, "      r = {carry_in, value[31:1]}; c = value[0];\n");
        fprintf(out, "    end\n");
        fprintf(out, "    arm_shift_fn = {c, r};\n  end\nendfunction\n");
    }
}

static void emit_axi_port_list(FILE *out)
{
    fprintf(out, ", ram_awaddr, ram_awvalid, ram_awready");
    fprintf(out, ", ram_wdata, ram_wstrb, ram_wvalid, ram_wready");
    fprintf(out, ", ram_bresp, ram_bvalid, ram_bready");
    fprintf(out, ", ram_araddr, ram_arvalid, ram_arready");
    fprintf(out, ", ram_rdata, ram_rresp, ram_rvalid, ram_rready");
}

static void emit_axi_port_declarations(FILE *out)
{
    fprintf(out, "output wire [%d:0] ram_awaddr, ram_araddr;\n", msb);
    fprintf(out, "output wire ram_awvalid, ram_wvalid, ram_bready, ram_arvalid, ram_rready;\n");
    fprintf(out, "input ram_awready, ram_wready, ram_bvalid, ram_arready, ram_rvalid;\n");
    fprintf(out, "output wire [31:0] ram_wdata;\noutput wire [3:0] ram_wstrb;\n");
    fprintf(out, "input [31:0] ram_rdata;\ninput [1:0] ram_bresp, ram_rresp;\n");
}

static void emit_axi_adapter_instance(FILE *out, const Config *cfg)
{
    fprintf(out, "%s_axi_lite_master u_axi_lite_master (\n", cfg->top);
    fprintf(out, "  .clk(%s), .rstb(%s),\n", cfg->clk, cfg->rstb);
    fprintf(out, "  .native_valid(valid), .native_write(write), .native_addr(addr), .native_size(size), .native_wdata(wdata),\n");
    fprintf(out, "  .native_rdata(rdata), .native_ready(ready),\n");
    fprintf(out, "  .ram_awaddr(ram_awaddr), .ram_awvalid(ram_awvalid), .ram_awready(ram_awready),\n");
    fprintf(out, "  .ram_wdata(ram_wdata), .ram_wstrb(ram_wstrb), .ram_wvalid(ram_wvalid), .ram_wready(ram_wready),\n");
    fprintf(out, "  .ram_bresp(ram_bresp), .ram_bvalid(ram_bvalid), .ram_bready(ram_bready),\n");
    fprintf(out, "  .ram_araddr(ram_araddr), .ram_arvalid(ram_arvalid), .ram_arready(ram_arready),\n");
    fprintf(out, "  .ram_rdata(ram_rdata), .ram_rresp(ram_rresp), .ram_rvalid(ram_rvalid), .ram_rready(ram_rready)\n);\n");
}

static void emit_axi_adapter_module(FILE *out, const Config *cfg)
{
    fprintf(out, "\nmodule %s_axi_lite_master (\n", cfg->top);
    fprintf(out, "  input clk, input rstb,\n");
    fprintf(out, "  input native_valid, input native_write, input [%d:0] native_addr,\n", msb);
    fprintf(out, "  input [2:0] native_size, input [%d:0] native_wdata,\n", msb);
    fprintf(out, "  output reg [%d:0] native_rdata, output reg native_ready,\n", msb);
    fprintf(out, "  output reg [%d:0] ram_awaddr, output reg ram_awvalid, input ram_awready,\n", msb);
    fprintf(out, "  output reg [31:0] ram_wdata, output reg [3:0] ram_wstrb,\n");
    fprintf(out, "  output reg ram_wvalid, input ram_wready,\n");
    fprintf(out, "  input [1:0] ram_bresp, input ram_bvalid, output reg ram_bready,\n");
    fprintf(out, "  output reg [%d:0] ram_araddr, output reg ram_arvalid, input ram_arready,\n", msb);
    fprintf(out, "  input [31:0] ram_rdata, input [1:0] ram_rresp, input ram_rvalid, output reg ram_rready\n);\n");
    fprintf(out, "reg busy, write_pending, wait_drop, aw_sent, w_sent;\nreg [1:0] offset;\n");
    fprintf(out, "always @(negedge rstb or posedge clk) begin\n");
    fprintf(out, "  if (!rstb) begin\n");
    fprintf(out, "    busy <= 0; write_pending <= 0; wait_drop <= 0; aw_sent <= 0; w_sent <= 0; offset <= 0;\n");
    fprintf(out, "    ram_awvalid <= 0; ram_wvalid <= 0; ram_bready <= 0; ram_arvalid <= 0; ram_rready <= 0;\n");
    fprintf(out, "    native_ready <= 0; native_rdata <= 0; ram_awaddr <= 0; ram_araddr <= 0; ram_wdata <= 0; ram_wstrb <= 0;\n");
    fprintf(out, "  end else begin\n");
    fprintf(out, "    native_ready <= 0;\n");
    fprintf(out, "    if (!busy) begin\n");
    fprintf(out, "      if (wait_drop) begin if (!native_valid) wait_drop <= 0; end\n");
    fprintf(out, "      else if (native_valid) begin\n");
    fprintf(out, "        busy <= 1; write_pending <= native_write; offset <= native_addr[1:0];\n");
    fprintf(out, "        if (native_write) begin\n");
    fprintf(out, "          ram_awaddr <= {native_addr[%d:2],2'b00}; ram_wdata <= native_wdata[31:0] << (8*native_addr[1:0]);\n", msb);
    if (target_is_msp430())
        /* MSP430 size is 1 for a byte and 2 for a 16-bit word, where the
         * RISC-V targets use the log2 width code 0/1/2. */
        fprintf(out, "          ram_wstrb <= ((native_size == 2 ? 4'b0011 : 4'b0001) << native_addr[1:0]);\n");
    else
        fprintf(out, "          ram_wstrb <= (native_size == 2 ? 4'b1111 : native_size == 1 ? 4'b0011 : 4'b0001) << native_addr[1:0];\n");
    fprintf(out, "          ram_awvalid <= 1; ram_wvalid <= 1; ram_bready <= 0; aw_sent <= 0; w_sent <= 0;\n");
    fprintf(out, "        end else begin\n");
    fprintf(out, "          ram_araddr <= {native_addr[%d:2],2'b00}; ram_arvalid <= 1; ram_rready <= 0;\n", msb);
    fprintf(out, "        end\n      end\n");
    fprintf(out, "    end else if (write_pending) begin\n");
    fprintf(out, "      if (ram_awvalid && ram_awready) begin ram_awvalid <= 0; aw_sent <= 1; end\n");
    fprintf(out, "      if (ram_wvalid && ram_wready) begin ram_wvalid <= 0; w_sent <= 1; end\n");
    fprintf(out, "      if ((aw_sent || (ram_awvalid && ram_awready)) && (w_sent || (ram_wvalid && ram_wready))) ram_bready <= 1;\n");
    fprintf(out, "      if (ram_bvalid && ram_bready) begin ram_bready <= 0; busy <= 0; wait_drop <= 1; native_ready <= 1; end\n");
    fprintf(out, "    end else begin\n");
    fprintf(out, "      if (ram_arvalid && ram_arready) begin ram_arvalid <= 0; ram_rready <= 1; end\n");
    fprintf(out, "      if (ram_rvalid && ram_rready) begin native_rdata <= ram_rdata >> (8*offset); ram_rready <= 0; busy <= 0; wait_drop <= 1; native_ready <= 1; end\n");
    fprintf(out, "    end\n  end\nend\nendmodule\n");
    (void)cfg;
}

static void emit_header(FILE *out, const Config *cfg, int pc_bits)
{
    uint32_t max_pc = max_instruction_pc();
    int i;
    int first = 1;
    fprintf(out, "module %s (%s, %s, %s, %s, %s, %s0",
            cfg->top, cfg->clk, cfg->rstb, cfg->setb, cfg->idle, cfg->pc, cfg->pc);
    if (cfg->axi)
        emit_axi_port_list(out);
    else
        fprintf(out, ", addr, size, valid, write, wdata, rdata, ready");
    emit_register_ports(out, 1);
    fprintf(out, ");\n");
    fprintf(out, "input %s, %s;\n", cfg->clk, cfg->rstb);
    fprintf(out, "input %s;\n", cfg->setb);
    fprintf(out, "output reg %s;\n", cfg->idle);
    fprintf(out, use_optimized(cfg) ? "output wire [%d:0] %s;\n" : "output reg [%d:0] %s;\n",
            pc_bits - 1, cfg->pc);
    fprintf(out, "input [%d:0] %s0;\n", pc_bits - 1, cfg->pc);
    if (cfg->axi) {
        fprintf(out, "reg [%d:0] addr;\nreg [2:0] size;\nreg valid, write;\n", msb);
        fprintf(out, "reg [%d:0] wdata;\nwire [%d:0] rdata;\nwire ready;\n", msb, msb);
        emit_axi_port_declarations(out);
    } else {
        fprintf(out, "output reg [%d:0] addr;\n", msb);
        fprintf(out, "output reg [2:0] size;\n");
        fprintf(out, "output reg valid, write;\n");
        fprintf(out, "output reg [%d:0] wdata;\n", msb);
        fprintf(out, "input [%d:0] rdata;\n", msb);
        fprintf(out, "input ready;\n");
    }
    fprintf(out, "input [%d:0] ", msb);
    for (i = 0; i < reg_count(); ++i) {
        if (reg_used[i]) {
            fputs(first ? "" : ", ", out);
            emit_initial_port(out, reg_names[i]);
            first = 0;
        }
    }
    fprintf(out, ";\n");
    fprintf(out, "wire [31:0] rdata_w = rdata;\n");
    fprintf(out, "wire [15:0] rdata_h = rdata;\n");
    fprintf(out, "wire [ 7:0] rdata_b = rdata;\n");
    emit_declared_registers(out);
    if (use_optimized(cfg))
        emit_state_mapping(out, cfg, pc_bits);
    fprintf(out, "always@(negedge %s or posedge %s) begin\n", cfg->rstb, cfg->clk);
    fprintf(out, "  if(!%s) begin\n", cfg->rstb);
    fprintf(out, "    zero <= %d'd0;\n", msb + 1);
    if (target_has_flags())
        fprintf(out, "    sr_n <= 1'b0; sr_z <= 1'b0; sr_c <= 1'b0; sr_v <= 1'b0;\n");
    if (target_is_msp430() || target_is_arm())
        fprintf(out, "    msp_step <= 4'd0;\n");
    fprintf(out, "    %s <= 1;\n", cfg->idle);
    fprintf(out, "    valid <= 0;\n    write <= 0;\n    size <= 0;\n    addr = 0;\n");
    if (use_optimized(cfg))
        fprintf(out, "    mealy_state <= 0;\n");
    fprintf(out, "  end\n");
    fprintf(out, "  else begin\n    zero <= %d'd0;\n", msb + 1);
    fprintf(out, "    if(!%s) begin\n", cfg->setb);
    if (use_optimized(cfg))
        fprintf(out, "      mealy_state <= (%s0 == %s%s) ? MEALY_RETURN : (%s0 > 'h%X) ? MEALY_SENTINEL : mealy_arch_state(%s0);\n",
                cfg->pc, reg_names[entry_register_index()], initial_suffix(),
                cfg->pc, max_pc, cfg->pc);
    else
        fprintf(out, "      %s <= (%s0 > 'h%X) ? 'h%X + %d : %s0;\n",
                cfg->pc, cfg->pc, max_pc, max_pc, sentinel_step(), cfg->pc);
    emit_initial_registers(out);
    if (target_is_msp430() || target_is_arm())
        fprintf(out, "      msp_step <= 4'd0;\n");
    fprintf(out, "      %s <= 0;\n    end\n", cfg->idle);
    fprintf(out, "    else if(!%s) begin\n", cfg->idle);
    if (use_optimized(cfg))
        fprintf(out, "      // c2hdl: every optimized superstate assigns its successor explicitly\n");
    else
        fprintf(out, "      %s <= (%s > 'h%X) ? 'h%X + %d : %s + %d;\n",
                cfg->pc, cfg->pc, max_pc, max_pc, sentinel_step(), cfg->pc,
                sentinel_step());
    fprintf(out, "      if(%s == %s%s) %s <= 1;\n", cfg->pc,
            reg_names[entry_register_index()], initial_suffix(), cfg->idle);
    fprintf(out, use_optimized(cfg) ? "      case(mealy_state)\n" : "      case(%s)\n", cfg->pc);
}

static void emit_footer(FILE *out, const Config *cfg)
{
    if (use_optimized(cfg))
        fprintf(out, "        default : mealy_state <= mealy_state;\n");
    else
        fprintf(out, "        default : %s <= %s;\n", cfg->pc, cfg->pc);
    fprintf(out, "      endcase\n    end\n  end\nend\n");
    if (cfg->axi)
        emit_axi_adapter_instance(out, cfg);
    fprintf(out, "endmodule\n");
    if (cfg->axi)
        emit_axi_adapter_module(out, cfg);
}

static void emit_body(FILE *out, const char *body, int blocking)
{
    const char *p = body;
    while (*p) {
        if (blocking && p[0] == '<' && p[1] == '=') {
            fputc('=', out);
            p += 2;
        } else {
            fputc(*p, out);
            ++p;
        }
    }
}

/* Emit an instruction body under the dense `mealy_state` scheduling.  The
 * target bodies were written against the flat `pc` register, where
 * `pc <= <expr>` selects the next instruction.  Under dense scheduling `pc`
 * is a wire driven by the state table, so each such assignment becomes
 * `mealy_state <= <state table lookup of expr>`; the literal `pc <= 'hNNNN`
 * form becomes the dense state of that instruction, `pc <= pc` (the hold used
 * while a memory transaction waits for ready) keeps the current state, and a
 * computed target such as `pc <= msp_ret` goes through the same pc->state
 * function.  Anything else is a converter bug and aborts. */
static void emit_state_body(FILE *out, const Instruction *item, const char *body,
                            int blocking, uint32_t self_pc)
{
    const char *p = body;
    while (*p) {
        if (p[0] == 'p' && p[1] == 'c' && p[2] == ' ' && p[3] == '<' && p[4] == '=') {
            const char *value = p + 5;
            char expr[ARG_CAP];
            size_t len;
            const char *stop;
            const char *assign_op = blocking ? "=" : "<=";
            while (isspace((unsigned char)*value))
                ++value;
            stop = strchr(value, ';');
            if (!stop)
                die("internal error: dense state body has an unterminated pc assignment");
            len = (size_t)(stop - value);
            if (len + 1 >= sizeof(expr))
                die("internal error: dense state pc assignment is too long");
            memcpy(expr, value, len);
            expr[len] = '\0';
            trim(expr);
            if (streq(expr, "pc")) {
                /* Hold the current state: a memory transaction waiting for
                 * ready, or a microstep that must not advance yet. */
                fprintf(out, "mealy_state %s mealy_state; ", assign_op);
            } else if (expr[0] == '\'' || (expr[0] >= '0' && expr[0] <= '9')) {
                /* A Verilog-sized literal: `'h48` is hex, `16'd12` is decimal.
                 * Strip the size/precision prefix and parse with the matching
                 * base so the address digits are not misread. */
                const char *digits = expr;
                int base = 10;
                uint32_t target;
                if (digits[0] == '\'') {
                    digits += 2; /* skip "'h" */
                    base = 16;
                } else {
                    const char *tick = strchr(digits, '\'');
                    if (tick) {
                        digits = tick + 1; /* skip "16'd" / "8'h" etc. */
                        if (tick[1] == 'h' || tick[1] == 'H')
                            base = 16;
                    }
                }
                target = (uint32_t)strtoul(digits, NULL, base);
                fprintf(out, "mealy_state %s %lu; ", assign_op,
                        (unsigned long)state_for_pc(target));
            } else if (target_is_msp430() || target_is_arm()) {
                /* A computed architectural address (a popped return value, a
                 * branch register): map it through the dense pc->state table. */
                fprintf(out, "mealy_state %s mealy_arch_state(%s); ", assign_op, expr);
            } else {
                die("internal error: dense state body has an unhandled pc target");
            }
            p = stop + 1;
            continue;
        }
        if (blocking && p[0] == '<' && p[1] == '=') {
            fputc('=', out);
            p += 2;
        } else {
            fputc(*p, out);
            ++p;
        }
    }
    (void)self_pc;
    (void)item;
}

static void emit_debug(FILE *out, const Config *cfg, const Instruction *item)
{
    int i;
    if (!cfg->debug)
        return;
    fprintf(out, "    // %08X: %s", item->pc, item->op);
    for (i = 0; i < item->argc; ++i)
        fprintf(out, " %s", item->arg[i]);
    fputc('\n', out);
}

/* The case label of a paired store half.  It shares the parent's architectural
 * PC but must not collide with the parent's label, so the internal step index is
 * appended and the dense state table still maps one PC to one instruction. */
/* The shared fallthrough of a state: advance by this instruction's own length.
 * RISC-V keeps its "+4 default" form; variable-length targets emit it always. */
static void emit_baseline_fallthrough(FILE *out, const Config *cfg,
                                      const Instruction *item)
{
    if (target_is_riscv()) {
        if (item->next_pc != item->pc + 4)
            fprintf(out, "%s <= %s + %u; ", cfg->pc, cfg->pc,
                    item->next_pc - item->pc);
    } else {
        fprintf(out, "%s <= %s + %u; ", cfg->pc, cfg->pc,
                item->next_pc - item->pc);
    }
}


static void emit_baseline_group(FILE *out, const Config *cfg, size_t first, size_t last)
{
    size_t i;
    int dense = use_optimized(cfg);
    for (i = first; i < last; ++i) {
        emit_debug(out, cfg, &ins[i]);
        if (ins[i].is_second_step)
            continue; /* folded into its parent's arm below */
        if (i + 1 < last && ins[i + 1].is_second_step) {
            /* The head and its substeps share one architectural PC and are
             * selected by msp_step: 0 is the head, k is substep k.  Only the
             * last substep advances pc; the others hold it. */
            size_t step;
            size_t state = dense ? state_for_pc(ins[i].pc) : 0;
            if (dense)
                fprintf(out, "      %lu : begin case(msp_step)\n", (unsigned long)state);
            else
                fprintf(out, "'h%08X : begin case(msp_step)\n", ins[i].pc);
            for (step = i; step < last; ++step) {
                if (step != i && !ins[step].is_second_step)
                    break;
                fprintf(out, "  %d: begin ", (int)(step - i));
                /* Every microstep holds the state by default: the outer
                 * fallthrough advances it, and a microstep that does not assign
                 * the successor itself would otherwise fall through on the
                 * first ready cycle and skip the remaining microsteps.  The
                 * final microstep overrides this with its own successor. */
                if (dense) {
                    fprintf(out, "mealy_state <= mealy_state; ");
                    emit_state_body(out, &ins[step], ins[step].body, 0, ins[step].pc);
                } else {
                    fprintf(out, "%s <= %s; ", cfg->pc, cfg->pc);
                    emit_body(out, ins[step].body, 0);
                }
                fprintf(out, " end\n");
            }
            if (dense)
                fprintf(out, "  default: begin mealy_state <= mealy_state; end\n");
            else
                fprintf(out, "  default: begin %s <= %s; end\n", cfg->pc, cfg->pc);
            fprintf(out, " endcase end\n");
            while (i + 1 < last && ins[i + 1].is_second_step)
                ++i;
            continue;
        }
        if (dense) {
            size_t state = state_for_pc(ins[i].pc);
            fprintf(out, "      %lu : begin ", (unsigned long)state);
            /* Mirror the flat fallthrough: a default non-blocking advance to
             * the successor state, which a body that assigns the state itself
             * (a memory hold, a branch target) overrides by ordering.  The
             * body is emitted with non-blocking state assignments so the last
             * one wins, exactly as `pc <= pc + len` followed by `pc <= pc`
             * does in the flat path. */
            emit_next_state(out, &ins[i], 0, "    ");
            emit_state_body(out, &ins[i], ins[i].body, 0, ins[i].pc);
            fprintf(out, " end\n");
        } else {
            fprintf(out, "'h%08X : begin ", ins[i].pc);
            emit_baseline_fallthrough(out, cfg, &ins[i]);
            emit_body(out, ins[i].body, 0);
            fprintf(out, " end\n");
        }
    }
}

/* MSP430 --opt: keep `pc` as the state register and merge a straight-line run of
 * pure instructions into one state.  The blocking assignments form the
 * combinational dataflow chain; the shared fallthrough is replaced by an explicit
 * branch to the next instruction's address. */
static void emit_msp_optimized_group(FILE *out, const Config *cfg,
                                     size_t first, size_t last)
{
    size_t i;
    /* Under dense `mealy_state` scheduling the case label is the group's
     * state index, the bodies are rewritten so their `pc <=` assignments select
     * the successor state, and the shared fallthrough becomes one explicit
     * `mealy_state <=` transition.  In --no-opt the flat `pc` register is the
     * case selector and the old path is kept. */
    if (use_optimized(cfg)) {
        size_t has_memory = 0;
        size_t j;
        for (j = first; j < last; ++j)
            if (ins[j].flags & (INS_MEMORY | INS_CONTROL))
                has_memory = 1;
        /* A memory or control instruction owns its state and must keep the
         * non-blocking ready handshake, so it falls back to the dense baseline
         * path.  ARM additionally refuses to merge an instruction that reads the
         * pc (rd==15, rm==15) or is predicated, matching the flat path's
         * `arm_mergeable` guard.  Only a pure straight-line run shares one
         * blocking chain. */
        if (target_is_arm()) {
            for (j = first; j < last; ++j)
                if (!ins[j].arm_mergeable)
                    has_memory = 1;
        }
        if (!has_memory && last > first) {
            size_t group_state = state_for_pc(ins[first].pc);
            if (cfg->opt1 && (target_is_msp430() || target_is_arm())) {
                /* The whole run is one blocking chain, so a plain register
                 * assignment can be forwarded into its consumer and a dead
                 * write dropped, exactly as on RISC-V.  ARM's flag-free
                 * data-processing instructions carry their plain form in
                 * opt1_rhs; everything else keeps its body text. */
                size_t count = last - first;
                Opt1Atom *atoms = opt1_build_atoms(first, last, first);
                size_t k;
                emit_debug(out, cfg, &ins[first]);
                fprintf(out, "      %lu : begin ",
                        (unsigned long)group_state);
                for (k = 0; k < count; ++k) {
                    const Instruction *item = &ins[first + k];
                    if (k != 0)
                        emit_debug(out, cfg, item);
                    if (!atoms[k].simple) {
                        emit_state_body(out, item, item->body, 1, item->pc);
                        fputc(' ', out);
                    } else if (atoms[k].emit) {
                        fprintf(out, "%s = %s; ",
                                reg_names[atoms[k].rd], atoms[k].rhs);
                        free(atoms[k].rhs);
                    } else {
                        /* A line comment here would swallow the state
                         * transition that shares this line, so the dropped
                         * write is only counted. */
                        free(atoms[k].rhs);
                    }
                }
                emit_next_state(out, &ins[last - 1], 1, "      ");
                fprintf(out, " end\n");
                free(atoms);
                return;
            }
            emit_debug(out, cfg, &ins[first]);
            fprintf(out, "      %lu : begin ", (unsigned long)group_state);
            for (i = first; i < last; ++i) {
                if (i != first)
                    emit_debug(out, cfg, &ins[i]);
                emit_state_body(out, &ins[i], ins[i].body, 1, ins[i].pc);
                fputc(' ', out);
            }
            emit_next_state(out, &ins[last - 1], 1, "      ");
            fprintf(out, " end\n");
            return;
        }
        emit_baseline_group(out, cfg, first, last);
        return;
    }
    if (last <= first + 1 || ins[first].is_second_step ||
        ins[first + 1].is_second_step ||
        (ins[first].flags & (INS_MEMORY | INS_CONTROL))) {
        emit_baseline_group(out, cfg, first, last);
        return;
    }
    if (target_is_arm()) {
        /* Only instructions that translate to an unconditional straight-line
         * register assignment may share one blocking chain. */
        for (i = first; i < last; ++i)
            if (!ins[i].arm_mergeable) {
                emit_baseline_group(out, cfg, first, last);
                return;
            }
    }
    emit_debug(out, cfg, &ins[first]);
    fprintf(out, "'h%08X : begin ", ins[first].pc);
    for (i = first; i < last; ++i) {
        if (i != first)
            emit_debug(out, cfg, &ins[i]);
        emit_body(out, ins[i].body, 1);
        fputc(' ', out);
    }
    fprintf(out, "%s <= 'h%X; end\n", cfg->pc, ins[last - 1].next_pc);
}


static void emit_next_state(FILE *out, const Instruction *item, int blocking, const char *indent)
{
    fprintf(out, "%smealy_state %s ", indent, blocking ? "=" : "<=");
    emit_state_value(out, state_for_pc(item->next_pc));
    fprintf(out, ";\n");
}

static void emit_dynamic_state(FILE *out, const char *expression, int blocking)
{
    if (target_is_msp430() || target_is_arm()) {
        /* The target is an architectural address carried in a register or
         * summed from one, so map it through the same dense pc->state table
         * the sequential path uses. */
        fprintf(out, "mealy_state %s mealy_arch_state(%s);",
                blocking ? "=" : "<=", expression);
        return;
    }
    fprintf(out, "mealy_state %s ((%s) == %s%s) ? MEALY_RETURN : mealy_arch_state(%s);",
            blocking ? "=" : "<=", expression,
            reg_names[entry_register_index()], initial_suffix(), expression);
}

static void emit_control_instruction(FILE *out, const Instruction *item, int blocking)
{
    const char *assignment;
    if (item->flags & INS_LINK) {
        if (streq(item->op, "jal")) {
            const char *rd = item->argc >= 2 ? item->arg[0] : "ra";
            fprintf(out, "mealy_state %s ", blocking ? "=" : "<=");
            emit_state_value(out, state_for_pc(item->target));
            fprintf(out, "; %s <= pc + 4;", rd);
        } else {
            const char *rd, *of, *base;
            if (item->argc >= 3)      { rd = item->arg[0]; of = item->arg[1]; base = item->arg[2]; }
            else if (item->argc == 2) { rd = item->arg[1]; of = item->arg[0]; base = item->arg[1]; }
            else                      { rd = item->arg[0]; of = "0"; base = "ra"; }
            char expression[2 * ARG_CAP + 32];
            (void)snprintf(expression, sizeof(expression), "$signed(%s) + $signed(%s)", of, base);
            emit_dynamic_state(out, expression, blocking);
            fprintf(out, " %s <= pc + 4;", rd);
        }
        return;
    }
    if (item->has_target) {
        assignment = strstr(item->body, "pc <=");
        if (!assignment)
            die("internal error: direct control assignment not found");
        fprintf(out, "%.*smealy_state %s ", (int)(assignment - item->body), item->body,
                blocking ? "=" : "<=");
        emit_state_value(out, state_for_pc(item->target));
        fprintf(out, ";");
        return;
    }
    /* jr and ret both store their target as `pc <= <expression>;`; the
     * expression may be a sum (`jr 20(t1)`), so read it back rather than
     * assuming the target is a single register operand. */
    if (streq(item->op, "ret") || streq(item->op, "jr")) {
        const char *start = strstr(item->body, "pc <=");
        const char *stop;
        char expression[ARG_CAP];
        size_t length;
        if (!start)
            die("internal error: dynamic control has no target assignment");
        start += strlen("pc <=");
        while (isspace((unsigned char)*start))
            ++start;
        stop = strchr(start, ';');
        if (!stop)
            die("internal error: dynamic control target is unterminated");
        length = (size_t)(stop - start);
        if (length >= sizeof(expression))
            die("internal error: dynamic control target is too long");
        memcpy(expression, start, length);
        expression[length] = 0;
        emit_dynamic_state(out, expression, blocking);
    } else {
        die("internal error: unsupported dynamic control instruction");
    }
}

static void emit_pure_instruction(FILE *out, const Config *cfg, const Instruction *item)
{
    emit_debug(out, cfg, item);
    fputs("    ", out);
    if (item->flags & INS_CONTROL) {
        emit_next_state(out, item, 1, "");
        fputs("    ", out);
        emit_control_instruction(out, item, 1);
        fputc('\n', out);
    } else if (streq(item->op, "auipc")) {
        /* AUIPC needs the original architectural address, not the dense state. */
        fprintf(out, "%s = 'h%X + (%s << 12);\n", item->arg[0], item->pc, item->arg[1]);
    } else if (item->body && *item->body) {
        emit_body(out, item->body, 1);
        fputc('\n', out);
    }
}

/* Return a simple architectural-register assignment and its RHS source range. */
static int opt1_simple_assignment(const Instruction *item, int *rd,
                                  const char **rhs_begin, const char **rhs_end)
{
    const char *assignment;
    const char *begin;
    const char *end;
    char lhs[ARG_CAP];
    size_t length;
    if (item->opt1_rhs) {
        *rd = item->opt1_rd;
        *rhs_begin = item->opt1_rhs;
        *rhs_end = item->opt1_rhs + strlen(item->opt1_rhs);
        return 1;
    }
    if (!item->body || !(assignment = strstr(item->body, "<=")) ||
        strstr(assignment + 2, "<="))
        return 0;
    begin = item->body;
    while (begin < assignment && isspace((unsigned char)*begin))
        ++begin;
    end = assignment;
    while (end > begin && isspace((unsigned char)end[-1]))
        --end;
    length = (size_t)(end - begin);
    if (!length || length >= sizeof(lhs))
        return 0;
    memcpy(lhs, begin, length);
    lhs[length] = '\0';
    *rd = register_index(lhs);
    if (*rd < 0)
        return 0;
    begin = assignment + 2;
    while (*begin && isspace((unsigned char)*begin))
        ++begin;
    end = item->body + strlen(item->body);
    while (end > begin && isspace((unsigned char)end[-1]))
        --end;
    if (end > begin && end[-1] == ';')
        --end;
    while (end > begin && isspace((unsigned char)end[-1]))
        --end;
    *rhs_begin = begin;
    *rhs_end = end;
    return 1;
}

static uint32_t opt1_register_reads(const char *begin, const char *end)
{
    uint32_t reads = 0;
    const char *p = begin;
    while (p < end) {
        char token[ARG_CAP];
        size_t length = 0;
        int reg;
        if (!(isalpha((unsigned char)*p) || *p == '_')) {
            ++p;
            continue;
        }
        while (p < end && (isalnum((unsigned char)*p) || *p == '_')) {
            if (length + 1 < sizeof(token))
                token[length++] = *p;
            ++p;
        }
        token[length] = '\0';
        reg = register_index(token);
        if (reg >= 0)
            reads |= (uint32_t)1u << reg;
    }
    return reads;
}

static void opt1_instruction_access(const Instruction *item,
                                    uint32_t *reads, uint32_t *writes)
{
    const char *rhs_begin;
    const char *rhs_end;
    int rd;
    *reads = 0;
    *writes = 0;
    if (item->flags & INS_MEMORY) {
        int base = register_index(item->mem_base);
        int data = register_index(item->mem_rd);
        if (base >= 0)
            *reads |= (uint32_t)1u << base;
        if (!target_is_riscv() && item->body) {
            /* An MSP430 ALU instruction whose source is in memory accumulates
             * into a register (`msp_tmp = (r4 + msp_ld); ... r4 <= msp_tmp;`),
             * so the body reads registers the mem_* fields do not mention. */
            *reads |= opt1_register_reads(item->body,
                                          item->body + strlen(item->body));
            *writes |= opt1_text_writes(item->body);
        }
        if (item->mem_load) {
            if (data >= 0)
                *writes |= (uint32_t)1u << data;
        } else if (data >= 0) {
            *reads |= (uint32_t)1u << data;
        }
        return;
    }
    if (item->flags & INS_CONTROL) {
        if (streq(item->op, "jal")) {
            rd = register_index(item->argc >= 2 ? item->arg[0] : "ra");
            if (rd >= 0)
                *writes |= (uint32_t)1u << rd;
        } else if (streq(item->op, "jalr")) {
            const char *rd_name;
            const char *base;
            if (item->argc >= 3)      { rd_name = item->arg[0]; base = item->arg[2]; }
            else if (item->argc == 2) { rd_name = item->arg[1]; base = item->arg[1]; }
            else                      { rd_name = item->arg[0]; base = "ra"; }
            rd = register_index(rd_name);
            if (rd >= 0)
                *writes |= (uint32_t)1u << rd;
            rd = register_index(base);
            if (rd >= 0)
                *reads |= (uint32_t)1u << rd;
        } else {
            /* ret, jr and anything else: the target (or predicate) is spelled
             * out in the body, which handles `jr 20(t1)` as well as `jr ra`. */
            *reads |= opt1_register_reads(item->body, item->body + strlen(item->body));
        }
        return;
    }
    if (opt1_simple_assignment(item, &rd, &rhs_begin, &rhs_end)) {
        *writes = (uint32_t)1u << rd;
        *reads = opt1_register_reads(rhs_begin, rhs_end);
    } else if (item->body) {
        /* Unknown side effects are conservatively treated as register readers.
         * MSP430/ARM bodies are several statements (`msp_tmp = ...; sr_n <= ...;
         * r4 <= msp_tmp;`), so the writes are read off the text as well:
         * otherwise a definition would survive a write the body performs. */
        *reads = opt1_register_reads(item->body, item->body + strlen(item->body));
        if (!target_is_riscv())
            *writes = opt1_text_writes(item->body);
    }
}

static uint32_t opt1_external_return_live(void)
{
    int reg;
    uint32_t live;
    if (target_is_msp430()) {
        /* MSP430 C ABI: r1 is the stack pointer and r4-r10 are callee-saved.
         * r11-r15 (scratch, arguments and return values) are caller-saved and
         * stay eligible for dead-write elimination. */
        live = (uint32_t)1u << 1;
        for (reg = 4; reg <= 10; ++reg)
            live |= (uint32_t)1u << reg;
        return live;
    }
    if (target_is_arm()) {
        /* AAPCS: r4-r11 callee-saved, r13 the stack pointer, r14 the link. */
        live = ((uint32_t)1u << 13) | ((uint32_t)1u << 14);
        for (reg = 4; reg <= 11; ++reg)
            live |= (uint32_t)1u << reg;
        return live;
    }
    /* At the external sentinel preserve the C ABI stack/global pointers,
     * callee-saved registers, and return values.  Caller-saved temporaries such
     * as t0/t1 remain eligible for dead-write elimination. */
    live = ((uint32_t)1u << 1) | ((uint32_t)1u << 2) |
           ((uint32_t)1u << 3) | ((uint32_t)1u << 11) |
           ((uint32_t)1u << 12) | ((uint32_t)1u << 23) |
           ((uint32_t)1u << 24);
    for (reg = 16; reg <= 27; ++reg) /* s2 through s11 */
        live |= (uint32_t)1u << reg;
    return live;
}

/* Every architectural register the text assigns, read off `X <=` and `X =`. */
static uint32_t opt1_text_writes(const char *text)
{
    uint32_t writes = 0;
    const char *p = text;
    while (*p) {
        char token[ARG_CAP];
        size_t length = 0;
        const char *q;
        int reg;
        if (!(isalpha((unsigned char)*p) || *p == '_')) {
            ++p;
            continue;
        }
        while (isalnum((unsigned char)*p) || *p == '_') {
            if (length + 1 < sizeof(token))
                token[length++] = *p;
            ++p;
        }
        token[length] = '\0';
        q = p;
        while (*q == ' ' || *q == '\t')
            ++q;
        if (q[0] == '=' || (q[0] == '<' && q[1] == '=')) {
            reg = register_index(token);
            if (reg >= 0)
                writes |= (uint32_t)1u << reg;
        }
    }
    return writes;
}

/* Global CFG liveness prevents a group-local dead-looking temporary from being
 * removed when a successor, caller, or C variable probe still observes it. */
static void opt1_analyze_liveness(void)
{
    uint32_t *reads = xmalloc(ins_count * sizeof(*reads));
    uint32_t *writes = xmalloc(ins_count * sizeof(*writes));
    uint32_t *live_in = xcalloc(ins_count, sizeof(*live_in));
    size_t i;
    size_t j;
    size_t pass;
    opt1_live_out = xcalloc(ins_count, sizeof(*opt1_live_out));
    opt1_probe_mask = 0;
    for (i = 0; i < c_variable_count; ++i) {
        const CVariable *variable = &c_variables[i];
        if (!c_variable_usable(variable))
            continue;
        for (j = 0; j < variable->location_count; ++j)
            if (variable->locations[j].reg >= 0)
                opt1_probe_mask |= (uint32_t)1u << variable->locations[j].reg;
    }
    for (i = 0; i < ins_count; ++i)
        opt1_instruction_access(&ins[i], &reads[i], &writes[i]);
    for (pass = 0;; ++pass) {
        int changed = 0;
        for (i = ins_count; i-- > 0;) {
            uint32_t out = 0;
            uint32_t in;
            if (streq(ins[i].op, "ret")) {
                /* A return can reach any converted call fallthrough.  The ABI
                 * return registers also remain visible at the external sentinel. */
                out = opt1_external_return_live();
                for (j = 0; j + 1 < ins_count; ++j)
                    if (ins[j].flags & INS_LINK)
                        out |= live_in[j + 1];
            } else if (streq(ins[i].op, "jr") || streq(ins[i].op, "jalr") ||
                       ((ins[i].flags & INS_CONTROL) && !ins[i].has_target)) {
                /* An indirect transfer (`jr`, `jalr`, MSP430 `call rN`) can
                 * reach any converted function, so nothing is known dead. */
                out = UINT32_MAX;
            } else {
                if (i + 1 < ins_count)
                    out |= live_in[i + 1];
                else
                    out |= opt1_external_return_live();
                if (ins[i].has_target)
                    for (j = 0; j < ins_count; ++j)
                        if (ins[j].pc == ins[i].target) {
                            out |= live_in[j];
                            break;
                        }
            }
            in = reads[i] | (out & ~writes[i]);
            if (out != opt1_live_out[i] || in != live_in[i]) {
                opt1_live_out[i] = out;
                live_in[i] = in;
                changed = 1;
            }
        }
        if (!changed)
            break;
        if (pass > ins_count)
            die("opt1 liveness did not converge");
    }
    free(reads);
    free(writes);
    free(live_in);
}

static char *opt1_original_rhs(const char *begin, const char *end)
{
    StrBuf result;
    sb_init(&result);
    sb_printf(&result, "%.*s", (int)(end - begin), begin);
    return result.s;
}

/* A definition stores a flattened expression that is evaluated where it is
 * spliced, not where it was captured: `a5 = ... s0 ...` written at 0x1F4 and
 * spliced at 0x1FC reads whatever s0 holds at 0x1FC.  Rewriting s0 in between
 * therefore invalidates that text, so any live definition whose text mentions a
 * register being overwritten is frozen -- emitted in place, never spliced. */
static int opt1_forbid_mentions(int active[REG_COUNT], const Opt1Atom *atoms,
                                uint32_t written, char *forbid)
{
    int frozen = 0;
    int reg;
    if (!written)
        return 0;
    for (reg = 0; reg < REG_COUNT; ++reg) {
        int atom = active[reg];
        uint32_t mentions;
        if (atom < 0 || forbid[atom] || !atoms[atom].rhs)
            continue;
        mentions = opt1_register_reads(atoms[atom].rhs,
                                       atoms[atom].rhs + strlen(atoms[atom].rhs));
        /* The definition's own register is allowed: the text is read before
         * the write lands, which is what the original instruction sequence
         * did.  Any other rewritten register is not. */
        if (mentions & written & ~((uint32_t)1u << atoms[atom].rd)) {
            forbid[atom] = 1;
            frozen = 1;
        }
    }
    return frozen;
}

static void opt1_escape_definitions(int active[REG_COUNT], Opt1Atom *atoms)
{
    int reg;
    for (reg = 0; reg < REG_COUNT; ++reg) {
        if (active[reg] >= 0)
            atoms[active[reg]].emit = 1;
        active[reg] = -1;
    }
}

/* Replace each register token with the text of its defining expression.  The
 * splice is only allowed when the definition is not being written as well
 * (`forbid`), because that text would then read the value its own write just
 * produced and apply the expression a second time: `a4 = $unsigned(a4) << 2`
 * spliced into a later `$unsigned(a4)` shifts twice.
 *
 * When the definition cannot be spliced the consumer still reads it textually,
 * so *unconsumed* records every such register and the caller keeps the write
 * that produces it. */
static char *opt1_substitute(const char *begin, const char *end,
                             int active[REG_COUNT], Opt1Atom *atoms,
                             const char *forbid, uint32_t *unconsumed,
                             unsigned long *forwarded, int *ok)
{
    StrBuf result;
    const char *p = begin;
    sb_init(&result);
    *forwarded = 0;
    *ok = 1;
    *unconsumed = 0;
    while (p < end) {
        const char *start;
        size_t length;
        char token[ARG_CAP];
        int reg;
        if (!(isalpha((unsigned char)*p) || *p == '_')) {
            sb_printf(&result, "%c", *p++);
            continue;
        }
        start = p;
        length = 0;
        while (p < end && (isalnum((unsigned char)*p) || *p == '_')) {
            if (length + 1 < sizeof(token))
                token[length++] = *p;
            ++p;
        }
        token[length] = '\0';
        reg = register_index(token);
        /* A definition that is going to be written must not also be spliced
         * into its consumers: `a4 = $unsigned(a4) << 2` writes a4, so a later
         * splice of that same text reads the already-shifted a4 and shifts it
         * again.  `forbid` records the definitions already known to be
         * emitted; the two sides are resolved by a fixed point in the caller. */
        {
            /* A splice pastes `(WIDTH'(expr))` in place of the register, and
             * Verilog has no bit-select on that parenthesized value, so a token
             * that is itself selected (`r10[7:0]`) must keep the register. */
            const char *after = p;
            int selected;
            while (after < end && (*after == ' ' || *after == '\t'))
                ++after;
            selected = after < end && *after == '[';
            if (reg >= 0 && active[reg] >= 0 && !forbid[active[reg]] && !selected) {
                /* A sized cast preserves the architectural truncation that used
                 * to happen when the intermediate RHS was assigned to its
                 * register. */
                sb_printf(&result, "(%d'(", msb + 1);
                sb_printf(&result, "%s", atoms[active[reg]].rhs);
                sb_printf(&result, "))");
                ++*forwarded;
            } else {
                /* The token names a live definition but could not be spliced,
                 * so that definition has to stay written; the expression that
                 * would have carried its value is not emitted. */
                if (reg >= 0 && active[reg] >= 0)
                    *unconsumed |= (uint32_t)1u << reg;
                sb_printf(&result, "%.*s", (int)(p - start), start);
            }
        }
    }
    if (result.len > OPT1_EXPR_CAP) {
        free(result.s);
        *ok = 0;
        return NULL;
    }
    return result.s;
}

/* Greedy pairwise forwarding is a fixed point in one pass: every forwarded RHS
 * is immediately available to the next instruction, which recursively enables
 * three-or-more-instruction chains without rescanning the program. */
/* Decide, for one straight-line run of instructions that all execute in one
 * blocking chain, which register definitions can be forwarded into their
 * consumers and which writes are dead.  The result is the same analysis for
 * every target; only the emission differs (RISC-V writes `reg = expr` after a
 * non-blocking state update, MSP430/ARM keep the body text). */
static Opt1Atom *opt1_build_atoms(size_t first, size_t last, size_t mask_first)
{
    size_t count = last - first;
    Opt1Atom *atoms = xcalloc(count, sizeof(*atoms));
    int active[REG_COUNT];
    uint32_t exact = UINT32_MAX;
    unsigned long forwarded_before = opt1_forwarded;
    unsigned long eliminated_before = opt1_eliminated;
    char *forbid = xcalloc(count, sizeof(*forbid));
    size_t i;
    int reg;
    int changed;
    /* Substitution and emission decide each other:
     *   - a definition whose write is kept cannot be spliced (the splice would
     *     read the register the write just produced and apply the expression a
     *     second time),
     *   - a splice that is withdrawn turns the consumer's textual register read
     *     back into a real use, which keeps the definition's write.
     * Both sets only grow, so repeating the pass reaches a fixed point. */
    do {
    for (reg = 0; reg < REG_COUNT; ++reg)
        active[reg] = -1;
    for (i = 0; i < count; ++i) {
        free(atoms[i].rhs);
        memset(&atoms[i], 0, sizeof(atoms[i]));
    }
    exact = UINT32_MAX;
    opt1_forwarded = forwarded_before;
    opt1_eliminated = eliminated_before;
    for (i = 0; i < count; ++i) {
        const Instruction *item = &ins[first + i];
        const char *rhs_begin;
        const char *rhs_end;
        int rd;
        if (!(item->flags & (INS_CONTROL | INS_MEMORY)) &&
            !streq(item->op, "auipc") &&
            opt1_simple_assignment(item, &rd, &rhs_begin, &rhs_end)) {
            unsigned long forwarded;
            int ok;
            uint32_t unconsumed = 0;
            char *rhs = opt1_substitute(rhs_begin, rhs_end, active, atoms,
                                        forbid, &unconsumed, &forwarded, &ok);
            if (!ok) {
                opt1_escape_definitions(active, atoms);
                rhs = opt1_original_rhs(rhs_begin, rhs_end);
            } else {
                opt1_forwarded += forwarded;
            }
            atoms[i].rhs = rhs;
            atoms[i].rd = rd;
            /* A register the expression declined to forward is still read
             * textually, so the write that produces it cannot be elided.  */
            for (reg = 0; reg < REG_COUNT; ++reg)
                if ((unconsumed & ((uint32_t)1u << reg)) && active[reg] >= 0)
                    atoms[active[reg]].emit = 1;
            atoms[i].simple = 1;
            atoms[i].emit = 0;
            /* Overwriting a register kills its older definition.  The older
             * atom remains elided unless it escaped through an unsupported use. */
            active[rd] = i;
            (void)opt1_forbid_mentions(active, atoms, (uint32_t)1u << rd, forbid);
        } else {
            uint32_t reads;
            uint32_t writes;
            /* Only actual source operands escape through an unsupported body.
             * A return, for example, reads ra but does not force unrelated dead
             * temporaries to be written.  Any destination kills its old def. */
            opt1_instruction_access(item, &reads, &writes);
            for (reg = 0; reg < REG_COUNT; ++reg) {
                uint32_t bit = (uint32_t)1u << reg;
                if ((reads & bit) && active[reg] >= 0)
                    atoms[active[reg]].emit = 1;
                if ((reads | writes) & bit)
                    active[reg] = -1;
            }
            (void)opt1_forbid_mentions(active, atoms, writes, forbid);
        }
    }
    for (reg = 0; reg < REG_COUNT; ++reg) {
        if (active[reg] >= 0 &&
            ((opt1_live_out[last - 1] | opt1_probe_mask) & ((uint32_t)1u << reg)))
            atoms[active[reg]].emit = 1;
    }
    changed = 0;
    for (i = 0; i < count; ++i) {
        if (atoms[i].simple && atoms[i].emit && !forbid[i]) {
            forbid[i] = 1;
            changed = 1;
        }
    }
    } while (changed);
    free(forbid);
    for (i = 0; i < count; ++i) {
        if (atoms[i].simple && !atoms[i].emit) {
            exact &= ~((uint32_t)1u << atoms[i].rd);
            ++opt1_eliminated;
        }
    }
    opt1_exact_masks[mask_first] &= exact;
    if (forwarded_before != opt1_forwarded || eliminated_before != opt1_eliminated)
        ++opt1_changed_regions;
    return atoms;
}

static void emit_opt1_pure_group(FILE *out, const Config *cfg,
                                 size_t first, size_t last, size_t mask_first)
{
    size_t count = last - first;
    Opt1Atom *atoms = opt1_build_atoms(first, last, mask_first);
    size_t i;
    for (i = 0; i < count; ++i) {
        const Instruction *item = &ins[first + i];
        if (!atoms[i].simple) {
            emit_pure_instruction(out, cfg, item);
        } else {
            emit_debug(out, cfg, item);
            if (atoms[i].emit)
                fprintf(out, "    %s = %s;\n",
                        reg_names[atoms[i].rd], atoms[i].rhs);
            else if (cfg->debug)
                fprintf(out, "    // opt1: eliminated dead write to %s\n",
                        reg_names[atoms[i].rd]);
        }
        free(atoms[i].rhs);
    }
    free(atoms);
}

static void emit_memory_issue(FILE *out, const Instruction *item, size_t leader_state)
{
    fprintf(out, "      addr = $signed(%s) + $signed(%s); valid <= 1; write <= %d; size <= %d; ",
            item->mem_of, item->mem_base, item->mem_write, item->mem_size);
    if (item->mem_write) {
        if (item->mem_wdata[0])
            fprintf(out, "wdata <= %s; ", item->mem_wdata);
        else
            fprintf(out, "wdata <= %s%s; ", item->mem_rd,
                    item->mem_size == 2 ? "" : item->mem_size == 1 ? "[15:0]" : "[7:0]");
    }
    fprintf(out, "mealy_state <= ");
    emit_state_value(out, leader_state);
    fprintf(out, ";\n");
}

static void emit_optimized_group(FILE *out, const Config *cfg, size_t first, size_t last)
{
    size_t i;
    size_t memory = last;
    size_t group_state = state_for_pc(ins[first].pc);
    int has_memory = 0;
    for (i = first; i < last; ++i)
        if (ins[i].flags & INS_MEMORY) {
            memory = i;
            has_memory = 1;
            break;
        }
    fprintf(out, "// architectural entry 'h%X\n", ins[first].pc);
    fprintf(out, "%lu : begin\n", (unsigned long)group_state);
    if (ins[first].flags & INS_LINK && !target_is_msp430()) {
        emit_next_state(out, &ins[first], 0, "    ");
        fputs("    ", out);
        emit_control_instruction(out, &ins[first], 0);
        fprintf(out, "\nend\n");
        return;
    }
    if (!has_memory) {
        if (cfg->opt1)
            emit_opt1_pure_group(out, cfg, first, last, first);
        else
            for (i = first; i < last; ++i)
                emit_pure_instruction(out, cfg, &ins[i]);
        if (!(ins[last - 1].flags & INS_CONTROL))
            emit_next_state(out, &ins[last - 1], 1, "    ");
        fprintf(out, "end\n");
        return;
    }
    fprintf(out, "    if(!valid) begin\n");
    if (cfg->opt1 && first < memory)
        emit_opt1_pure_group(out, cfg, first, memory, first);
    else
        for (i = first; i < memory; ++i)
            emit_pure_instruction(out, cfg, &ins[i]);
    emit_memory_issue(out, &ins[memory], group_state);
    fprintf(out, "    end\n");
    fprintf(out, "    else if(valid && !ready) begin mealy_state <= mealy_state; end\n");
    fprintf(out, "    else if(valid && ready) begin\n      valid <= 0;\n");
    if (!(ins[last - 1].flags & INS_CONTROL))
        emit_next_state(out, &ins[last - 1], 1, "      ");
    if (ins[memory].mem_load)
        fprintf(out, "      %s = %s;\n", ins[memory].mem_rd, ins[memory].mem_expr);
    if (ins[memory].mem_after[0])
        fprintf(out, "      %s\n", ins[memory].mem_after);
    if (cfg->opt1 && memory + 1 < last)
        emit_opt1_pure_group(out, cfg, memory + 1, last, first);
    else
        for (i = memory + 1; i < last; ++i)
            emit_pure_instruction(out, cfg, &ins[i]);
    fprintf(out, "    end\nend\n");
}

/* ARM can only share a state when the instruction is an unconditional
 * straight-line register assignment.  A predicated instruction has to own its
 * own state, and it must also break the run: the testbench's asm table is
 * keyed by group leader, so a state the baseline fallback would emit inside a
 * larger group would have no entry and the asm_known assertion would fire. */
static int shares_state(const Instruction *item)
{
    if (target_is_arm() && !item->arm_mergeable)
        return 0;
    return 1;
}

/* MSP430/ARM optimized grouping: a pair of microsteps is one group, otherwise
 * merge a straight-line run of pure non-control instructions. */
static size_t msp_next_group(size_t first)
{
    size_t i = first;
    if (ins[i].is_second_step)
        return i + 1;
    /* A head and all its substeps form one group selected by msp_step. */
    if (i + 1 < ins_count && ins[i + 1].is_second_step) {
        ++i;
        while (i + 1 < ins_count && ins[i + 1].is_second_step)
            ++i;
        return i + 1;
    }
    /* A memory transaction owns its state: the ready handshake cannot share a
     * cycle with anything else.  Control flow likewise ends a run. */
    if (ins[i].flags & (INS_MEMORY | INS_CONTROL))
        return i + 1;
    if (!shares_state(&ins[i]))
        return i + 1;
    ++i;
    while (i < ins_count && !ins[i].is_second_step && !ins[i].leader &&
           !(ins[i].flags & (INS_MEMORY | INS_CONTROL)) &&
           shares_state(&ins[i]))
        ++i;
    return i;
}

static size_t next_group(size_t first)
{
    size_t i = first;
    int memory_seen = 0;
    if (msp_optimize)
        return msp_next_group(first);
    /* A paired store half belongs to its parent's group: both share one
     * architectural PC and are selected by msp_step. */
    if (ins[i].is_second_step)
        return i + 1;
    while (i < ins_count) {
        /* The paired store follows its parent immediately and shares the same
         * architectural PC, so it is never split off. */
        if (!ins[i].is_second_step && i > first &&
            (ins[i].leader || (ins[i].flags & INS_LINK) ||
             (memory_seen && (ins[i].flags & INS_MEMORY))))
            break;
        if (ins[i].flags & INS_MEMORY)
            memory_seen = 1;
        ++i;
        if ((ins[i - 1].flags & INS_CONTROL) &&
            !(i < ins_count && ins[i].is_second_step))
            break;
    }
    return i;
}

static void emit_program(FILE *out, const Config *cfg)
{
    size_t first = 0;
    size_t groups = 0;
    size_t memory_groups = 0;
    size_t max_group = 0;
    while (first < ins_count) {
        size_t last = next_group(first);
        size_t i;
        int has_memory = 0;
        for (i = first; i < last; ++i)
            if (ins[i].flags & INS_MEMORY)
                has_memory = 1;
        if (last - first > max_group)
            max_group = last - first;
        if (has_memory)
            ++memory_groups;
        if (msp_optimize)
            emit_msp_optimized_group(out, cfg, first, last);
        else if (use_optimized(cfg))
            emit_optimized_group(out, cfg, first, last);
        else
            emit_baseline_group(out, cfg, first, last);
        ++groups;
        first = last;
    }
    if (use_optimized(cfg) || msp_optimize)
        fprintf(stderr, "c2hdl: %lu instructions -> %lu superstates, max %lu instructions/state, %lu memory superstates\n",
                (unsigned long)ins_count, (unsigned long)groups,
                (unsigned long)max_group, (unsigned long)memory_groups);
    else
        fprintf(stderr, "c2hdl: %lu instructions, unoptimized Mealy FSM\n", (unsigned long)ins_count);
    if (cfg->opt1)
        fprintf(stderr, "c2hdl: --opt1 forwarded %lu register reads, eliminated %lu dead writes in %lu code regions\n",
                opt1_forwarded, opt1_eliminated, opt1_changed_regions);
}

static void emit_sv_escaped(FILE *out, const char *text)
{
    const char *p;
    for (p = text; *p; ++p) {
        if (*p == '\\' || *p == '"')
            fputc('\\', out);
        fputc(*p, out);
    }
}

static void emit_sv_asm_instruction(FILE *out, const Instruction *item)
{
    int i;
    char number[16];
    (void)snprintf(number, sizeof(number), "%08X", item->pc);
    emit_sv_escaped(out, number);
    emit_sv_escaped(out, ": ");
    emit_sv_escaped(out, item->op);
    for (i = 0; i < item->argc; ++i) {
        emit_sv_escaped(out, " ");
        emit_sv_escaped(out, item->arg[i]);
    }
}

static void emit_tb_asm_functions(FILE *out, const Config *cfg, int pc_bits)
{
    size_t i;
    fprintf(out, "function automatic string asm_line(input logic [%d:0] value);\n", pc_bits - 1);
    fprintf(out, "  case(value)\n");
    if (cfg->optimize) {
        size_t first = 0;
        while (first < ins_count) {
            size_t last = next_group(first);
            fprintf(out, "    'h%X: asm_line = \"", ins[first].pc);
            for (i = first; i < last; ++i) {
                if (i != first)
                    /* Write a SystemVerilog newline escape directly. Routing the
                     * two-character sequence through emit_sv_escaped() escaped the
                     * backslash again, so a superstate's assembly block printed on
                     * one line containing a literal "\\n". */
                    fputs("\\n", out);
                emit_sv_asm_instruction(out, &ins[i]);
            }
            fprintf(out, "\";\n");
            first = last;
        }
    } else {
        for (i = 0; i < ins_count; ++i) {
            fprintf(out, "    'h%X: asm_line = \"", ins[i].pc);
            emit_sv_asm_instruction(out, &ins[i]);
            fprintf(out, "\";\n");
        }
    }
    fprintf(out, "    RA0: asm_line = \"return/idle sentinel\";\n");
    fprintf(out, "    default: asm_line = \"unknown pc\";\n  endcase\nendfunction\n\n");

    fprintf(out, "function automatic logic asm_known(input logic [%d:0] value);\n", pc_bits - 1);
    fprintf(out, "  case(value)\n    RA0: asm_known = 1'b1;\n");
    if (cfg->optimize) {
        size_t first = 0;
        while (first < ins_count) {
            size_t last = next_group(first);
            fprintf(out, "    'h%X: asm_known = 1'b1;\n", ins[first].pc);
            first = last;
        }
    } else {
        for (i = 0; i < ins_count; ++i)
            fprintf(out, "    'h%X: asm_known = 1'b1;\n", ins[i].pc);
    }
    fprintf(out, "    default: asm_known = 1'b0;\n  endcase\nendfunction\n\n");

    fprintf(out, "function automatic string asm_mem_line(input logic [%d:0] value);\n", pc_bits - 1);
    fprintf(out, "  case(value)\n");
    if (cfg->optimize) {
        size_t first = 0;
        while (first < ins_count) {
            size_t last = next_group(first);
            for (i = first; i < last; ++i)
                if (ins[i].flags & INS_MEMORY) {
                    fprintf(out, "    'h%X: asm_mem_line = \"", ins[first].pc);
                    emit_sv_asm_instruction(out, &ins[i]);
                    fprintf(out, "\";\n");
                    break;
                }
            first = last;
        }
    } else {
        for (i = 0; i < ins_count; ++i)
            if (ins[i].flags & INS_MEMORY) {
                fprintf(out, "    'h%X: asm_mem_line = \"", ins[i].pc);
                emit_sv_asm_instruction(out, &ins[i]);
                fprintf(out, "\";\n");
            }
    }
    fprintf(out, "    default: asm_mem_line = asm_line(value);\n  endcase\nendfunction\n\n");
}

static void emit_tb_parallel_instruction(FILE *out, const Instruction *item)
{
    fprintf(out, "      $display(\"    ");
    emit_sv_asm_instruction(out, item);
    fprintf(out, "\");\n");
}

static void emit_tb_parallel_phase(FILE *out, const char *entry, const char *phase,
                                   size_t first, size_t last)
{
    size_t i;
    fprintf(out, "      $display(\"PARALLEL %s entry=%s instructions=%lu\");\n",
            phase, entry, (unsigned long)(last - first));
    fprintf(out, "    fork\n");
    for (i = first; i < last; ++i)
        emit_tb_parallel_instruction(out, &ins[i]);
    fprintf(out, "    join\n");
}

static void emit_tb_parallel_task(FILE *out, const Config *cfg, int pc_bits)
{
    size_t first = 0;
    fprintf(out, "task automatic debug_parallel(input logic [%d:0] value);\n", pc_bits - 1);
    fprintf(out, "begin\n  case(value)\n");
    if (cfg->optimize) {
        while (first < ins_count) {
            size_t last = next_group(first);
            size_t memory = last;
            size_t i;
            char entry[16];
            (void)snprintf(entry, sizeof(entry), "'h%X", ins[first].pc);
            for (i = first; i < last; ++i)
                if (ins[i].flags & INS_MEMORY) {
                    memory = i;
                    break;
                }
            if (memory == last) {
                if (last - first > 1) {
                    fprintf(out, "    'h%X: begin\n", ins[first].pc);
                    emit_tb_parallel_phase(out, entry, "COMB", first, last);
                    fprintf(out, "    end\n");
                }
            } else {
                int printed = 0;
                if (memory - first + 1 > 1) {
                    if (!printed) {
                        fprintf(out, "    'h%X: begin\n", ins[first].pc);
                        printed = 1;
                    }
                    emit_tb_parallel_phase(out, entry, "ISSUE", first, memory + 1);
                }
                if (last - memory - 1 > 1) {
                    if (!printed) {
                        fprintf(out, "    'h%X: begin\n", ins[first].pc);
                        printed = 1;
                    }
                    emit_tb_parallel_phase(out, entry, "COMPLETE", memory + 1, last);
                }
                if (printed)
                    fprintf(out, "    end\n");
            }
            first = last;
        }
    }
    fprintf(out, "    default: begin end\n  endcase\nend\nendtask\n\n");
}

static const char *path_basename(const char *path)
{
    const char *slash = strrchr(path, '/');
    return slash ? slash + 1 : path;
}

static void emit_tb_axi_slave(FILE *out)
{
    fprintf(out, "wire axi_write_fire = ram_awvalid && ram_wvalid && ram_awready && ram_wready;\n");
    fprintf(out, "wire [31:0] axi_write_index = (ram_awaddr - MEM_BASE) >> 2;\n");
    fprintf(out, "wire [31:0] axi_read_index = (ram_araddr - MEM_BASE) >> 2;\n");
    fprintf(out, "integer axi_lane;\n");
    fprintf(out, "always @(posedge clk) begin\n");
    fprintf(out, "  if (!rstb) begin\n");
    fprintf(out, "    ram_awready <= 1; ram_wready <= 1; ram_arready <= 1;\n");
    fprintf(out, "    ram_bvalid <= 0; ram_rvalid <= 0; ram_bresp <= 0; ram_rresp <= 0; ram_rdata <= 0;\n");
    fprintf(out, "  end else begin\n");
    fprintf(out, "    if (ram_bvalid && ram_bready) begin ram_bvalid <= 0; ram_awready <= 1; ram_wready <= 1; end\n");
    fprintf(out, "    if (axi_write_fire) begin\n");
    fprintf(out, "      for (axi_lane = 0; axi_lane < 4; axi_lane = axi_lane + 1)\n");
    fprintf(out, "        if (ram_wstrb[axi_lane]) mem[axi_write_index][8*axi_lane +: 8] <= ram_wdata[8*axi_lane +: 8];\n");
    fprintf(out, "      ram_bvalid <= 1; ram_bresp <= 0; ram_awready <= 0; ram_wready <= 0;\n");
    fprintf(out, "    end\n");
    fprintf(out, "    if (ram_rvalid && ram_rready) begin ram_rvalid <= 0; ram_arready <= 1; end\n");
    fprintf(out, "    if (ram_arvalid && ram_arready) begin ram_rdata <= mem[axi_read_index]; ram_rresp <= 0; ram_rvalid <= 1; ram_arready <= 0; end\n");
    fprintf(out, "  end\nend\n\n");
}

/* MSP430 addresses bytes over a 16-bit data path, so the testbench RAM cannot
 * reuse the RISC-V word-indexed model.  size is 1 for a byte access and 2 for a
 * word access, and the lane offset comes from addr[0]. */
static void emit_tb_msp_memory(FILE *out)
{
    fprintf(out, "wire mem_in_range = (addr >= MEM_BASE) && (addr < MEM_BASE + MEM_WORDS*2);\n");
    fprintf(out, "wire [15:0] mem_word_index = (addr - MEM_BASE) >> 1;\n");
    /* Optional random backpressure.  A stalled transfer is simply not
     * acknowledged; the monitor asserts the request is unchanged while it
     * waits, so deasserting the acknowledge exercises that path. */
    fprintf(out, "integer ready_seed = 1;\n");
    fprintf(out, "reg msp_stall = 0;\n");
    fprintf(out, "`ifdef RANDOM_READY\n");
    fprintf(out, "always @(posedge clk) msp_stall <= ($random(ready_seed) & 3) != 0;\n");
    fprintf(out, "`endif\n");
    fprintf(out, "always @(posedge clk) begin\n");
    fprintf(out, "  if (!rstb) begin ready <= 0; rdata <= 0; end\n");
    fprintf(out, "  else begin\n");
    fprintf(out, "    ready <= valid && mem_in_range && !msp_stall;\n");
    fprintf(out, "    if (valid && mem_in_range) begin\n");
    fprintf(out, "      if (write) begin\n");
    fprintf(out, "        if (size == 1) begin\n");
    fprintf(out, "          if (addr[0]) mem[mem_word_index][15:8] <= wdata[7:0];\n");
    fprintf(out, "          else mem[mem_word_index][7:0] <= wdata[7:0];\n");
    fprintf(out, "        end else mem[mem_word_index] <= wdata[15:0];\n");
    fprintf(out, "      end else begin\n");
    fprintf(out, "        if (size == 1) rdata <= {16'd0, addr[0] ? mem[mem_word_index][15:8] : mem[mem_word_index][7:0]};\n");
    fprintf(out, "        else rdata <= {16'd0, mem[mem_word_index]};\n");
    fprintf(out, "      end\n");
    fprintf(out, "    end\n  end\nend\n\n");
}

/* MSP430 AXI4-Lite slave.  The RAM keeps one 16-bit word per entry, the same
 * packing the native-interface model uses, so a 32-bit AXI beat is assembled
 * from two consecutive entries: lanes 0/1 are the low/high byte of word w and
 * lanes 2/3 those of word w+1. */
static void emit_tb_msp_axi_slave(FILE *out)
{
    fprintf(out, "wire mem_in_range = (addr >= MEM_BASE) && (addr < MEM_BASE + MEM_WORDS*2);\n");
    fprintf(out, "wire axi_write_fire = ram_awvalid && ram_wvalid && ram_awready && ram_wready;\n");
    fprintf(out, "wire [31:0] axi_write_index = (ram_awaddr - MEM_BASE) >> 1;\n");
    fprintf(out, "wire [31:0] axi_read_index = (ram_araddr - MEM_BASE) >> 1;\n");
    fprintf(out, "wire [15:0] axi_read_high = (axi_read_index + 1 < MEM_WORDS) ? mem[axi_read_index + 1][15:0] : 16'd0;\n");
    fprintf(out, "always @(posedge clk) begin\n");
    fprintf(out, "  if (!rstb) begin\n");
    fprintf(out, "    ram_awready <= 1; ram_wready <= 1; ram_arready <= 1;\n");
    fprintf(out, "    ram_bvalid <= 0; ram_rvalid <= 0; ram_bresp <= 0; ram_rresp <= 0; ram_rdata <= 0;\n");
    fprintf(out, "  end else begin\n");
    fprintf(out, "    if (ram_bvalid && ram_bready) begin ram_bvalid <= 0; ram_awready <= 1; ram_wready <= 1; end\n");
    fprintf(out, "    if (axi_write_fire) begin\n");
    fprintf(out, "      if (ram_wstrb[0]) mem[axi_write_index][7:0] <= ram_wdata[7:0];\n");
    fprintf(out, "      if (ram_wstrb[1]) mem[axi_write_index][15:8] <= ram_wdata[15:8];\n");
    fprintf(out, "      if (ram_wstrb[2]) mem[axi_write_index + 1][7:0] <= ram_wdata[23:16];\n");
    fprintf(out, "      if (ram_wstrb[3]) mem[axi_write_index + 1][15:8] <= ram_wdata[31:24];\n");
    fprintf(out, "      ram_bvalid <= 1; ram_bresp <= 0; ram_awready <= 0; ram_wready <= 0;\n");
    fprintf(out, "    end\n");
    fprintf(out, "    if (ram_rvalid && ram_rready) begin ram_rvalid <= 0; ram_arready <= 1; end\n");
    fprintf(out, "    if (ram_arvalid && ram_arready) begin ram_rdata <= {axi_read_high, mem[axi_read_index][15:0]}; ram_rresp <= 0; ram_rvalid <= 1; ram_arready <= 0; end\n");
    fprintf(out, "  end\nend\n\n");
}

static void emit_tb_model_body(FILE *out, const char *body)
{
    const char *p = body;
    while (*p) {
        if (p[0] == '<' && p[1] == '=') {
            fputc('=', out);
            p += 2;
        } else if (isalpha((unsigned char)*p) || *p == '_') {
            char token[ARG_CAP];
            size_t length = 0;
            const char *after;
            while (isalnum((unsigned char)*p) || *p == '_') {
                if (length + 1 < sizeof(token))
                    token[length++] = *p;
                ++p;
            }
            token[length] = '\0';
            after = p;
            while (*after == ' ' || *after == '\t')
                ++after;
            if (streq(token, "pc"))
                fprintf(out, after[0] == '<' && after[1] == '=' ?
                        "c_model_next_pc" : "c_model_pc");
            else if (streq(token, "zero"))
                fputs("c_model_zero", out);
            else if (register_index(token) >= 0)
                fprintf(out, "c_model_%s", token);
            else if (streq(token, "LO") || streq(token, "HI"))
                fprintf(out, "c_model_%s", token);
            else
                fputs(token, out);
        } else {
            fputc(*p, out);
            ++p;
        }
    }
}

static void emit_tb_model_instruction(FILE *out, const Instruction *item)
{
    int rd;
    fprintf(out, "    'h%X: begin\n      c_model_next_pc = 'h%X;\n      ",
            item->pc, item->next_pc);
    if (!(item->flags & INS_MEMORY)) {
        emit_tb_model_body(out, item->body);
        fprintf(out, "\n    end\n");
        return;
    }
    fprintf(out, "c_model_addr = $signed(");
    emit_tb_model_body(out, item->mem_of);
    fprintf(out, ") + $signed(");
    emit_tb_model_body(out, item->mem_base);
    fprintf(out, ");\n");
    fprintf(out, "      c_model_index = (c_model_addr - MEM_BASE) >> 2;\n");
    rd = register_index(item->mem_rd);
    if (item->mem_load) {
        fprintf(out, "      c_model_load = c_model_mem[c_model_index] >> (8*c_model_addr[1:0]);\n");
        if (rd >= 0) {
            if (item->mem_size == 2)
                fprintf(out, "      c_model_%s = c_model_load;\n", item->mem_rd);
            else if (item->mem_size == 1)
                fprintf(out, streq(item->op, "lhu") ?
                        "      c_model_%s = {16'b0,c_model_load[15:0]};\n" :
                        "      c_model_%s = {{16{c_model_load[15]}},c_model_load[15:0]};\n",
                        item->mem_rd);
            else
                fprintf(out, streq(item->op, "lbu") ?
                        "      c_model_%s = {24'b0,c_model_load[7:0]};\n" :
                        "      c_model_%s = {{24{c_model_load[7]}},c_model_load[7:0]};\n",
                        item->mem_rd);
        }
    } else if (rd >= 0 || streq(item->mem_rd, "zero")) {
        fprintf(out, "      c_model_mask = (32'h%s) << (8*c_model_addr[1:0]);\n",
                item->mem_size == 2 ? "ffffffff" : item->mem_size == 1 ? "0000ffff" : "000000ff");
        fprintf(out, "      c_model_mem[c_model_index] = (c_model_mem[c_model_index] & ~c_model_mask) | ((c_model_%s << (8*c_model_addr[1:0])) & c_model_mask);\n",
                item->mem_rd);
    }
    fprintf(out, "    end\n");
}

static void emit_tb_c_probes(FILE *out, int pc_bits)
{
    size_t i;
    size_t j;
    (void)pc_bits;
    for (i = 0; i < c_variable_count; ++i) {
        const CVariable *variable = &c_variables[i];
        if (!c_variable_usable(variable))
            continue;
        fprintf(out, "// C variable %s.%s: DWARF register locations\n",
                variable->function_name, variable->name);
        fprintf(out, "reg [31:0] %s;\nreg [31:0] %s_model;\nreg %s_valid;\n",
                variable->probe_name, variable->probe_name, variable->probe_name);
        fprintf(out, "always @* begin\n");
        fprintf(out, "  %s = 0; %s_model = 0; %s_valid = 0;\n",
                variable->probe_name, variable->probe_name, variable->probe_name);
        for (j = 0; j < variable->location_count; ++j) {
            const CLocation *location = &variable->locations[j];
            const char *reg = reg_names[location->reg];
            if (!reg_used[location->reg])
                continue;
            if (location->start == 0 && location->end == UINT32_MAX)
                fprintf(out, "  begin\n");
            else
                fprintf(out, "  if ((pc >= 32'h%X) && (pc < 32'h%X)) begin\n",
                        location->start, location->end);
            fprintf(out, "    %s = dut.%s; %s_model = c_model_%s; %s_valid = 1;\n",
                    variable->probe_name, reg, variable->probe_name, reg,
                    variable->probe_name);
            fprintf(out, "  end\n");
        }
        fprintf(out, "end\n\n");
    }
}

static void emit_tb_c_model(FILE *out, const Config *cfg, int pc_bits)
{
    size_t i;
    int reg;
    fprintf(out, "// Independent sequential architectural model for C-variable assertions.\n");
    fprintf(out, "reg [PC_BITS-1:0] c_model_pc, c_model_next_pc;\n");
    fprintf(out, "reg [31:0] c_model_addr, c_model_load, c_model_mask;\n");
    fprintf(out, "reg [31:0] c_model_index;\nreg [31:0] c_model_mem [0:MEM_WORDS-1];\n");
    fprintf(out, "reg [31:0] c_model_zero, c_model_LO, c_model_HI;\n");
    for (reg = 0; reg < reg_count(); ++reg)
        fprintf(out, "reg [31:0] c_model_%s;\n", reg_names[reg]);
    fprintf(out, "reg c_model_initialized = 0;\nreg c_model_do_step;\n");
    fprintf(out, "reg [PC_BITS-1:0] c_model_entry;\ninteger c_model_init_index;\n\n");

    fprintf(out, "function automatic logic c_model_memory_entry(input logic [%d:0] value);\n",
            pc_bits - 1);
    fprintf(out, "  case(value)\n");
    {
        size_t first = 0;
        while (first < ins_count) {
            size_t last = cfg->optimize ? next_group(first) : first + 1;
            int memory = 0;
            for (i = first; i < last; ++i)
                if (ins[i].flags & INS_MEMORY)
                    memory = 1;
            if (memory)
                fprintf(out, "    'h%X: c_model_memory_entry = 1'b1;\n", ins[first].pc);
            first = last;
        }
    }
    fprintf(out, "    default: c_model_memory_entry = 1'b0;\n  endcase\nendfunction\n\n");

    fprintf(out, "task automatic c_model_execute(input logic [%d:0] at);\nbegin\n", pc_bits - 1);
    fprintf(out, "  c_model_pc = at;\n  c_model_next_pc = at + 4;\n  case(at)\n");
    for (i = 0; i < ins_count; ++i)
        emit_tb_model_instruction(out, &ins[i]);
    fprintf(out, "    default: c_model_next_pc = at;\n  endcase\n");
    fprintf(out, "  c_model_pc = c_model_next_pc;\nend\nendtask\n\n");

    fprintf(out, "task automatic c_model_step(input logic [%d:0] entry);\nbegin\n  case(entry)\n",
            pc_bits - 1);
    {
        size_t first = 0;
        while (first < ins_count) {
            size_t last = cfg->optimize ? next_group(first) : first + 1;
            fprintf(out, "    'h%X: begin\n", ins[first].pc);
            for (i = first; i < last; ++i)
                fprintf(out, "      c_model_execute('h%X);\n", ins[i].pc);
            fprintf(out, "    end\n");
            first = last;
        }
    }
    fprintf(out, "    default: c_model_pc = entry;\n  endcase\nend\nendtask\n\n");
    emit_tb_c_probes(out, pc_bits);

    if (cfg->opt1) {
        size_t first = 0;
        fprintf(out, "function automatic [31:0] opt1_exact_mask(input logic [%d:0] value);\n",
                pc_bits - 1);
        fprintf(out, "  case(value)\n");
        while (first < ins_count) {
            size_t last = next_group(first);
            fprintf(out, "    'h%X: opt1_exact_mask = 32'h%08X;\n",
                    ins[first].pc, opt1_exact_masks[first]);
            first = last;
        }
        fprintf(out, "    default: opt1_exact_mask = 32'hFFFFFFFF;\n  endcase\nendfunction\n\n");
    }

    fprintf(out, "always @(posedge clk) begin\n");
    fprintf(out, "  if (!rstb || !setb) begin\n    c_model_initialized = 0;\n  end\n");
    fprintf(out, "  else if (!idle) begin\n");
    fprintf(out, "    c_model_entry = pc;\n");
    fprintf(out, "    c_model_do_step = !c_model_memory_entry(pc) || (valid && ready);\n");
    fprintf(out, "    if (!c_model_initialized) begin\n");
    fprintf(out, "      c_model_pc = pc;\n      c_model_zero = 0; c_model_LO = 0; c_model_HI = 0;\n");
    for (reg = 0; reg < reg_count(); ++reg) {
        if (reg_used[reg])
            fprintf(out, "      c_model_%s = dut.%s;\n", reg_names[reg], reg_names[reg]);
        else
            fprintf(out, "      c_model_%s = 0;\n", reg_names[reg]);
    }
    fprintf(out, "      for (c_model_init_index = 0; c_model_init_index < MEM_WORDS; c_model_init_index = c_model_init_index + 1)\n");
    fprintf(out, "        c_model_mem[c_model_init_index] = mem[c_model_init_index];\n");
    fprintf(out, "      c_model_initialized = 1;\n    end\n");
    fprintf(out, "    #1;\n    if (c_model_do_step) begin\n      c_model_step(c_model_entry);\n      #1; // settle combinational C probes after the reference update\n");
    fprintf(out, "      assert (pc === c_model_pc) else $fatal(1,\"C behavior PC mismatch at ASM:\\n%%s\", asm_line(c_model_entry));\n");
    for (reg = 0; reg < reg_count(); ++reg) {
        if (!reg_used[reg])
            continue;
        if (cfg->opt1) {
            fprintf(out, "      if ((opt1_exact_mask(c_model_entry) & 32'h%08X) != 0)\n",
                    (uint32_t)1u << reg);
            fprintf(out, "        assert (dut.%s === c_model_%s) else $fatal(1,\"C behavior register %s mismatch at ASM:\\n%%s\", asm_line(c_model_entry));\n",
                    reg_names[reg], reg_names[reg], reg_names[reg]);
            fprintf(out, "      else\n        c_model_%s = dut.%s; // dead opt1 state is intentionally don't-care\n",
                    reg_names[reg], reg_names[reg]);
        } else {
            fprintf(out, "      assert (dut.%s === c_model_%s) else $fatal(1,\"C behavior register %s mismatch at ASM:\\n%%s\", asm_line(c_model_entry));\n",
                    reg_names[reg], reg_names[reg], reg_names[reg]);
        }
    }
    for (i = 0; i < c_variable_count; ++i) {
        const CVariable *variable = &c_variables[i];
        if (!c_variable_usable(variable))
            continue;
        fprintf(out, "      if (%s_valid) begin\n", variable->probe_name);
        fprintf(out, "        assert (%s === %s_model) else $fatal(1,\"C variable %s.%s mismatch: probe=%%h model=%%h at ASM:\\n%%s\", %s, %s_model, asm_line(c_model_entry));\n",
                variable->probe_name, variable->probe_name, variable->function_name,
                variable->name, variable->probe_name, variable->probe_name);
        fprintf(out, "      end\n");
    }
    fprintf(out, "    end\n  end\nend\n\n");
}

static void emit_testbench(const Config *cfg, int pc_bits)
{
    FILE *out = fopen(cfg->tb, "w");
    uint32_t max_pc = max_instruction_pc();
    int i;
    if (!out) {
        fprintf(stderr, "c2hdl: cannot create testbench %s\n", cfg->tb);
        exit(1);
    }
    fprintf(out, "`timescale 1ns/1ps\n`include \"%s\"\n\n", path_basename(cfg->output));
    fprintf(out, "module %s_tb;\n", cfg->top);
    fprintf(out, "localparam PC_BITS = %d;\n", pc_bits);
    fprintf(out, "localparam [PC_BITS-1:0] PC0 = 'h%X;\n",
            cfg->has_entry_pc ? cfg->entry_pc : ins[0].pc);
    fprintf(out, "localparam [PC_BITS-1:0] RA0 = 'h%X;\n",
            max_pc + (uint32_t)sentinel_step());
    fprintf(out, "localparam [31:0] MEM_BASE = 32'h%X;\n", cfg->mem_base);
    fprintf(out, "localparam integer MEM_WORDS = 1024;\n");
    fprintf(out, "localparam integer MAX_CYCLES = 100000;\n\n");
    fprintf(out, "reg clk = 0;\nalways #5 clk = ~clk;\n");
    fprintf(out, "reg rstb = 0;\nreg setb = 0;\nwire idle;\n");
    fprintf(out, "reg [PC_BITS-1:0] pc0;\nwire [PC_BITS-1:0] pc;\n");
    if (cfg->axi) {
        fprintf(out, "wire [31:0] addr = dut.addr, wdata = dut.wdata, rdata = dut.rdata;\n");
        fprintf(out, "wire [2:0] size = dut.size;\nwire valid = dut.valid, write = dut.write, ready = dut.ready;\n");
        fprintf(out, "wire [31:0] ram_awaddr, ram_araddr, ram_wdata;\nwire [3:0] ram_wstrb;\n");
        fprintf(out, "wire ram_awvalid, ram_wvalid, ram_bready, ram_arvalid, ram_rready;\n");
        fprintf(out, "reg ram_awready = 1, ram_wready = 1, ram_arready = 1;\n");
        fprintf(out, "reg ram_bvalid = 0, ram_rvalid = 0;\nreg [1:0] ram_bresp = 0, ram_rresp = 0;\n");
        fprintf(out, "reg [31:0] ram_rdata = 0;\n");
    } else {
        fprintf(out, "wire [31:0] addr, wdata;\nwire [2:0] size;\nwire valid, write;\n");
        fprintf(out, "reg [31:0] rdata = 0;\nreg ready = 0;\n");
    }
    for (i = 0; i < reg_count(); ++i)
        if (reg_used[i])
            fprintf(out, "reg [31:0] %s%s;\n", reg_names[i], initial_suffix());
    fprintf(out, "\n%s dut (\n", cfg->top);
    fprintf(out, "  .clk(clk), .rstb(rstb), .setb(setb), .idle(idle),\n");
    fprintf(out, "  .pc(pc), .pc0(pc0)");
    if (cfg->axi) {
        fprintf(out, ",\n  .ram_awaddr(ram_awaddr), .ram_awvalid(ram_awvalid), .ram_awready(ram_awready),\n");
        fprintf(out, "  .ram_wdata(ram_wdata), .ram_wstrb(ram_wstrb), .ram_wvalid(ram_wvalid), .ram_wready(ram_wready),\n");
        fprintf(out, "  .ram_bresp(ram_bresp), .ram_bvalid(ram_bvalid), .ram_bready(ram_bready),\n");
        fprintf(out, "  .ram_araddr(ram_araddr), .ram_arvalid(ram_arvalid), .ram_arready(ram_arready),\n");
        fprintf(out, "  .ram_rdata(ram_rdata), .ram_rresp(ram_rresp), .ram_rvalid(ram_rvalid), .ram_rready(ram_rready)");
    } else {
        fprintf(out, ", .addr(addr), .size(size),\n");
        fprintf(out, "  .valid(valid), .write(write), .wdata(wdata), .rdata(rdata), .ready(ready)");
    }
    for (i = 0; i < reg_count(); ++i)
        if (reg_used[i])
            fprintf(out, ",\n  .%s%s(%s%s)", reg_names[i], initial_suffix(),
                reg_names[i], initial_suffix());
    fprintf(out, "\n);\n\n");

    fprintf(out, "reg [31:0] mem [0:MEM_WORDS-1];\n");
    if (target_is_msp430()) {
        /* Byte-addressed 16-bit data path: the RISC-V word-indexed model would
         * misalign odd addresses and widen every byte access. */
        if (cfg->axi)
            emit_tb_msp_axi_slave(out);
        else
            emit_tb_msp_memory(out);
    } else if (cfg->axi) {
        fprintf(out, "wire mem_in_range = (addr >= MEM_BASE) && (addr < MEM_BASE + MEM_WORDS*4);\n");
        emit_tb_axi_slave(out);
    } else {
        fprintf(out, "wire mem_in_range = (addr >= MEM_BASE) && (addr < MEM_BASE + MEM_WORDS*4);\n");
        fprintf(out, "wire [31:0] mem_index = (addr - MEM_BASE) >> 2;\n");
        fprintf(out, "wire [31:0] mem_mask = (size == 2 ? 32'hffffffff : size == 1 ? 32'hffff : 32'hff) << (8*addr[1:0]);\n");
        fprintf(out, "integer ready_seed = 1;\nreg mem_stall = 0;\n");
        fprintf(out, "`ifdef RANDOM_READY\n");
        fprintf(out, "always @(posedge clk) mem_stall <= ($random(ready_seed) & 3) != 0;\n");
        fprintf(out, "`endif\n");
        fprintf(out, "always @(posedge clk) begin\n");
        fprintf(out, "  if (!rstb) begin ready <= 0; rdata <= 0; end\n");
        fprintf(out, "  else begin\n");
        fprintf(out, "    ready <= valid && mem_in_range && !mem_stall;\n");
        fprintf(out, "    if (valid && mem_in_range) begin\n");
        fprintf(out, "      if (write) mem[mem_index] <= (mem[mem_index] & ~mem_mask) | ((wdata << (8*addr[1:0])) & mem_mask);\n");
        fprintf(out, "      else rdata <= mem[mem_index] >> (8*addr[1:0]);\n");
        fprintf(out, "    end\n  end\nend\n\n");
    }

    emit_tb_asm_functions(out, cfg, pc_bits);
    emit_tb_parallel_task(out, cfg, pc_bits);
    if (usable_c_variable_count())
        emit_tb_c_model(out, cfg, pc_bits);
    fprintf(out, "reg monitor_valid = 0;\nreg monitor_ready = 0;\n");
    fprintf(out, "reg [PC_BITS-1:0] monitor_pc = 0;\n");
    fprintf(out, "reg [31:0] monitor_addr = 0;\nreg [31:0] monitor_wdata = 0;\n");
    fprintf(out, "reg [2:0] monitor_size = 0;\nreg monitor_write = 0;\n");
    fprintf(out, "reg [PC_BITS-1:0] printed_pc = {PC_BITS{1'bx}};\n");
    fprintf(out, "reg [PC_BITS-1:0] parallel_printed_pc = {PC_BITS{1'bx}};\n\n");
    fprintf(out, "always @(posedge clk) begin\n");
    fprintf(out, "  if (!rstb || !setb) begin\n");
    fprintf(out, "    monitor_valid <= 0;\n    monitor_ready <= 0;\n    printed_pc <= {PC_BITS{1'bx}};\n");
    fprintf(out, "    parallel_printed_pc <= {PC_BITS{1'bx}};\n");
    fprintf(out, "  end else begin\n");
    fprintf(out, "    if (!idle) begin\n");
    fprintf(out, "      assert (asm_known(pc)) else $fatal(1,\"No converted ASM line for pc=%%h\", pc);\n");
    fprintf(out, "`ifdef DEBUG_ASM\n");
    fprintf(out, "      if (pc !== printed_pc) $display(\"ASM pc=%%h\\n%%s\", pc, asm_line(pc));\n");
    fprintf(out, "`endif\n");
    fprintf(out, "`ifdef DEBUG_PARALLEL\n");
    fprintf(out, "      if (pc !== parallel_printed_pc && pc != RA0) debug_parallel(pc);\n");
    fprintf(out, "      parallel_printed_pc <= pc;\n");
    fprintf(out, "`endif\n");
    fprintf(out, "    end\n");
    fprintf(out, "    if (valid) begin\n");
    fprintf(out, "      assert (mem_in_range) else $fatal(1,\"ASM %%s: out-of-range address %%h\", asm_mem_line(pc), addr);\n");
    fprintf(out, "    end\n");
    fprintf(out, "    if (monitor_valid && !monitor_ready) begin\n");
    fprintf(out, "      assert (valid && pc === monitor_pc && addr === monitor_addr && size === monitor_size && write === monitor_write && wdata === monitor_wdata)\n");
    fprintf(out, "        else $fatal(1,\"ASM %%s: memory request changed while ready=0\", asm_mem_line(monitor_pc));\n");
    fprintf(out, "    end\n");
    fprintf(out, "    if (monitor_valid && monitor_ready) begin\n");
    fprintf(out, "      assert (!valid) else $fatal(1,\"ASM %%s: valid did not clear after ready\", asm_mem_line(monitor_pc));\n");
    fprintf(out, "    end\n");
    fprintf(out, "    monitor_valid <= valid;\n    monitor_ready <= ready;\n    monitor_pc <= pc;\n");
    fprintf(out, "    monitor_addr <= addr;\n    monitor_wdata <= wdata;\n    monitor_size <= size;\n    monitor_write <= write;\n");
    fprintf(out, "    printed_pc <= pc;\n  end\nend\n\n");

    fprintf(out, "integer cycles = 0;\ninteger init_index;\n");
    fprintf(out, "always @(posedge clk) if (rstb && setb && !idle) cycles = cycles + 1;\n\n");
    fprintf(out, "`ifdef FST\ninitial begin\n");
    fprintf(out, "  $dumpfile(\"%s_tb.fst\");\n", cfg->top);
    fprintf(out, "  $dumpvars(0, %s_tb);\n", cfg->top);
    fprintf(out, "end\n`endif\n\n");
    fprintf(out, "`ifdef FSDB\ninitial begin\n");
    fprintf(out, "  $fsdbDumpfile(\"%s_tb.fsdb\");\n", cfg->top);
    fprintf(out, "  $fsdbDumpvars(0, %s_tb);\n", cfg->top);
    fprintf(out, "end\n`endif\n\n");
    fprintf(out, "initial begin\n");
    fprintf(out, "  for (init_index = 0; init_index < MEM_WORDS; init_index = init_index + 1) mem[init_index] = 0;\n");
    fprintf(out, "  pc0 = PC0;\n");
    for (i = 0; i < reg_count(); ++i) {
        if (!reg_used[i])
            continue;
        if (i == entry_register_index())
            fprintf(out, "  %s%s = RA0;\n", reg_names[i], initial_suffix());
        else if (i == tgt->stack_register)
            /* The stack top stays word-aligned: every push and call writes a
             * 16-bit return address on MSP430. */
            fprintf(out, "  %s%s = MEM_BASE + MEM_WORDS*%d - %d;\n", reg_names[i],
                    initial_suffix(), target_is_msp430() ? 2 : 4,
                    target_is_msp430() ? 2 : 4);
        else if (tgt->argument_register >= 0 && i == tgt->argument_register)
            fprintf(out, "  %s%s = MEM_BASE;\n", reg_names[i], initial_suffix());
        else
            fprintf(out, "  %s%s = 0;\n", reg_names[i], initial_suffix());
    }
    if (target_is_msp430() && reg_used[tgt->stack_register]) {
        /* The entry function is started directly, so it has no caller frame.
         * Seeding the stack top with the sentinel lets an unmatched ret idle the
         * machine instead of jumping to whatever the scratch memory held.  The
         * port only exists when some instruction touches the stack pointer, so
         * a fixture that never does must not reference it. */
        fprintf(out, "  mem[(%s%s - MEM_BASE) >> 1] = RA0;\n",
                reg_names[tgt->stack_register], initial_suffix());
    }
    if (cfg->init_mem)
        /* The initial image is the linker's data window; the testbench RAM is
         * indexed from MEM_BASE, so the same word order applies. */
        fprintf(out, "  $readmemh(\"%s\", mem);\n", cfg->init_mem);
    fprintf(out, "  #20 rstb = 1;\n  repeat (3) @(posedge clk);\n  setb = 1;\n");
    fprintf(out, "  wait (idle === 1'b1);\n");
    if (usable_c_variable_count()) {
        fprintf(out, "  for (init_index = 0; init_index < MEM_WORDS; init_index = init_index + 1) begin\n");
        fprintf(out, "    assert (mem[init_index] === c_model_mem[init_index]) else $fatal(1,\"C behavior memory mismatch at word %%0d\", init_index);\n");
        fprintf(out, "  end\n");
    }
    fprintf(out, "  $writememh(\"final.memh\", mem);\n");
    fprintf(out, "  $display(\"PASS: %%0d cycles\", cycles);\n  $finish;\nend\n\n");
    fprintf(out, "initial begin\n  repeat (MAX_CYCLES) @(posedge clk);\n");
    fprintf(out, "  assert (idle) else $fatal(1,\"Timeout at ASM:\\n%%s\", asm_line(pc));\n");
    fprintf(out, "  $finish;\nend\nendmodule\n");
    if (fclose(out) != 0) {
        fprintf(stderr, "c2hdl: failed to close testbench %s\n", cfg->tb);
        exit(1);
    }
}

static void usage(FILE *out)
{
    fprintf(out, "Usage: c2hdl -s file.o.s -t rv32e -o output.v -top module [options]\n");
    fprintf(out, "  -s FILE       RISC-V objdump -S input (required)\n");
    fprintf(out, "  -o FILE       Verilog output, default stdout\n");
    fprintf(out, "  -tb FILE.sv   generate a testbench with ASM-line assertions\n");
    fprintf(out, "  --init-mem FILE  seed the testbench RAM from a .memh image\n");
    fprintf(out, "  --debug-info FILE  readelf info,loc output for C-variable probes/assertions\n");
    fprintf(out, "  -top NAME     module name, default c2hdl\n");
    fprintf(out, "  -t CPU        rv32e, rv32em, rv32i, rv32im, or rv64i\n");
    fprintf(out, "  --no-opt      one instruction per state for differential tests\n");
    fprintf(out, "  --opt         parallel superstates (default)\n");
    fprintf(out, "  --opt1        --opt plus greedy forwarding and dead-write elimination\n");
    fprintf(out, "  --axi         use an AXI4-Lite master for external data RAM\n");
    fprintf(out, "  --mem-base ADDR  data RAM base for -tb, default 0x1000\n");
    fprintf(out, "  -g            retain instruction comments in HDL\n");
    fprintf(out, "  -clk NAME     clock signal, default clk\n");
    fprintf(out, "  -rstb NAME    active-low reset, default rstb\n");
    fprintf(out, "  -setb NAME    run enable, default setb\n");
    fprintf(out, "  -idle NAME    idle output, default idle\n");
    fprintf(out, "  -pc NAME      state register, default pc\n");
    fprintf(out, "  -entry ADDR   testbench entry PC, default the lowest address\n");
    fprintf(out, "  -h, --help    show this help\n");
}

static const char *option_value(int argc, char **argv, int *index)
{
    if (*index + 1 >= argc) {
        fprintf(stderr, "c2hdl: missing value after %s\n", argv[*index]);
        exit(2);
    }
    ++*index;
    return argv[*index];
}

int main(int argc, char **argv)
{
    Config cfg;
    FILE *out;
    int i;
    cfg.input = NULL;
    cfg.output = NULL;
    cfg.tb = NULL;
    cfg.debug_info = NULL;
    cfg.init_mem = NULL;
    cfg.top = "c2hdl";
    cfg.cpu = "rv32e";
    cfg.clk = "clk";
    cfg.rstb = "rstb";
    cfg.setb = "setb";
    cfg.idle = "idle";
    cfg.pc = "pc";
    cfg.mem_base = 0x1000;
    cfg.debug = 0;
    cfg.optimize = 1;
    cfg.opt1 = 0;
    cfg.axi = 0;
    cfg.has_entry_pc = 0;
    cfg.entry_pc = 0;

    for (i = 1; i < argc; ++i) {
        if (streq(argv[i], "-s"))
            cfg.input = option_value(argc, argv, &i);
        else if (streq(argv[i], "-o"))
            cfg.output = option_value(argc, argv, &i);
        else if (streq(argv[i], "-tb"))
            cfg.tb = option_value(argc, argv, &i);
        else if (streq(argv[i], "--debug-info"))
            cfg.debug_info = option_value(argc, argv, &i);
        else if (streq(argv[i], "--init-mem"))
            cfg.init_mem = option_value(argc, argv, &i);
        else if (streq(argv[i], "-top"))
            cfg.top = option_value(argc, argv, &i);
        else if (streq(argv[i], "-t"))
            cfg.cpu = option_value(argc, argv, &i);
        else if (streq(argv[i], "-clk"))
            cfg.clk = option_value(argc, argv, &i);
        else if (streq(argv[i], "-rstb"))
            cfg.rstb = option_value(argc, argv, &i);
        else if (streq(argv[i], "-setb"))
            cfg.setb = option_value(argc, argv, &i);
        else if (streq(argv[i], "-idle"))
            cfg.idle = option_value(argc, argv, &i);
        else if (streq(argv[i], "-pc"))
            cfg.pc = option_value(argc, argv, &i);
        else if (streq(argv[i], "-g"))
            cfg.debug = 1;
        else if (streq(argv[i], "--no-opt")) {
            cfg.optimize = 0;
            cfg.opt1 = 0;
        } else if (streq(argv[i], "--opt")) {
            cfg.optimize = 1;
            cfg.opt1 = 0;
        } else if (streq(argv[i], "--opt1")) {
            cfg.optimize = 1;
            cfg.opt1 = 1;
        } else if (streq(argv[i], "--axi"))
            cfg.axi = 1;
        else if (streq(argv[i], "-entry")) {
            /* The testbench starts here rather than at the lowest address in the
             * image, because linked libgcc helpers can sort before the entry. */
            const char *value = option_value(argc, argv, &i);
            char *end;
            unsigned long parsed = strtoul(value, &end, 0);
            if (*value != '\0' && *end == '\0') {
                cfg.entry_pc = (uint32_t)parsed;
                cfg.has_entry_pc = 1;
            } else {
                fprintf(stderr, "c2hdl: invalid -entry address: %s\n", value);
                return 2;
            }
        } else if (streq(argv[i], "--mem-base")) {
            const char *text = option_value(argc, argv, &i);
            long long value;
            if (!parse_integer(text, &value) || value < 0 ||
                (unsigned long long)value > UINT32_MAX) {
                fprintf(stderr, "c2hdl: invalid 32-bit data RAM base: %s\n", text);
                return 2;
            }
            cfg.mem_base = (uint32_t)value;
        } else if (streq(argv[i], "-h") || streq(argv[i], "--help")) {
            usage(stdout);
            return 0;
        } else {
            fprintf(stderr, "c2hdl: unknown option: %s\n", argv[i]);
            usage(stderr);
            return 2;
        }
    }
    if (!cfg.input) {
        usage(stderr);
        return 2;
    }
    if (cfg.tb && !cfg.output) {
        fprintf(stderr, "c2hdl: -tb requires -o so the testbench can include the HDL file\n");
        return 2;
    }
    if (!select_target(cfg.cpu)) {
        fprintf(stderr, "c2hdl: unsupported target: %s\n", cfg.cpu);
        return 2;
    }
    if (cfg.axi && !tgt->supports_axi) {
        fprintf(stderr, "c2hdl: --axi is not implemented for target %s\n", cfg.cpu);
        return 2;
    }
    if (cfg.opt1 && !target_is_riscv() && !target_is_msp430() && !target_is_arm()) {
        /* --opt1 forwards a register definition into its consumer and drops
         * dead writes.  MSP430 and ARM share the analysis in their dense
         * blocking chains; an ARM instruction takes part only when it is a
         * flag-free unconditional data-processing op whose entire effect is
         * one register write (opt1_rhs). */
        fprintf(stderr, "c2hdl: --opt1 is not implemented for target %s\n", cfg.cpu);
        return 2;
    }

    read_assembly(&cfg);
    if (cfg.debug_info) {
        read_debug_info(cfg.debug_info);
        if (cfg.tb && !usable_c_variable_count())
            fprintf(stderr, "c2hdl: warning: no register-resident C variables found in debug info\n");
    }
    msp_optimize = (target_is_msp430() || target_is_arm()) && cfg.optimize;
    scheduled_groups = 0;
    if (cfg.optimize) {
        size_t first = 0;
        mark_leaders();
        while (first < ins_count) {
            first = next_group(first);
            ++scheduled_groups;
        }
    }
    if (cfg.opt1) {
        size_t index;
        opt1_analyze_liveness();
        opt1_exact_masks = xmalloc(ins_count * sizeof(*opt1_exact_masks));
        for (index = 0; index < ins_count; ++index)
            opt1_exact_masks[index] = UINT32_MAX;
    }
    out = cfg.output ? fopen(cfg.output, "w") : stdout;
    if (!out) {
        fprintf(stderr, "c2hdl: cannot create %s\n", cfg.output);
        return 1;
    }
    emit_header(out, &cfg, pc_width());
    emit_program(out, &cfg);
    emit_footer(out, &cfg);
    if (ferror(out)) {
        fprintf(stderr, "c2hdl: failed while writing HDL\n");
        return 1;
    }
    if (cfg.output && fclose(out) != 0) {
        fprintf(stderr, "c2hdl: failed to close %s\n", cfg.output);
        return 1;
    }
    if (cfg.tb)
        emit_testbench(&cfg, pc_width());
    if (unmapped_count)
        fprintf(stderr, "c2hdl: warning: %d instructions were emitted as NOP\n", unmapped_count);
    return 0;
}

/* gcc -std=c99 -O2 -Wall -Wextra -Werror -o c2hdl c2hdl.c */
