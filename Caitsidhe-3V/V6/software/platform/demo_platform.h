#ifndef CAITSIDHE_DEMO_PLATFORM_H
#define CAITSIDHE_DEMO_PLATFORM_H

#include <stdint.h>

/* Demo SoC layout. These addresses and handles are NOT part of the portable API. */
#define DEMO_CAITSIDHE_BASE UINT32_C(0x20000000)
#define DEMO_SIM_BASE UINT32_C(0x20000100)
#define DEMO_PUBLIC_INPUT UINT32_C(0x40000000)
#define DEMO_PUBLIC_OUTPUT UINT32_C(0x40000100)
#define DEMO_PRIVATE_INPUT UINT32_C(0x40010000)
#define DEMO_PUBLIC_SOURCE UINT32_C(0x00010000)
#define DEMO_PRIVATE_SOURCE UINT32_C(0x00010001)
#define DEMO_ISOLATED_SOURCE UINT32_C(0x00010002)
#define DEMO_PUBLIC_DEST UINT32_C(0x00010003)
#define DEMO_PRIVATE_DEST UINT32_C(0x00010004)
#define DEMO_ISOLATED_DEST UINT32_C(0x00010005)
#define DEMO_PUBLIC_IN_PRIVATE UINT32_C(0x00010006)

static inline uint32_t demo_read(uint32_t address)
{
    return *(volatile uint32_t *)(uintptr_t)address;
}

static inline void demo_write(uint32_t address, uint32_t value)
{
    *(volatile uint32_t *)(uintptr_t)address = value;
}

void demo_puts(const char *text);
void demo_puthex(uint32_t value);
/* Simulation-only marker. The trusted observer dumps memory; no data returns to CPU. */
void demo_checkpoint(uint32_t tag);
void demo_require(int condition, uint32_t code);
void demo_exit(uint32_t code) __attribute__((noreturn));

#endif
