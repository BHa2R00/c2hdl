/* Deterministic driver for example/jal_symbol.c. */
#include <stdint.h>
#define HW_OUT_N 8
volatile uint32_t hw_out[HW_OUT_N];
#include "example/jal_symbol.c"
void hw_entry(void)
{
    int k;
    for (k = 0; k < 8; k++)
        hw_out[k] = (uint32_t)target_fn(k * 5 - 7);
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
