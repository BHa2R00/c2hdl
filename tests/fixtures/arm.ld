/* Fixture layout: instructions at address 0, little-endian A32. */
SECTIONS
{
  . = 0x0;
  .text : { *(.text) *(.text.*) }
  /DISCARD/ : { *(.note*) *(.comment) *(.data*) *(.bss*) *(.rodata*) }
}
