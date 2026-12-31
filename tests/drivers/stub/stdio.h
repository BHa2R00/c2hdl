/* Empty stdio for the example drivers: the examples only use printf/scanf
 * inside #ifdef SIM, and the drivers do their own output.  Keeping the printf
 * implementation out of the image keeps each regression image small and makes
 * the instruction/cycle counts reflect the algorithm, not the formatter. */
#ifndef DRIVER_STDIO_H
#define DRIVER_STDIO_H
#endif
