/* ============================================================================
 * arm.ld - linker script for c2hdl (arm / armv4t-a32)
 *
 * Fixed 32-bit A32 instructions, little-endian, 32-bit data path.
 *
 *   0x0000_0000       .text         instructions; the FSM decodes them, so they
 *                                   are never fetched from this RAM
 *   ALIGN(0x1000)     .rodata/.data constants and initialised data
 *   data base + ...   .bss          zero-initialised scratch and stack
 *
 * __c2hdl_mem_base exports the data window start to the memh/testbench build
 * flow, exactly like mem.ld does for RISC-V.
 * ==========================================================================*/
SECTIONS
{
  . = 0x00000000;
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
  . = ALIGN(4);
  __c2hdl_mem_end = .;
}
PROVIDE(stdout = MAX(0x3000, __c2hdl_mem_end));
PROVIDE(stdin = MAX(0x3000, __c2hdl_mem_end) + 4);
