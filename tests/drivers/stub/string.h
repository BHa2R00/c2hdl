/* Empty string.h for the example drivers: the examples declare what they use
 * themselves (pqivf defines size_t before including this), and the block
 * routines live in support_hwstring.c.  Keeping this header empty avoids a
 * second copy of memcpy/memset in every image. */
#ifndef DRIVER_STRING_H
#define DRIVER_STRING_H
#endif
