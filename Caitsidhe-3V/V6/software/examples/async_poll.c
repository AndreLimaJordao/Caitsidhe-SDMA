#include "caitsidhe.h"
#include "demo_platform.h"

static volatile uint32_t foreground_work;

int main(void)
{
    caitsidhe_t device;
    caitsidhe_result_t result;
    uint32_t attempts, observed_irq = 0, observed_busy = 0, status;
    int rc = CAITSIDHE_EAGAIN;
    demo_require(caitsidhe_init_mmio(&device, DEMO_CAITSIDHE_BASE) == CAITSIDHE_OK, 401);
    demo_require(caitsidhe_copy(&device, DEMO_PUBLIC_SOURCE, DEMO_PUBLIC_DEST, 256, 44) == CAITSIDHE_OK, 402);
    for (attempts=0; attempts<20000 && rc==CAITSIDHE_EAGAIN; ++attempts) {
        demo_require(caitsidhe_get_status(&device, &status) == CAITSIDHE_OK, 408);
        observed_busy |= status & CAITSIDHE_STATUS_BUSY;
        foreground_work++;
        observed_irq |= demo_read(DEMO_SIM_BASE + 16);
        rc = caitsidhe_poll(&device, &result);
    }
    demo_require(rc == CAITSIDHE_OK && result.hardware_error == CAITSIDHE_HW_OK && result.cookie == 44, 403);
    observed_irq |= demo_read(DEMO_SIM_BASE + 16);
    demo_require(observed_irq != 0 && observed_busy != 0 && foreground_work != 0, 404);
    demo_require(caitsidhe_copy(&device, DEMO_PUBLIC_SOURCE, DEMO_PUBLIC_DEST, 4, 45) == CAITSIDHE_EPENDING, 405);
    demo_require(caitsidhe_ack(&device) == CAITSIDHE_OK, 406);
    demo_require(demo_read(DEMO_SIM_BASE + 16) == 0, 407);
    demo_puts("PASS async_poll: foreground work, IRQ level, result and explicit ACK\n");
    return 0;
}
