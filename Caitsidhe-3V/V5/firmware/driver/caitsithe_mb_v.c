#include "caitsithe_mb_v.h"
#include <stddef.h>
#include "xil_io.h"

#if !defined(__riscv)
#error "Compile this adapter for MicroBlaze V (RISC-V), not classic MicroBlaze or the host."
#endif

static void io_fence(void)
{
    __asm__ volatile ("fence iorw, iorw" ::: "memory");
}

static int mb_read32(void *context, uintptr_t address, uint32_t *value)
{
    (void)context;
    io_fence();
    *value = Xil_In32((UINTPTR)address);
    io_fence();
    /* A bus exception must be handled by the platform. Xil_In32 does not
     * return an AXI RRESP and this adapter cannot convert traps to an enum. */
    return 0;
}

static int mb_write32(void *context, uintptr_t address, uint32_t value)
{
    (void)context;
    io_fence();
    Xil_Out32((UINTPTR)address, value);
    io_fence();
    return 0;
}

caitsithe_rc_t caitsithe_mb_v_init(caitsithe_device_t *device, uintptr_t base)
{
    return caitsithe_init(device, base, NULL, mb_read32, mb_write32);
}
