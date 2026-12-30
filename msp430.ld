/* ============================================================================
 * msp430.ld - linker script for c2hdl (msp430)
 *
 * MSP430 addresses bytes over a 16-bit data path, so this layout does not
 * assume 4-byte words the way the RISC-V script does.
 *
 *   0x00000200        .text       instructions; the FSM decodes them and never
 *                                 fetches them from this RAM
 *   ALIGN(0x1000)     .rodata/.data  constants and initialised data
 *   data base + ...   .bss        zero-initialised scratch and stack
 *
 * __c2hdl_mem_base exports the data window start to the memh/testbench build
 * flow, exactly like mem.ld does for RISC-V.
 * ==========================================================================*/
SECTIONS
{
  . = 0x00000200;
  .text : { *(.text) *(.text.*) }

  /* Build-id metadata must not land in the data window; some binutils
   * distributions emit --build-id by default, producing an orphan note section
   * that would otherwise be placed at the aligned data base. */
  .note : { *(.note) *(.note.*) }
  /DISCARD/ : { *(.comment) *(.pdr) *(.eh_frame*) }

  . = ALIGN(0x1000);
  __c2hdl_mem_base = .;
  .rodata : { *(.rodata) *(.rodata.*) }
  .data : { *(.data) *(.data.*) }
  .bss (NOLOAD) : {
    *(.bss) *(.bss.*) *(COMMON)
  }
  . = ALIGN(2);
  __c2hdl_mem_end = .;
}
PROVIDE(stdout = MAX(0x3000, __c2hdl_mem_end));
PROVIDE(stdin = MAX(0x3000, __c2hdl_mem_end) + 4);
