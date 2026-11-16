#include "demo_platform.h"

int main(void)
{
    uint32_t read_errors = demo_read(DEMO_SIM_BASE + 8);
    uint32_t write_errors = demo_read(DEMO_SIM_BASE + 12);
    /* PicoRV32 has no AXI response-code inputs: use the demo bus-fault monitor.
     * These accesses are intentionally forbidden; the firewall returns SLVERR.
     */
    demo_require(demo_read(DEMO_PRIVATE_INPUT) == 0, 501);
    demo_write(DEMO_PRIVATE_INPUT, UINT32_C(0x11223344));
    demo_require(demo_read(DEMO_SIM_BASE + 8) == read_errors + 1, 502);
    demo_require(demo_read(DEMO_SIM_BASE + 12) == write_errors + 1, 503);
    demo_puts("PASS firewall_probe: private load/store denied with SLVERR\n");
    return 0;
}
