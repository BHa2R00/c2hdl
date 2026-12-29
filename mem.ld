/* ============================================================================
 * mem.ld - linker script for c2hdl (rv32e)
 *
 * One flat SRAM segment.  Generated HDL binds to these addresses directly, so a
 * single base keeps the testbench / RAM window arithmetic trivial.
 *
 *   0x0000_0000  .text            instructions; the FSM decodes them, so they
 *                                 are never fetched from this RAM
 *   0x0000_1000  .rodata/.data    constants and initialised data
 *   0x0000_1000+ .bss             zero-initialised scratch and stack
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

  . = 0x00001000;
  .rodata : { *(.rodata) *(.rodata.*) }
  .data : { *(.data) }
}
PROVIDE(stdout = 0x3000);
PROVIDE(stdin = 0x3004);
