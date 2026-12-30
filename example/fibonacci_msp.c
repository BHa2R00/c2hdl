/* Directed MSP430 fibonacci benchmark.
 *
 * MSP430 int is 16 bits, so the counter uses explicit 16-bit types rather than
 * the 32-bit int the RISC-V example assumes.  k is signed: the loop condition
 * is "--t->k >= 0", which an unsigned k would make permanently true. */
typedef struct {
  volatile unsigned short a, b, c;
  volatile short k;
} counter_t;

static counter_t counter = {0, 1, 0, 16};

void fibonacci_step(counter_t *t)
{
  t->c = t->a + t->b;
  t->a = t->b;
  t->b = t->c;
}

void fibonacci(counter_t *t)
{
  while (--t->k >= 0) fibonacci_step(t);
}

unsigned short entry(void)
{
  fibonacci(&counter);
  return counter.a;
}
