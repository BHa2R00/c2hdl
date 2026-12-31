/* Host reference for the MSP430 directed test: prints the msp_out array after
 * msp_directed() runs, one hexadecimal value per line. */
#include <stdio.h>
typedef unsigned short u16;
extern volatile u16 msp_out[24];
extern u16 msp_directed(void);
int main(void)
{
    u16 i;
    (void)msp_directed();
    for (i = 0; i < 18; i++)
        printf("%04x\n", msp_out[i]);
    return 0;
}
