#include "demo_platform.h"

void demo_puts(const char *text)
{
    while (*text != '\0') demo_write(DEMO_SIM_BASE, (uint32_t)(unsigned char)*text++);
}

void demo_puthex(uint32_t value)
{
    static const char digits[] = "0123456789abcdef";
    unsigned shift;
    for (shift = 32; shift != 0; shift -= 4)
        demo_write(DEMO_SIM_BASE, (uint32_t)digits[(value >> (shift - 4)) & 15u]);
}

void demo_checkpoint(uint32_t tag)
{
    demo_write(DEMO_SIM_BASE + 24, tag);
}

void demo_exit(uint32_t code)
{
    demo_write(DEMO_SIM_BASE + 4, code);
    for (;;) __asm__ volatile ("nop");
}

void demo_require(int condition, uint32_t code)
{
    if (!condition) {
        demo_puts("FAIL: firmware check\n");
        demo_exit(code);
    }
}
