/* Software division helpers for targets whose GCC multilib has none.
 *
 * riscv32-unknown-elf ships no rv32e multilib, so its libgcc is always an
 * rv32i build: the linker refuses to merge the two ISA attributes and the
 * link fails with "mis-matched ISA string to merge 'i' and 'e'".  rv32e has
 * no M extension either, so example/prime.c -- which divides -- has nothing
 * to call.  These four routines stand in for the libgcc members that could
 * not be linked; they follow the RISC-V division result conventions, which
 * is what the rv32i/rv32im builds of the same program produce:
 *   divide by zero -> quotient all ones, remainder the dividend
 *   INT_MIN / -1   -> quotient INT_MIN, remainder 0
 *
 * Only the rv32e target passes this file to the compiler. */
#include <stdint.h>

#ifndef HW_HOST_MAIN

static uint32_t udivmod32(uint32_t n, uint32_t d, uint32_t *rem)
{
    uint32_t q = 0;
    uint32_t r = 0;
    int i;
    if (d == 0) {
        if (rem)
            *rem = n;
        return 0xffffffffu;
    }
    for (i = 31; i >= 0; --i) {
        r = (r << 1) | ((n >> i) & 1u);
        if (r >= d) {
            r -= d;
            q |= (uint32_t)1u << i;
        }
    }
    if (rem)
        *rem = r;
    return q;
}

uint32_t __udivsi3(uint32_t n, uint32_t d)
{
    return udivmod32(n, d, 0);
}

uint32_t __umodsi3(uint32_t n, uint32_t d)
{
    uint32_t r;
    (void)udivmod32(n, d, &r);
    return r;
}

int32_t __divsi3(int32_t n, int32_t d)
{
    uint32_t un = (uint32_t)n, ud = (uint32_t)d;
    uint32_t sign = 0, q;
    if (d == 0)
        return -1;
    if (n == (int32_t)0x80000000u && d == -1)
        return n;
    if (n < 0) { un = (uint32_t)(-n); sign ^= 1u; }
    if (d < 0) { ud = (uint32_t)(-d); sign ^= 1u; }
    q = udivmod32(un, ud, 0);
    return sign ? -(int32_t)q : (int32_t)q;
}

int32_t __modsi3(int32_t n, int32_t d)
{
    uint32_t un = (uint32_t)n, ud = (uint32_t)d;
    uint32_t sign = 0, r;
    if (d == 0)
        return n;
    if (n == (int32_t)0x80000000u && d == -1)
        return 0;
    if (n < 0) { un = (uint32_t)(-n); sign = 1u; }
    if (d < 0) { ud = (uint32_t)(-d); }
    (void)udivmod32(un, ud, &r);
    return sign ? -(int32_t)r : (int32_t)r;
}

#endif /* !HW_HOST_MAIN */
