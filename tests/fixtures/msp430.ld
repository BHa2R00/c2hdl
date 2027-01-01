/* Fixture layout: instructions at address 0.  The RAM window lives at
 * __c2hdl_mem_base (0x1000 by default) and is not part of this image. */
SECTIONS
{
  . = 0x0;
  .text : { *(.text) *(.text.*) }
  /DISCARD/ : { *(.note*) *(.comment) *(.data*) *(.bss*) *(.rodata*) }
}
