/* Deterministic driver for example/tea.c: 4 rounds encrypt then decrypt. */
#include <stdint.h>
#define HW_OUT_N 8
volatile uint32_t hw_out[HW_OUT_N];
#include "example/tea.c"
void hw_entry(void)
{
    tea_t e;
    unsigned short dat[3];
    unsigned short key[4];
    dat[0] = 0x4443; dat[1] = 0x4241; dat[2] = 0;
    key[0] = 0x1234; key[1] = 0x5678; key[2] = 0x9ABC; key[3] = 0xDEF1;
    e.round = 4;
    e.dat = dat;
    e.key = key;
    tinyenc(&e);
    hw_out[0] = (uint32_t)e.dat[0];
    hw_out[1] = (uint32_t)e.dat[1];
    tinydec(&e);
    hw_out[2] = (uint32_t)e.dat[0];
    hw_out[3] = (uint32_t)e.dat[1];
    hw_out[4] = (uint32_t)swmul(7, -3);
    hw_out[5] = (uint32_t)swmul(-9, -11);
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
