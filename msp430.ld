/* ============================================================================
 * msp430.ld - linker script for c2hdl (msp430)
 *
 * MSP430 addresses bytes over a 16-bit data path, so unlike the RISC-V script
 * this layout does not assume 4-byte words.
 *
 *   0x0000_0200  .text            instructions; the FSM decodes them and never
 *                                 fetches them from this RAM
 *   0x0000_1000  .rodata/.data    constants and initialised data
 *   0x0000_1000+ .bss             zero-initialised scratch and stack
 * ==========================================================================*/
SECTIONS
{
  . = 0x00000200;
  .text : { *(.text) *(.text.*) }

  . = 0x00001000;
  .rodata : { *(.rodata) *(.rodata.*) }
  .data : { *(.data) }
  .bss : { *(.bss) *(COMMON) }
}
PROVIDE(stdout = 0x3000);
PROVIDE(stdin = 0x3004);
