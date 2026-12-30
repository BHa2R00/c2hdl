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

#define INS_MEMORY 1u
#define INS_CONTROL 2u
#define INS_LINK 4u

typedef struct {
    char *s;
    size_t len;
    size_t cap;
} StrBuf;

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
} Config;

static Instruction *ins;
static size_t ins_count;
static size_t ins_cap;
static uint32_t *labels;
static size_t label_count;
static size_t label_cap;
static int reg_used[32];
static int msb = 31;
static int unmapped_count;
static size_t scheduled_groups;
static uint32_t *opt1_live_out;
static uint32_t *opt1_exact_masks;
static uint32_t opt1_probe_mask;
static unsigned long opt1_forwarded;
static unsigned long opt1_eliminated;
static unsigned long opt1_changed_regions;
static CVariable *c_variables;
static size_t c_variable_count;
static size_t c_variable_cap;

static const char *const reg_names[REG_COUNT] = {
    "ra", "sp", "gp", "tp", "t0", "t1", "t2", "t3",
    "t4", "t5", "t6", "s0", "s1", "s2", "s3", "s4",
    "s5", "s6", "s7", "s8", "s9", "s10", "s11", "a0",
    "a1", "a2", "a3", "a4", "a5", "a6", "a7"
};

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

static int register_index(const char *name, int rv32e)
{
    int i;
    for (i = 0; i < REG_COUNT; ++i) {
        if (streq(name, reg_names[i])) {
            if (rv32e && ((i >= 7 && i <= 10) || (i >= 13 && i <= 22) || i >= 29))
                return -1;
            return i;
        }
    }
    return -1;
}

static void mark_register(const char *name, int rv32e)
{
    int index = register_index(name, rv32e);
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
    if (!load)
        sb_printf(&b, "wdata <= %s%s; ", rd,
                  size == 2 ? "" : size == 1 ? "[15:0]" : "[7:0]");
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

static void translate_instruction(Instruction *item)
{
    static const char *const moves[] = {"mv", "li", "move", NULL};
    static const char *const unary[] = {"not", "neg", "negu", NULL};
    static const char *const binary_names[] = {
        "add", "addi", "addu", "addiu", "and", "andi", "nand", "nandi",
        "or", "ori", "nor", "nori", "xor", "xori", "sll", "slli",
        "sllv", "sllvi", "srl", "srli", "srlv", "srlvi", "sub", "subi",
        "subu", "subiu", "mul", "muli", "mulu", "div", "divi", "divu", NULL
    };
    static const char *const binary_symbols[] = {
        "+", "+", "+", "+", "&", "&", "~&", "~&",
        "|", "|", "~|", "~|", "^", "^", "<<", "<<",
        "<<", "<<", ">>", ">>", ">>", ">>", "-", "-",
        "-", "-", "*", "*", "*", "/", "/", "/", NULL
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
                sb_init(&b);
                if (shifts)
                    sb_printf(&b, "%s <= $unsigned(%s) %s %s;", a0, a1, binary_symbols[i], a2);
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
            item->flags |= INS_CONTROL;
            simple_body(item, "pc <= %s;", a0, "", "");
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

static int all_hex_token(const char *s, size_t n)
{
    size_t i;
    if (n < 4)
        return 0;
    for (i = 0; i < n; ++i)
        if (!is_hex(s[i]))
            return 0;
    return 1;
}

static void read_assembly(const Config *cfg)
{
    FILE *file = fopen(cfg->input, "r");
    char line[LINE_CAP];
    int rv32e = streq(cfg->cpu, "rv32e") || streq(cfg->cpu, "rv32em");
    if (!file) {
        fprintf(stderr, "c2hdl: cannot open %s\n", cfg->input);
        exit(1);
    }
    if (streq(cfg->cpu, "rv64i"))
        msb = 63;
    while (fgets(line, sizeof(line), file)) {
        char *text = trim(line);
        char *semi;
        const char *after;
        uint32_t address;
        char *p;
        char *token;
        char *rest;
        size_t token_len;
        Instruction *item;
        int i;

        semi = strchr(text, ';');
        if (semi)
            *semi = '\0';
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
        if (all_hex_token(token, token_len)) {
            p = trim(p);
            token = p;
            while (*p && !isspace((unsigned char)*p))
                ++p;
            token_len = (size_t)(p - token);
        }
        if (!token_len || token_len >= OP_CAP)
            continue;
        item = add_instruction(address);
        memcpy(item->op, token, token_len);
        item->op[token_len] = '\0';
        if (streq(item->op, "ruipc"))
            copy_string(item->op, OP_CAP, "auipc");
        rest = trim(p);
        normalize_args(item, rest);
        for (i = 0; i < item->argc; ++i)
            mark_register(item->arg[i], rv32e);
        translate_instruction(item);
    }
    if (ferror(file))
        die("failed while reading assembly");
    (void)fclose(file);
    if (!ins_count)
        die("no objdump instructions found");
    reg_used[0] = 1; /* idle detection and the return protocol always use ra0. */
    {
        size_t i;
        for (i = 0; i < ins_count; ++i)
            ins[i].next_pc = i + 1 < ins_count ? ins[i + 1].pc : ins[i].pc + 4;
    }
}

static void add_c_location(CVariable *variable, uint32_t start, uint32_t end, int reg)
{
    CLocation *location;
    if (reg < 0 || reg >= REG_COUNT || end <= start)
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
    if (reg >= 0 && reg < REG_COUNT)
        add_c_location(variable, function_start, function_end, reg);
}

static const char *readelf_value(char *text)
{
    char *colon = strrchr(text, ':');
    return colon ? trim(colon + 1) : trim(text);
}

static int parse_dwarf_register(const char *text)
{
    static const char *const dwarf_names[32] = {
        "zero", "ra", "sp", "gp", "tp", "t0", "t1", "t2",
        "s0", "s1", "a0", "a1", "a2", "a3", "a4", "a5",
        "a6", "a7", "s2", "s3", "s4", "s5", "s6", "s7",
        "s8", "s9", "s10", "s11", "t3", "t4", "t5", "t6"
    };
    const char *op = strstr(text, "DW_OP_reg");
    char *end;
    long value;
    if (!op)
        return -1;
    op += 9;
    value = strtol(op, &end, 10);
    if (end == op || value < 1 || value > REG_COUNT)
        return -1;
    return register_index(dwarf_names[value], 0);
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
    limit = (uint64_t)max_pc + 4;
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
    fprintf(out, "      MEALY_SENTINEL: mealy_state_arch = 'h%X;\n", max_pc + 4);
    fprintf(out, "      MEALY_RETURN: mealy_state_arch = ra0;\n");
    fprintf(out, "      default: mealy_state_arch = 'h%X;\n", max_pc + 4);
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
    fprintf(out, "      'h%X: mealy_arch_state = MEALY_SENTINEL;\n", max_pc + 4);
    fprintf(out, "      default: mealy_arch_state = MEALY_SENTINEL;\n");
    fprintf(out, "    endcase\n  end\nendfunction\n");
}

static void emit_register_ports(FILE *out, int initial)
{
    int i;
    for (i = 0; i < REG_COUNT; ++i)
        if (reg_used[i])
            fprintf(out, ", %s%s", reg_names[i], initial ? "0" : "");
}

static void emit_initial_registers(FILE *out)
{
    int i;
    for (i = 0; i < REG_COUNT; ++i)
        if (reg_used[i])
            fprintf(out, "      %s <= %s0;\n", reg_names[i], reg_names[i]);
}

static void emit_declared_registers(FILE *out)
{
    int i;
    fprintf(out, "reg [%d:0] zero", msb);
    for (i = 0; i < REG_COUNT; ++i)
        if (reg_used[i])
            fprintf(out, ", %s", reg_names[i]);
    fprintf(out, ";\n");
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
    fprintf(out, cfg->optimize ? "output wire [%d:0] %s;\n" : "output reg [%d:0] %s;\n",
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
    for (i = 0; i < REG_COUNT; ++i) {
        if (reg_used[i]) {
            fprintf(out, "%s%s0", first ? "" : ", ", reg_names[i]);
            first = 0;
        }
    }
    fprintf(out, ";\n");
    fprintf(out, "wire [31:0] rdata_w = rdata;\n");
    fprintf(out, "wire [15:0] rdata_h = rdata;\n");
    fprintf(out, "wire [ 7:0] rdata_b = rdata;\n");
    emit_declared_registers(out);
    if (cfg->optimize)
        emit_state_mapping(out, cfg, pc_bits);
    fprintf(out, "always@(negedge %s or posedge %s) begin\n", cfg->rstb, cfg->clk);
    fprintf(out, "  if(!%s) begin\n", cfg->rstb);
    fprintf(out, "    zero <= %d'd0;\n", msb + 1);
    fprintf(out, "    %s <= 1;\n", cfg->idle);
    fprintf(out, "    valid <= 0;\n    write <= 0;\n    size <= 0;\n    addr = 0;\n");
    if (cfg->optimize)
        fprintf(out, "    mealy_state <= 0;\n");
    fprintf(out, "  end\n");
    fprintf(out, "  else begin\n    zero <= %d'd0;\n", msb + 1);
    fprintf(out, "    if(!%s) begin\n", cfg->setb);
    if (cfg->optimize)
        fprintf(out, "      mealy_state <= (%s0 == ra0) ? MEALY_RETURN : (%s0 > 'h%X) ? MEALY_SENTINEL : mealy_arch_state(%s0);\n",
                cfg->pc, cfg->pc, max_pc, cfg->pc);
    else
        fprintf(out, "      %s <= (%s0 > 'h%X) ? 'h%X + 4 : %s0;\n",
                cfg->pc, cfg->pc, max_pc, max_pc, cfg->pc);
    emit_initial_registers(out);
    fprintf(out, "      %s <= 0;\n    end\n", cfg->idle);
    fprintf(out, "    else if(!%s) begin\n", cfg->idle);
    if (cfg->optimize)
        fprintf(out, "      // c2hdl: every optimized superstate assigns its successor explicitly\n");
    else
        fprintf(out, "      %s <= (%s > 'h%X) ? 'h%X + 4 : %s + 4;\n",
                cfg->pc, cfg->pc, max_pc, max_pc, cfg->pc);
    fprintf(out, "      if(%s == ra0) %s <= 1;\n", cfg->pc, cfg->idle);
    fprintf(out, cfg->optimize ? "      case(mealy_state)\n" : "      case(%s)\n", cfg->pc);
}

static void emit_footer(FILE *out, const Config *cfg)
{
    if (cfg->optimize)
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

static void emit_baseline_group(FILE *out, const Config *cfg, size_t first, size_t last)
{
    size_t i;
    for (i = first; i < last; ++i) {
        emit_debug(out, cfg, &ins[i]);
        fprintf(out, "'h%08X : begin ", ins[i].pc);
        if (ins[i].next_pc != ins[i].pc + 4)
            fprintf(out, "%s <= %s + %u; ", cfg->pc, cfg->pc, ins[i].next_pc - ins[i].pc);
        emit_body(out, ins[i].body, 0);
        fprintf(out, " end\n");
    }
}

static void emit_next_state(FILE *out, const Instruction *item, int blocking, const char *indent)
{
    fprintf(out, "%smealy_state %s ", indent, blocking ? "=" : "<=");
    emit_state_value(out, state_for_pc(item->next_pc));
    fprintf(out, ";\n");
}

static void emit_dynamic_state(FILE *out, const char *expression, int blocking)
{
    fprintf(out, "mealy_state %s ((%s) == ra0) ? MEALY_RETURN : mealy_arch_state(%s);",
            blocking ? "=" : "<=", expression, expression);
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
    if (streq(item->op, "ret"))
        emit_dynamic_state(out, "ra", blocking);
    else if (streq(item->op, "jr"))
        emit_dynamic_state(out, item->arg[0], blocking);
    else
        die("internal error: unsupported dynamic control instruction");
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

typedef struct {
    char *rhs;
    int rd;
    int simple;
    int emit;
} Opt1Atom;

/* Return a simple architectural-register assignment and its RHS source range. */
static int opt1_simple_assignment(const Instruction *item, int *rd,
                                  const char **rhs_begin, const char **rhs_end)
{
    const char *assignment;
    const char *begin;
    const char *end;
    char lhs[ARG_CAP];
    size_t length;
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
    *rd = register_index(lhs, 0);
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
        reg = register_index(token, 0);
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
        int base = register_index(item->mem_base, 0);
        int data = register_index(item->mem_rd, 0);
        if (base >= 0)
            *reads |= (uint32_t)1u << base;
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
            rd = register_index(item->argc >= 2 ? item->arg[0] : "ra", 0);
            if (rd >= 0)
                *writes |= (uint32_t)1u << rd;
        } else if (streq(item->op, "jalr")) {
            const char *rd_name;
            const char *base;
            if (item->argc >= 3)      { rd_name = item->arg[0]; base = item->arg[2]; }
            else if (item->argc == 2) { rd_name = item->arg[1]; base = item->arg[1]; }
            else                      { rd_name = item->arg[0]; base = "ra"; }
            rd = register_index(rd_name, 0);
            if (rd >= 0)
                *writes |= (uint32_t)1u << rd;
            rd = register_index(base, 0);
            if (rd >= 0)
                *reads |= (uint32_t)1u << rd;
        } else if (streq(item->op, "ret")) {
            *reads |= (uint32_t)1u << 0;
        } else if (streq(item->op, "jr")) {
            rd = register_index(item->arg[0], 0);
            if (rd >= 0)
                *reads |= (uint32_t)1u << rd;
        } else {
            *reads = opt1_register_reads(item->body, item->body + strlen(item->body));
        }
        return;
    }
    if (opt1_simple_assignment(item, &rd, &rhs_begin, &rhs_end)) {
        *writes = (uint32_t)1u << rd;
        *reads = opt1_register_reads(rhs_begin, rhs_end);
    } else if (item->body) {
        /* Unknown side effects are conservatively treated as register readers. */
        *reads = opt1_register_reads(item->body, item->body + strlen(item->body));
    }
}

static uint32_t opt1_external_return_live(void)
{
    /* At the external sentinel preserve the C ABI stack/global pointers,
     * callee-saved registers, and return values.  Caller-saved temporaries such
     * as t0/t1 remain eligible for dead-write elimination. */
    uint32_t live = ((uint32_t)1u << 1) | ((uint32_t)1u << 2) |
                    ((uint32_t)1u << 3) | ((uint32_t)1u << 11) |
                    ((uint32_t)1u << 12) | ((uint32_t)1u << 23) |
                    ((uint32_t)1u << 24);
    int reg;
    for (reg = 16; reg <= 27; ++reg) /* s2 through s11 */
        live |= (uint32_t)1u << reg;
    return live;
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
            } else if (streq(ins[i].op, "jr") || streq(ins[i].op, "jalr")) {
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

static void opt1_escape_definitions(int active[REG_COUNT], Opt1Atom *atoms)
{
    int reg;
    for (reg = 0; reg < REG_COUNT; ++reg) {
        if (active[reg] >= 0)
            atoms[active[reg]].emit = 1;
        active[reg] = -1;
    }
}

static char *opt1_substitute(const char *begin, const char *end,
                             int active[REG_COUNT], Opt1Atom *atoms,
                             unsigned long *forwarded, int *ok)
{
    StrBuf result;
    const char *p = begin;
    sb_init(&result);
    *forwarded = 0;
    *ok = 1;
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
        reg = register_index(token, 0);
        if (reg >= 0 && active[reg] >= 0) {
            /* A sized cast preserves the architectural truncation that used to
             * happen when the intermediate RHS was assigned to its register. */
            sb_printf(&result, "(%d'(", msb + 1);
            sb_printf(&result, "%s", atoms[active[reg]].rhs);
            sb_printf(&result, "))");
            ++*forwarded;
        } else {
            sb_printf(&result, "%.*s", (int)(p - start), start);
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
static void emit_opt1_pure_group(FILE *out, const Config *cfg,
                                 size_t first, size_t last, size_t mask_first)
{
    size_t count = last - first;
    Opt1Atom *atoms = xcalloc(count, sizeof(*atoms));
    int active[REG_COUNT];
    uint32_t exact = UINT32_MAX;
    unsigned long forwarded_before = opt1_forwarded;
    unsigned long eliminated_before = opt1_eliminated;
    size_t i;
    int reg;
    for (reg = 0; reg < REG_COUNT; ++reg)
        active[reg] = -1;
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
            char *rhs = opt1_substitute(rhs_begin, rhs_end, active, atoms,
                                        &forwarded, &ok);
            if (!ok) {
                opt1_escape_definitions(active, atoms);
                rhs = opt1_original_rhs(rhs_begin, rhs_end);
            } else {
                opt1_forwarded += forwarded;
            }
            atoms[i].rhs = rhs;
            atoms[i].rd = rd;
            atoms[i].simple = 1;
            atoms[i].emit = 0;
            /* Overwriting a register kills its older definition.  The older
             * atom remains elided unless it escaped through an unsupported use. */
            active[rd] = i;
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
        }
    }
    for (reg = 0; reg < REG_COUNT; ++reg) {
        if (active[reg] >= 0 &&
            ((opt1_live_out[last - 1] | opt1_probe_mask) & ((uint32_t)1u << reg)))
            atoms[active[reg]].emit = 1;
    }
    for (i = 0; i < count; ++i) {
        if (atoms[i].simple && !atoms[i].emit) {
            exact &= ~((uint32_t)1u << atoms[i].rd);
            ++opt1_eliminated;
        }
    }
    opt1_exact_masks[mask_first] &= exact;
    if (forwarded_before != opt1_forwarded || eliminated_before != opt1_eliminated)
        ++opt1_changed_regions;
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
    if (item->mem_write)
        fprintf(out, "wdata <= %s%s; ", item->mem_rd,
                item->mem_size == 2 ? "" : item->mem_size == 1 ? "[15:0]" : "[7:0]");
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
    if (ins[first].flags & INS_LINK) {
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
    if (cfg->opt1 && memory + 1 < last)
        emit_opt1_pure_group(out, cfg, memory + 1, last, first);
    else
        for (i = memory + 1; i < last; ++i)
            emit_pure_instruction(out, cfg, &ins[i]);
    fprintf(out, "    end\nend\n");
}

static size_t next_group(size_t first)
{
    size_t i = first;
    int memory_seen = 0;
    while (i < ins_count) {
        if (i > first && (ins[i].leader || (ins[i].flags & INS_LINK) ||
                          (memory_seen && (ins[i].flags & INS_MEMORY))))
            break;
        if (ins[i].flags & INS_MEMORY)
            memory_seen = 1;
        ++i;
        if (ins[i - 1].flags & INS_CONTROL)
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
        if (cfg->optimize)
            emit_optimized_group(out, cfg, first, last);
        else
            emit_baseline_group(out, cfg, first, last);
        ++groups;
        first = last;
    }
    if (cfg->optimize)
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
            else if (register_index(token, 0) >= 0)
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
    rd = register_index(item->mem_rd, 0);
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
    for (reg = 0; reg < REG_COUNT; ++reg)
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
    for (reg = 0; reg < REG_COUNT; ++reg) {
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
    for (reg = 0; reg < REG_COUNT; ++reg) {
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
    fprintf(out, "localparam [PC_BITS-1:0] PC0 = 'h%X;\n", ins[0].pc);
    fprintf(out, "localparam [PC_BITS-1:0] RA0 = 'h%X;\n", max_pc + 4);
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
    for (i = 0; i < REG_COUNT; ++i)
        if (reg_used[i])
            fprintf(out, "reg [31:0] %s0;\n", reg_names[i]);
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
    for (i = 0; i < REG_COUNT; ++i)
        if (reg_used[i])
            fprintf(out, ",\n  .%s0(%s0)", reg_names[i], reg_names[i]);
    fprintf(out, "\n);\n\n");

    fprintf(out, "reg [31:0] mem [0:MEM_WORDS-1];\n");
    fprintf(out, "wire mem_in_range = (addr >= MEM_BASE) && (addr < MEM_BASE + MEM_WORDS*4);\n");
    if (cfg->axi) {
        emit_tb_axi_slave(out);
    } else {
        fprintf(out, "wire [31:0] mem_index = (addr - MEM_BASE) >> 2;\n");
        fprintf(out, "wire [31:0] mem_mask = (size == 2 ? 32'hffffffff : size == 1 ? 32'hffff : 32'hff) << (8*addr[1:0]);\n");
        fprintf(out, "always @(posedge clk) begin\n");
        fprintf(out, "  if (!rstb) begin ready <= 0; rdata <= 0; end\n");
        fprintf(out, "  else begin\n");
        fprintf(out, "    ready <= valid && mem_in_range;\n");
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
    for (i = 0; i < REG_COUNT; ++i) {
        if (!reg_used[i])
            continue;
        if (i == 0)
            fprintf(out, "  ra0 = RA0;\n");
        else if (i == 1)
            fprintf(out, "  sp0 = MEM_BASE + MEM_WORDS*4 - 4;\n");
        else if (i == 23)
            fprintf(out, "  a00 = MEM_BASE;\n");
        else
            fprintf(out, "  %s0 = 0;\n", reg_names[i]);
    }
    fprintf(out, "  #20 rstb = 1;\n  repeat (3) @(posedge clk);\n  setb = 1;\n");
    fprintf(out, "  wait (idle === 1'b1);\n");
    if (usable_c_variable_count()) {
        fprintf(out, "  for (init_index = 0; init_index < MEM_WORDS; init_index = init_index + 1) begin\n");
        fprintf(out, "    assert (mem[init_index] === c_model_mem[init_index]) else $fatal(1,\"C behavior memory mismatch at word %%0d\", init_index);\n");
        fprintf(out, "  end\n");
    }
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

    for (i = 1; i < argc; ++i) {
        if (streq(argv[i], "-s"))
            cfg.input = option_value(argc, argv, &i);
        else if (streq(argv[i], "-o"))
            cfg.output = option_value(argc, argv, &i);
        else if (streq(argv[i], "-tb"))
            cfg.tb = option_value(argc, argv, &i);
        else if (streq(argv[i], "--debug-info"))
            cfg.debug_info = option_value(argc, argv, &i);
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
        else if (streq(argv[i], "--mem-base")) {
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
    if (!streq(cfg.cpu, "rv32e") && !streq(cfg.cpu, "rv32em") &&
        !streq(cfg.cpu, "rv32i") && !streq(cfg.cpu, "rv32im") &&
        !streq(cfg.cpu, "rv64i")) {
        fprintf(stderr, "c2hdl: unsupported target: %s\n", cfg.cpu);
        return 2;
    }

    read_assembly(&cfg);
    if (cfg.debug_info) {
        read_debug_info(cfg.debug_info);
        if (cfg.tb && !usable_c_variable_count())
            fprintf(stderr, "c2hdl: warning: no register-resident C variables found in debug info\n");
    }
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
