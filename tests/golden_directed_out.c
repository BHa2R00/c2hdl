/* Host reference for example/directed.c: prints the directed_out array after
 * directed() runs, one hexadecimal value per line.  The same source file is
 * compiled for the host here and for each c2hdl target in test-arch.sh. */
#include <stdio.h>
#include <stdint.h>
#include <inttypes.h>
extern volatile uint32_t directed_out[32];
extern uint32_t directed(void);
int main(void)
{
    int i;
    (void)directed();
    for (i = 0; i < 29; i++)
        printf("%08" PRIx32 "\n", directed_out[i]);
    return 0;
}
