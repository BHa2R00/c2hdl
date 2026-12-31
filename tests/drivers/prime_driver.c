/* Deterministic driver for example/prime.c: isqrt and primep tables. */
#include <stdint.h>
#define HW_OUT_N 16
volatile uint32_t hw_out[HW_OUT_N];
/* example/prime.c keeps its interactive main() outside #ifdef SIM, so rename
 * it for the driver.  The driver never calls it; with --gc-sections it is
 * dropped from the device image, and on the host it is harmless dead code.
 * printf/scanf are declared here only so the host build of that dead main is
 * well-formed without dragging in the device stdio implementation. */
int printf(const char *, ...);
int scanf(const char *, ...);
#define main example_prime_interactive_main
#include "example/prime.c"
#undef main
void hw_entry(void)
{
    int k;
    hw_out[0] = (uint32_t)isqrt(0);
    hw_out[1] = (uint32_t)isqrt(1);
    hw_out[2] = (uint32_t)isqrt(1000);
    hw_out[3] = (uint32_t)isqrt(65535);
    for (k = 0; k < 12; k++)
        hw_out[4 + k] = (uint32_t)primep(k * 7 + 1);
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
