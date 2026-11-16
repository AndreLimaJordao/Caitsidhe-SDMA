OUTPUT_ARCH(riscv)
ENTRY(_start)
MEMORY { BOOT (rwx) : ORIGIN = 0x00000000, LENGTH = 64K }
SECTIONS {
    .text : { KEEP(*(.text.start)) *(.text .text.*) } > BOOT
    .rodata : { *(.rodata .rodata.*) } > BOOT
    .data : {
        . = ALIGN(4);
        __global_pointer$ = . + 0x800;
        *(.sdata .sdata.* .data .data.*)
    } > BOOT
    .bss (NOLOAD) : {
        . = ALIGN(4); __bss_start = .;
        *(.sbss .sbss.* .bss .bss.* COMMON)
        . = ALIGN(4); __bss_end = .;
    } > BOOT
    __stack_top = ORIGIN(BOOT) + LENGTH(BOOT);
    ASSERT(__bss_end <= __stack_top - 4096, "firmware leaves less than 4KiB for stack")
    /DISCARD/ : { *(.comment) *(.eh_frame*) }
}
