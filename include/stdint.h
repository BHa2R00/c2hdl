/* Portable fixed-width integer types.
 *
 * Deriving the typedefs from the compiler's predefined __INTn_TYPE__ macros
 * keeps one header correct for every c2hdl target: on ARM and MSP430 `int` is
 * 16 bits, so `typedef int int32_t` would silently be a 16-bit type there and
 * portable C using uint32_t would miscompile.  The same source therefore
 * compiles identically for rv32, arm and msp430. */
#ifndef C2HDL_STDINT_H
#define C2HDL_STDINT_H

typedef __INT8_TYPE__ int8_t;
typedef __UINT8_TYPE__ uint8_t;
typedef __INT16_TYPE__ int16_t;
typedef __UINT16_TYPE__ uint16_t;
typedef __INT32_TYPE__ int32_t;
typedef __UINT32_TYPE__ uint32_t;
typedef __INT64_TYPE__ int64_t;
typedef __UINT64_TYPE__ uint64_t;

typedef __INTPTR_TYPE__ intptr_t;
typedef __UINTPTR_TYPE__ uintptr_t;

#endif
