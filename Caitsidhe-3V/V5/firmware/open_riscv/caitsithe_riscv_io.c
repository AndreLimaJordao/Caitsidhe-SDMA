#include "caitsithe_riscv_io.h"
#include <stddef.h>

#ifndef __riscv
#error "This adapter is for a bare-metal RISC-V target"
#endif

static void fence_io(void)
{
    __asm__ volatile ("fence iorw, iorw" ::: "memory");
}

static int read32(void *context, uintptr_t address, uint32_t *value)
{
    (void)context;
    fence_io();
    *value = *(volatile uint32_t *)address;
    fence_io();
    return 0;
}

static int write32(void *context, uintptr_t address, uint32_t value)
{
    (void)context;
    fence_io();
    *(volatile uint32_t *)address = value;
    fence_io();
    return 0;
}

caitsithe_rc_t caitsithe_riscv_init(caitsithe_device_t *device, uintptr_t base)
{
    return caitsithe_init(device, base, NULL, read32, write32);
}
