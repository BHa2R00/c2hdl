/* Host reference for the ARM directed test: prints the arm_out array after
 * arm_directed() runs, one hexadecimal value per line. */
#include <stdio.h>
typedef unsigned int u32;
extern volatile u32 arm_out[24];
extern u32 arm_directed(void);
int main(void)
{
    u32 i;
    (void)arm_directed();
    for (i = 0; i < 24; i++)
        printf("%08x\n", arm_out[i]);
    return 0;
}
