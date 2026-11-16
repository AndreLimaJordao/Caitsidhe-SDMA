/* A short program to edit in front of the audience. Try changing VALUE,
 * SOURCE or DESTINATION, then re-run scripts/demo.ps1 -Source this-file.c.
 */
#include "caitsidhe.h"
#include "demo_platform.h"

#define VALUE UINT32_C(0xcafebabe)
#define SOURCE DEMO_PUBLIC_SOURCE
#define DESTINATION DEMO_PUBLIC_DEST

int main(void)
{
    caitsidhe_t device;
    caitsidhe_result_t result;
    demo_require(caitsidhe_init_mmio(&device, DEMO_CAITSIDHE_BASE) == CAITSIDHE_OK, 701);
    demo_write(DEMO_PUBLIC_INPUT, VALUE);
    demo_checkpoint(1);

    demo_require(caitsidhe_copy(&device, SOURCE, DESTINATION, 4, 42) == CAITSIDHE_OK, 702);
    demo_require(caitsidhe_wait(&device, 20000, &result) == CAITSIDHE_OK, 703);
    demo_puts("[CORE] COPY hardware_error=0x"); demo_puthex(result.hardware_error); demo_puts("\n");
    demo_require(caitsidhe_ack(&device) == CAITSIDHE_OK, 704);
    demo_checkpoint(2);
    return 0;
}
