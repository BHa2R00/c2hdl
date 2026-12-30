/* Directed ARMv4T/A32 fibonacci benchmark.
 *
 * AAPCS passes the first argument in r0, so the testbench can seed it directly.
 * The struct uses explicit 32-bit types to match ARM's 32-bit int. */
typedef struct { volatile int a, b, c, k; } counter_t;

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

int entry(void)
{
  fibonacci(&counter);
  return counter.a;
}
