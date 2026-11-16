#include "caitsidhe.h"
#include "demo_platform.h"

int main(void)
{
    caitsidhe_t device;
    caitsidhe_result_t result;
    uint32_t i;
    demo_require(caitsidhe_init_mmio(&device, DEMO_CAITSIDHE_BASE) == CAITSIDHE_OK, 101);
    for (i = 0; i < 64; ++i) demo_write(DEMO_PUBLIC_INPUT + 4*i, UINT32_C(0x12340000) + i);

    demo_require(caitsidhe_copy(&device, DEMO_PUBLIC_SOURCE, DEMO_PUBLIC_DEST, 256, 11) == CAITSIDHE_OK, 102);
    demo_require(caitsidhe_wait(&device, 20000, &result) == CAITSIDHE_OK, 103);
    demo_require(result.hardware_error == CAITSIDHE_HW_OK && result.cookie == 11, 104);
    demo_require(caitsidhe_ack(&device) == CAITSIDHE_OK, 105);

    for (i = 0; i < 64; ++i)
        demo_require(demo_read(DEMO_PUBLIC_OUTPUT + 4*i) == UINT32_C(0x12340000) + i, 106);
    demo_puts("PASS public_copy: 256 bytes copied and checked by CPU\n");
    return 0;
}
