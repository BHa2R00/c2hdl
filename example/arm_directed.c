/* ARMv4T/A32 directed regression.
 *
 * ARM's int is 32 bits, so the golden values come from a native 32-bit build.
 * Each function targets one area the task document lists: data processing with
 * immediate/shifted operands, every accepted predicate at its NZCV boundary,
 * byte/halfword/word load/store with sign extension, multiple-register
 * transfers, and direct/indirect control flow including recursion. */
typedef unsigned int u32;
typedef int s32;
typedef unsigned short u16;
typedef short s16;
typedef unsigned char u8;
typedef signed char s8;

volatile u32 arm_out[24];

u32 d_add(u32 a, u32 b) { return a + b; }
u32 d_sub(u32 a, u32 b) { return a - b; }
u32 d_rsb(u32 a) { return 0x80000000u - a; }
u32 d_logic(u32 a, u32 b) { return (a & b) | (a ^ b) | ~a; }
u32 d_bic(u32 a, u32 b) { return a & ~b; }
u32 d_mvn(void) { return ~0x00FF00FFu; }

/* Shifted second operands and the shifter carry. */
u32 d_shift_lsl(u32 a, u32 n) { return a << (n & 31); }
u32 d_shift_lsr(u32 a, u32 n) { return a >> (n & 31); }
s32 d_shift_asr(s32 a, u32 n) { return a >> (n & 31); }
u32 d_shift_ror(u32 a, u32 n) { return (a >> (n & 31)) | (a << (32 - (n & 31))); }
u32 d_shift_rrx(u32 a) { return (a >> 1) | (a << 31); }
u32 d_add_scaled(u32 *p, u32 i) { return p[i]; }

/* Condition-code boundaries: signed overflow, unsigned carry, zero. */
u32 d_cmp_signed(s32 a, s32 b)
{
  if (a < b) return 1;
  if (a > b) return 2;
  return 3;
}
u32 d_cmp_unsigned(u32 a, u32 b)
{
  if (a < b) return 1;
  if (a > b) return 2;
  return 3;
}
u32 d_overflow(void)
{
  s32 a = 0x7FFFFFFF;
  s32 b = a + 1;
  return (b < 0) ? 1 : 0;
}
u32 d_cond_select(s32 a, s32 b) { return a > b ? a : b; }
u32 d_cond_and(u32 a, u32 b) { return (a && b) ? 0x10 : 0x20; }

/* Byte, halfword and word accesses. */
u32 d_byte(volatile u8 *p, u8 v)
{
  u8 t = *p;
  *p = v;
  return (u32)(u8)(t + v);
}
u32 d_half(volatile u16 *p, u16 v)
{
  u16 t = *p;
  *p = v;
  return (u32)(u16)(t + v);
}
s32 d_signed_byte(volatile s8 *p) { return (s32)*p; }
s32 d_signed_half(volatile s16 *p) { return (s32)*p; }

/* Pre/post-index and writeback forms. */
u32 d_walk(u32 *p, u32 n)
{
  u32 s = 0;
  u32 i;
  for (i = 0; i < n; i++) s += *p++;
  return s;
}

/* Multiple-register transfers and a nested call chain. */
static u32 table[8] = { 11, 22, 33, 44, 55, 66, 77, 88 };

u32 d_sum_table(void)
{
  u32 s = 0;
  u32 i;
  for (i = 0; i < 8; i++) s += table[i];
  return s;
}

u32 d_leaf(u32 a) { return a ^ 0x5A5A5A5Au; }
u32 d_nested(u32 a, u32 b) { return d_leaf(a) + d_leaf(b); }
u32 d_rec(u32 n)
{
  if (n < 2) return n;
  return d_rec(n - 1) + d_rec(n - 2);
}

/* Indirect call through a table of function pointers. */
u32 d_apply(u32 (*fn)(u32), u32 a) { return fn(a); }

u32 arm_directed(void)
{
  u32 buf[4];
  u32 total = 0;
  u32 i;
  buf[0] = 0x11; buf[1] = 0x22; buf[2] = 0x33; buf[3] = 0x44;

  arm_out[0]  = d_add(0x80000000u, 0x80000000u);   /* wraparound */
  arm_out[1]  = d_sub(0, 1);                        /* borrow */
  arm_out[2]  = d_rsb(0x1000);
  arm_out[3]  = d_logic(0xF0F0F0F0u, 0x0FF00FF0u);
  arm_out[4]  = d_bic(0xFFFFFFFFu, 0x0000FFFFu);
  arm_out[5]  = d_mvn();
  arm_out[6]  = d_shift_lsl(0x12345678u, 4);
  arm_out[7]  = d_shift_lsr(0x12345678u, 4);
  arm_out[8]  = (u32)d_shift_asr((s32)-1024, 3);
  arm_out[9]  = d_shift_ror(0x12345678u, 8);
  arm_out[10] = d_shift_rrx(0x00000001u);
  arm_out[11] = d_add_scaled(buf, 2);
  arm_out[12] = d_cmp_signed(-5, 3);
  arm_out[13] = d_cmp_unsigned(0xFFFFFFFFu, 1);
  arm_out[14] = d_overflow();
  arm_out[15] = d_cond_select(-9, 4);
  arm_out[16] = d_cond_and(0, 7);
  arm_out[17] = d_byte((volatile u8 *)buf, 0x9A);
  arm_out[18] = d_half((volatile u16 *)buf, 0x1234);
  arm_out[19] = (u32)d_signed_byte((volatile s8 *)buf);
  arm_out[20] = (u32)d_signed_half((volatile s16 *)buf);
  arm_out[21] = d_walk(buf, 4);
  arm_out[22] = d_sum_table();
  arm_out[23] = d_nested(0x11111111u, 0x22222222u) + d_rec(6) + d_apply(d_leaf, 0x77u);

  for (i = 0; i < 24; i++)
    total += arm_out[i];
  return total;
}
