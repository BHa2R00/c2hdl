/* ============================================================================
 * arm.ld - linker script for c2hdl (arm / armv4t-a32)
 *
 * Fixed 32-bit A32 instructions, little-endian, 32-bit data path.
 *
 *   0x0000_0000  .text            instructions; the FSM decodes them
 *   0x0000_1000  .rodata/.data    constants and initialised data
 *   0x0000_1000+ .bss             zero-initialised scratch and stack
 * ==========================================================================*/
SECTIONS
{
  . = 0x00000000;
  .text : { *(.text) *(.text.*) }

  . = 0x00001000;
  .rodata : { *(.rodata) *(.rodata.*) }
  .data : { *(.data) }
  .bss : { *(.bss) *(COMMON) }
}
PROVIDE(stdout = 0x3000);
PROVIDE(stdin = 0x3004);
