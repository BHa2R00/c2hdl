/* Directed MSP430 fibonacci benchmark.
 *
 * MSP430 has no argument register in the AAPCS sense, so the counter address is
 * taken from a fixed global instead of a register the testbench would have to
 * seed.  The struct uses explicit 16-bit types because MSP430 int is 16 bits,
 * unlike the 32-bit int the RISC-V example assumes. */
typedef struct { volatile unsigned short a, b, c, k; } counter_t;

static counter_t counter = {0, 1, 0, 16};

void fibonacci_step(counter_t *t)
{
  t->c = t->a + t->b;
  t->a = t->b;
  t->b = t->c;
}

void fibonacci(counter_t *t)
{
  while(--t->k >= 0) fibonacci_step(t);
}

unsigned short entry(void)
{
  fibonacci(&counter);
  return counter.a;
}
