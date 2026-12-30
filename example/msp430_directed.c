/* MSP430 directed regression.
 *
 * Each function targets one area the task document lists: byte/word accesses
 * and 16-bit wraparound, every addressing mode the toolchain emits, the
 * single-memory ALU forms, the condition-code boundaries, call/return through
 * the stack, and GCC's multiword arithmetic helpers.
 *
 * MSP430's int is 16 bits, so every value here uses explicit width types and the
 * golden output comes from a 16-bit reference build rather than a 32-bit host. */
#include <stdint.h>

volatile uint16_t msp_out[24];

/* ---- byte and word accesses, wraparound, sign extension ---- */
uint16_t d_wrap16(void)
{
  uint16_t a = 0xFFFF;
  return (uint16_t)(a + 1);          /* 16-bit wraparound */
}

uint16_t d_signext(int16_t a)
{
  return (uint16_t)(a >> 3);          /* arithmetic shift keeps the sign */
}

uint16_t d_bytes(uint8_t *p, uint8_t v)
{
  uint8_t t = *p;
  *p = v;
  t += v;
  t &= 0x0F;
  t |= 0x80;
  t ^= 0x5A;
  return t;
}

/* ---- addressing modes ---- */
static uint16_t table[8] = { 10, 20, 30, 40, 50, 60, 70, 80 };

uint16_t d_indexed(uint16_t i)  { return table[i]; }
uint16_t d_symbol(void)         { return table[3]; }
uint16_t d_autoinc(void)
{
  uint16_t *p = table;
  uint16_t a = *p++;
  uint16_t b = *p++;
  return (uint16_t)(a + b);
}

/* ---- single-memory ALU vs two-memory ALU ---- */
uint16_t d_single_mem(uint16_t *p)
{
  uint16_t s = 0;
  s += p[0];                          /* add @Rn+, s  -- one transaction */
  s += p[1];
  return s;
}

uint16_t d_two_mem_move(void)
{
  uint16_t a[2], b[2];
  a[0] = 0x1234;
  a[1] = 0x5678;
  b[0] = a[0];                        /* mov 2(r12), 0(r12) -- read + write */
  b[1] = a[1];
  return (uint16_t)(b[0] + b[1]);
}

/* ---- condition-code boundaries ---- */
uint16_t d_cmp_signed(int16_t a, int16_t b)
{
  if (a < b) return 1;
  if (a > b) return 2;
  return 3;                           /* uses N and V, not the unsigned carry */
}

uint16_t d_cmp_unsigned(uint16_t a, uint16_t b)
{
  if (a < b) return 1;                /* no-borrow carry */
  if (a > b) return 2;
  return 3;
}

uint16_t d_zero_flag(uint16_t a)
{
  if (a == 0) return 1;
  return 0;
}

/* ---- loops, signed counters, shift/rotate ---- */
uint16_t d_countdown(int16_t n)
{
  uint16_t s = 0;
  while (n > 0) { s = (uint16_t)(s + n); n--; }
  return s;
}

uint16_t d_shift(uint16_t a, uint8_t n)
{
  return (uint16_t)((uint16_t)(a << n) | (uint16_t)(a >> (16 - n)));
}

/* ---- multiword arithmetic through the libgcc helpers ---- */
uint16_t d_add32(uint32_t a, uint32_t b)  { return (uint16_t)(a + b); }
uint16_t d_mul16(uint16_t a, uint16_t b)  { return (uint16_t)(a * b); }
uint16_t d_div16(uint16_t a, uint16_t b)  { return (uint16_t)(a / b); }

/* ---- call/return, nesting and recursion ---- */
uint16_t d_nested(uint16_t a, uint16_t b);
uint16_t d_leaf(uint16_t a)         { return (uint16_t)(a ^ 0x5A5A); }
uint16_t d_nested(uint16_t a, uint16_t b)
{
  return (uint16_t)(d_leaf(a) + d_leaf(b));
}
uint16_t d_rec(uint16_t n)
{
  if (n < 2) return n;
  return (uint16_t)(d_rec((uint16_t)(n - 1)) + d_rec((uint16_t)(n - 2)));
}

uint16_t msp_directed(void)
{
  uint16_t buf[4];
  uint16_t total = 0;
  uint16_t i;
  buf[0] = 3; buf[1] = 5; buf[2] = 7; buf[3] = 11;

  msp_out[0]  = d_wrap16();
  msp_out[1]  = d_signext((int16_t)-100);
  msp_out[2]  = d_bytes((uint8_t *)buf, 9);
  msp_out[3]  = d_indexed(2);
  msp_out[4]  = d_symbol();
  msp_out[5]  = d_autoinc();
  msp_out[6]  = d_single_mem(table);
  msp_out[7]  = d_two_mem_move();
  msp_out[8]  = d_cmp_signed((int16_t)-5, (int16_t)3);
  msp_out[9]  = d_cmp_unsigned(65535, 1);
  msp_out[10] = d_zero_flag(0);
  msp_out[11] = d_countdown(5);
  msp_out[12] = d_shift(0x1234, 3);
  msp_out[13] = d_add32(0x12340000ul, 0x00005678ul);
  msp_out[14] = d_mul16(37, 5);
  msp_out[15] = d_div16(1234, 8);
  msp_out[16] = d_nested(0x1111, 0x2222);
  msp_out[17] = d_rec(6);

  for (i = 0; i < 18; ++i)
    total = (uint16_t)(total + msp_out[i]);
  return total;
}
