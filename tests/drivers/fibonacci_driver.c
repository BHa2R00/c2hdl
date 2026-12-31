/* Deterministic driver for example/fibonacci.c: one counter_t, k=16. */
#include <stdint.h>
#define HW_OUT_N 4
volatile uint32_t hw_out[HW_OUT_N];
#include "example/fibonacci.c"
void hw_entry(void)
{
    counter_t c;
    c.a = 0; c.b = 1; c.c = 0; c.k = 16;
    fibonacci(&c);
    hw_out[0] = (uint32_t)c.a;
    hw_out[1] = (uint32_t)c.b;
    hw_out[2] = (uint32_t)c.c;
    hw_out[3] = (uint32_t)c.k;
}

#ifdef HW_HOST_MAIN
/* Declared by hand: the project's freestanding include/ directory shadows the
 * host libc headers, and the host reference must not pull in the device stdio
 * implementation under test. */
int printf(const char *, ...);
int main(void)
{
    unsigned i;
    hw_entry();
    for (i = 0; i < HW_OUT_N; i++)
        printf("%08x\n", (unsigned)hw_out[i]);
    return 0;
}
#endif
