#include "caitsidhe.h"
#include "demo_platform.h"

int main(void)
{
    caitsidhe_t device;
    caitsidhe_result_t result;
    const caitsidhe_command_t command = {
        CAITSIDHE_XOR, DEMO_PRIVATE_SOURCE, DEMO_PUBLIC_SOURCE,
        DEMO_PRIVATE_DEST, 256, 22
    };
    demo_require(caitsidhe_init_mmio(&device, DEMO_CAITSIDHE_BASE) == CAITSIDHE_OK, 201);
    demo_require(caitsidhe_execute(&device, &command, 20000, &result) == CAITSIDHE_OK, 202);
    demo_puts("private_xor result: error="); demo_puthex(result.hardware_error);
    demo_puts(" cookie="); demo_puthex(result.cookie); demo_puts("\n");
    demo_require(result.hardware_error == CAITSIDHE_HW_OK && result.cookie == 22, 203);
    /* The CPU does NOT read the private output. The trusted testbench checks the payload. */
    demo_puts("PASS private_xor: private result committed without CPU payload access\n");
    return 0;
}
