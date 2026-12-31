/* Portable directed regression for every c2hdl target.
 *
 * This is deliberately ordinary, target-independent C99: it uses only the
 * explicit-width types from include/stdint.h, never assumes a 16- or 32-bit
 * `int`, and never casts a pointer to an integer.  The same single source is
 * compiled unchanged for rv32, msp430 and arm, and the array it leaves in
 * memory is compared against the same source built for the host.  If a target
 * needed its own copy of this file, c2hdl would not be doing its job.
 *
 * Each function targets one area the task document lists: byte/half/word
 * memory traffic, 16- and 32-bit wraparound, every addressing mode the
 * compilers emit, condition-code boundaries, shifts/rotates, multi-word
 * helpers, calls, recursion and indirect calls. */
#include <stdint.h>

volatile uint32_t directed_out[32];

/* ---- 16-bit wraparound and sign extension ---- */
static uint16_t d_wrap16(void)
{
    uint16_t a = 0xFFFFu;
    return (uint16_t)(a + 1u);
}

static uint16_t d_arith_shift(int16_t a)
{
    return (uint16_t)(a >> 3);
}

/* ---- byte and halfword memory traffic ---- */
static uint32_t d_bytes(volatile uint8_t *p, uint8_t v)
{
    uint8_t t = *p;
    *p = v;
    t = (uint8_t)(t + v);
    t = (uint8_t)(t & 0x0Fu);
    t = (uint8_t)(t | 0x80u);
    t = (uint8_t)(t ^ 0x5Au);
    return (uint32_t)t;
}

static uint32_t d_halves(volatile uint16_t *p, uint16_t v)
{
    uint16_t t = *p;
    *p = v;
    return (uint32_t)(uint16_t)(t + v);
}

/* ---- symbols, indexing and auto-increment walks ---- */
static uint16_t table[8] = { 10, 20, 30, 40, 50, 60, 70, 80 };

static uint32_t d_indexed(uint16_t i)
{
    return table[i];
}

static uint32_t d_symbol(void)
{
    return table[3];
}

static uint32_t d_walk(void)
{
    uint16_t *p = table;
    uint32_t s = 0;
    uint16_t i;
    for (i = 0; i < 8; i++)
        s += *p++;
    return s;
}

/* ---- 32-bit arithmetic: multiword on 16-bit targets, helpers on all ---- */
static uint32_t d_add32(uint32_t a, uint32_t b) { return a + b; }
static uint32_t d_sub32(uint32_t a, uint32_t b) { return a - b; }
static uint32_t d_mul32(uint32_t a, uint32_t b) { return a * b; }
static uint32_t d_div32(uint32_t a, uint32_t b) { return a / b; }
static uint32_t d_mod32(uint32_t a, uint32_t b) { return a % b; }
static int32_t  d_sdiv32(int32_t a, int32_t b)  { return a / b; }

/* ---- condition-code boundaries ---- */
static uint32_t d_cmp_signed(int16_t a, int16_t b)
{
    if (a < b) return 1;
    if (a > b) return 2;
    return 3;
}

static uint32_t d_cmp_unsigned(uint16_t a, uint16_t b)
{
    if (a < b) return 1;
    if (a > b) return 2;
    return 3;
}

static uint32_t d_zero_flag(uint16_t a)
{
    return (a == 0) ? 1u : 0u;
}

/* ---- loops and shifts ---- */
static uint16_t d_countdown(int16_t n)
{
    uint16_t s = 0;
    while (n > 0) {
        s = (uint16_t)(s + (uint16_t)n);
        n--;
    }
    return s;
}

static uint16_t d_rotate16(uint16_t a, uint8_t n)
{
    return (uint16_t)(((uint16_t)(a << n)) | ((uint16_t)(a >> (16u - n))));
}

/* ---- call/return, nesting, recursion and an indirect call ---- */
typedef uint32_t (*fn_t)(uint32_t);

static uint32_t d_leaf(uint32_t a)     { return a ^ 0x5A5A5A5Au; }
static uint32_t d_nested(uint32_t a, uint32_t b) { return d_leaf(a) + d_leaf(b); }

static uint32_t d_rec(uint16_t n)
{
    if (n < 2)
        return n;
    return d_rec((uint16_t)(n - 1u)) + d_rec((uint16_t)(n - 2u));
}

static uint32_t d_apply(fn_t fn, uint32_t a) { return fn(a); }

/* ---- the benchmark loop, compiled from the same code on every target ---- */
typedef struct { volatile uint16_t a, b, c; volatile int16_t k; } counter_t;
static counter_t counter = { 0, 1, 0, 16 };

static void fibonacci_step(counter_t *t)
{
    t->c = (uint16_t)(t->a + t->b);
    t->a = t->b;
    t->b = t->c;
}

static void fibonacci(counter_t *t)
{
    while (--t->k >= 0)
        fibonacci_step(t);
}

uint32_t directed(void)
{
    volatile uint8_t  buf8[8];
    volatile uint16_t buf16[4];
    uint32_t total = 0;
    uint16_t i;

    for (i = 0; i < 8; i++) buf8[i] = (uint8_t)(0xF0u + i);
    for (i = 0; i < 4; i++) buf16[i] = (uint16_t)(0x1100u * (i + 1u));

    directed_out[0]  = d_wrap16();
    directed_out[1]  = d_arith_shift((int16_t)-100);
    directed_out[2]  = d_bytes((volatile uint8_t *)&buf8[1], 0x9Au);
    directed_out[3]  = d_halves((volatile uint16_t *)&buf16[1], 0x1234u);
    directed_out[4]  = d_indexed(2);
    directed_out[5]  = d_symbol();
    directed_out[6]  = d_walk();
    directed_out[7]  = d_add32(0xFFFFF000u, 0x00002345u);
    directed_out[8]  = d_sub32(0x00001000u, 0x00002000u);
    directed_out[9]  = d_mul32(0x12345u, 0x6789u);
    directed_out[10] = d_div32(0x12345678u, 0x00000123u);
    directed_out[11] = d_mod32(0x12345678u, 0x00000123u);
    directed_out[12] = (uint32_t)d_sdiv32(-123456, 37);
    directed_out[13] = d_cmp_signed((int16_t)-5, (int16_t)3);
    directed_out[14] = d_cmp_unsigned(0xFFFFu, 1u);
    directed_out[15] = d_zero_flag(0);
    directed_out[16] = d_zero_flag(0x8000u);
    directed_out[17] = d_countdown(5);
    directed_out[18] = d_rotate16(0x1234u, 3);
    directed_out[19] = d_nested(0x11111111u, 0x22222222u);
    directed_out[20] = d_rec(10);
    directed_out[21] = d_apply(d_leaf, 0x00000077u);
    directed_out[22] = (uint32_t)buf8[1];
    directed_out[23] = (uint32_t)buf16[1];

    fibonacci(&counter);
    directed_out[24] = counter.a;
    directed_out[25] = counter.b;
    directed_out[26] = counter.c;
    directed_out[27] = (uint32_t)(uint16_t)counter.k;

    for (i = 0; i < 28; i++)
        total += directed_out[i];
    directed_out[28] = total;
    return total;
}
