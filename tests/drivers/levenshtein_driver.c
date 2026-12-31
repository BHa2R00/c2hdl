/* Deterministic driver for example/levenshtein.c with short strings. */
#include <stdint.h>
#define HW_OUT_N 4
volatile uint32_t hw_out[HW_OUT_N];
#include "example/levenshtein.c"
void hw_entry(void)
{
    char a[] = "abcd";
    char b[] = "abxd";
    char c[] = "kitten";
    hw_out[0] = (uint32_t)levenshtein(a, 4, b, 4);
    hw_out[1] = (uint32_t)levenshtein(a, 4, b, 3);
    hw_out[2] = (uint32_t)levenshtein(a, 2, a, 2);
    hw_out[3] = (uint32_t)levenshtein(c, 3, b, 3);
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
