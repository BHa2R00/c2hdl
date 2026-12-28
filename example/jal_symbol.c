/* Minimal reproduction of the jal-to-named-symbol defect. */
__attribute__((noinline)) int helper(int x);
__attribute__((noinline)) int mul_runtime(int a, int b);

int target_fn(int a)
{
    return helper(mul_runtime(a, 3)) + a;
}

__attribute__((noinline)) int helper(int x) { return x + 1; }
__attribute__((noinline)) int mul_runtime(int a, int b)
{
    int r = 0; unsigned int u = (unsigned)b, v = (unsigned)a;
    while (u) { if (u & 1u) r += (int)v; v <<= 1; u >>= 1; }
    return r;
}
