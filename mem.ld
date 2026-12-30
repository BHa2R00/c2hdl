/* ============================================================================
 * mem.ld - linker script for c2hdl (rv32e)
 *
 * One flat SRAM segment.  Generated HDL binds to these addresses directly, so a
 * single base keeps the testbench / RAM window arithmetic trivial.
 *
 *   0x0000_0000       .text         instructions; the FSM decodes them, so they
 *                                    are never fetched from this RAM
 *   ALIGN(0x1000)     .rodata/.data constants and initialised data
 *   data base + ...   .bss          zero-initialised scratch and stack
 *
 * The data window starts at 0x1000 for small programs and moves to the next
 * 4 KiB boundary when unrolling/inlining makes .text cross that boundary.
 * __c2hdl_mem_base exports the resulting address to the memh/TB build flow.
 *
 * Write endurance is an IVF-PQ concern only, and it is not a linker concern.
 * pqivf.c keeps its learn-mode products (PQ codebook, IVF centroids, inverted
 * posting table, vector store) alongside the inference workspace (ADC LUT,
 * candidate buffer, residuals) in this one segment.  Those tables are written
 * once during learning and read-only at inference, so on real hardware they
 * belong in non-volatile memory (MRAM / FeRAM) while the workspace stays in SRAM.
 *
 * The split is expressed in pqivf.c, not here: its tables are addressed by
 * offset from a single mem_base via PQI_MEM_CENT_BASE .. PQI_MEM_LUT_BASE, and
 * those offsets carry into the generated HDL as plain address constants.  The
 * source declares no section attributes, so separate linker sections would
 * collect nothing.
 * ==========================================================================*/
SECTIONS
{
  . = 0x00000000;
  .text : { *(.text) *(.text.*) }

  /* NOTE and build-id metadata must not land in the data window.  Some
   * binutils distributions emit --build-id by default, which produces an
   * orphan .note.gnu.build-id section that would otherwise be placed at the
   * aligned data base and push .data past __c2hdl_mem_base. */
  .note : { *(.note) *(.note.*) }
  /DISCARD/ : { *(.comment) *(.pdr) *(.eh_frame*) }

  . = ALIGN(0x1000);
  __c2hdl_mem_base = .;
  .rodata : { *(.rodata) *(.rodata.*) *(.srodata) *(.srodata.*) }
  .data : { *(.data) *(.data.*) *(.sdata) *(.sdata.*) }
  .bss (NOLOAD) : {
    *(.bss) *(.bss.*) *(.sbss) *(.sbss.*) *(COMMON)
  }
  . = ALIGN(8);
  __c2hdl_mem_end = .;
}
PROVIDE(stdout = MAX(0x3000, __c2hdl_mem_end));
PROVIDE(stdin = MAX(0x3000, __c2hdl_mem_end) + 4);
