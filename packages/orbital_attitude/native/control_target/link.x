ENTRY(reset)
MEMORY {
  ROM : ORIGIN = 0, LENGTH = 1M
  RAM : ORIGIN = 0x20000000, LENGTH = 64K
}
SECTIONS {
  .vectors : { LONG(ORIGIN(RAM) + LENGTH(RAM)) LONG(reset) } > ROM
  .text : { *(.text .text.*) } > ROM
  .rodata : { *(.rodata .rodata.*) } > ROM
  .data : { *(.data .data.*) } > RAM
  .bss : { *(.bss .bss.* COMMON) } > RAM
  ASSERT(SIZEOF(.data) + SIZEOF(.bss) == 0, "runtime requires stack-only RAM")
  .stack_sizes 0 (INFO) : { KEEP(*(.stack_sizes)) }
  /DISCARD/ : { *(.ARM.exidx*) *(.ARM.extab*) }
}
