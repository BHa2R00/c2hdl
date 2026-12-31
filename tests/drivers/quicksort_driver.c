/* Deterministic driver for example/quicksort.c: push 16 values, sort, pop. */
#include <stdint.h>
#define HW_OUT_N 32
volatile uint32_t hw_out[HW_OUT_N];
#include "example/quicksort.c"
void hw_entry(void)
{
    filo_t f;
    pr_t pr[16];
    int A[16];
    int k, acc = 1;
    f.a_top = 0;
    f.A = A;
    f.pr = pr;
    for (k = 0; k < 16; k++) {
        acc = (acc * 13 + 7) & 0xff;
        f.a = (acc & 0x7f) - 64;
        push_a(&f);
    }
    quicksort(&f);
    for (k = 0; k < 16; k++) {
        pop_a(&f);
        hw_out[k] = (uint32_t)f.a;
    }
    hw_out[16] = (uint32_t)A[0];
    hw_out[17] = (uint32_t)A[8];
    hw_out[18] = (uint32_t)A[15];
    hw_out[19] = (uint32_t)f.a_top;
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
