/* Freestanding block routines for the example drivers.
 *
 * GCC turns `char a[] = "abcd";` into a call to memcpy at -Os; the device
 * image is linked with -nostdlib, so the call has nothing to resolve against
 * and the link fails.  The routines below are deliberately naive: the drivers
 * copy a few dozen bytes, so a byte-at-a-time loop is plenty and keeps the
 * generated HDL small and easy to inspect.
 *
 * Guarded by HW_HOST_MAIN so the host golden build keeps using the host libc
 * instead of linking a second copy of these symbols. */
#include <stddef.h>

#ifndef HW_HOST_MAIN

void *memcpy(void *dst, const void *src, size_t n)
{
    unsigned char *d = (unsigned char *)dst;
    const unsigned char *s = (const unsigned char *)src;
    size_t i;
    for (i = 0; i < n; i++)
        d[i] = s[i];
    return dst;
}

void *memmove(void *dst, const void *src, size_t n)
{
    unsigned char tmp[1024];
    if (dst < (void *)src || (unsigned char *)dst + n <= (unsigned char *)src)
        return memcpy(dst, src, n);
    /* Overlapping with dst ahead of src: copy back to front. */
    if (n <= sizeof(tmp)) {
        size_t i;
        for (i = n; i-- > 0;)
            tmp[i] = ((const unsigned char *)src)[i];
        for (i = 0; i < n; i++)
            ((unsigned char *)dst)[i] = tmp[i];
    } else {
        size_t i;
        for (i = 0; i < n; i++)
            ((unsigned char *)dst)[n - 1 - i] = ((const unsigned char *)src)[n - 1 - i];
    }
    return dst;
}

void *memset(void *dst, int c, size_t n)
{
    unsigned char *d = (unsigned char *)dst;
    size_t i;
    for (i = 0; i < n; i++)
        d[i] = (unsigned char)c;
    return dst;
}

#endif /* !HW_HOST_MAIN */
