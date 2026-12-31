/* Deterministic driver for example/binarysearch.c. */
#include <stdint.h>
#define HW_OUT_N 8
volatile uint32_t hw_out[HW_OUT_N];
#include "example/binarysearch.c"
void hw_entry(void)
{
    int A[32];
    int k;
    for (k = 0; k < 32; k++)
        A[k] = k * 7 - 50;
    hw_out[0] = (uint32_t)binarysearch(A, 0, 32, -50);
    hw_out[1] = (uint32_t)binarysearch(A, 0, 32, 0);
    hw_out[2] = (uint32_t)binarysearch(A, 0, 32, 167);
    hw_out[3] = (uint32_t)binarysearch(A, 0, 32, 3);
    hw_out[4] = (uint32_t)binarysearch(A, 0, 32, -1000);
    hw_out[5] = (uint32_t)binarysearch(A, 0, 32, 1000);
    hw_out[6] = (uint32_t)A[0];
    hw_out[7] = (uint32_t)A[31];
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
