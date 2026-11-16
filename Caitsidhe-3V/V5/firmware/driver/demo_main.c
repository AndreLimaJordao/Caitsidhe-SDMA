#include "caitsithe_mb_v.h"

/* Replace with the base assigned in Vivado, preferably the actual generated
 * symbol from your BSP's xparameters.h once the peripheral is packaged. */
#ifndef CAITSITHE_BASE_ADDR
#define CAITSITHE_BASE_ADDR ((uintptr_t)0x40000000u)
#endif

/* Watch these symbols in simulation/debug. No UART model is assumed. */
volatile uint32_t demo_finished;
volatile uint32_t demo_rc;
volatile uint32_t demo_status;
volatile uint32_t demo_length;
volatile uint32_t demo_pass;

int main(void)
{
    caitsithe_device_t device;
    caitsithe_result_t result = {0};
    caitsithe_rc_t rc = caitsithe_mb_v_init(&device, CAITSITHE_BASE_ADDR);
    if (rc == CAITSITHE_OK)
        rc = caitsithe_export(&device, UINT64_C(0x1024), 0x3000u, 100000u, &result);

    demo_rc = (uint32_t)rc;
    demo_status = result.status;
    demo_length = result.length;
    demo_pass = (rc == CAITSITHE_OK && result.length == 8u);
    demo_finished = 1;
    for (;;) { /* Keep results available to the simulation monitor. */ }
}
