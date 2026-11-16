/* Edit these values live, save, and run ./scripts/demo.ps1 again.
 * All operations execute as RV32I instructions on the simulated PicoRV32.
 */
#include "caitsidhe.h"
#include "demo_platform.h"

#define WORDS 8u
#define INPUT_SEED UINT32_C(0x01020304)
_Static_assert(WORDS > 0 && WORDS <= 64, "WORDS must fit the 256-byte objects");

static void finish_job(caitsidhe_t *device, uint32_t expected_error)
{
    caitsidhe_result_t result;
    demo_require(caitsidhe_wait(device, 20000, &result) == CAITSIDHE_OK, 601);
    demo_puts("  hardware_error=0x"); demo_puthex(result.hardware_error);
    demo_puts(" cookie=0x"); demo_puthex(result.cookie); demo_puts("\n");
    demo_require(result.hardware_error == expected_error, 602);
    demo_require(caitsidhe_ack(device) == CAITSIDHE_OK, 603);
}

int main(void)
{
    caitsidhe_t device;
    uint32_t i;
    demo_require(caitsidhe_init_mmio(&device, DEMO_CAITSIDHE_BASE) == CAITSIDHE_OK, 604);

    demo_puts("\n[CORE] 1. Preparar dados PUBLIC na RAM publica\n");
    for (i=0; i<WORDS; ++i) demo_write(DEMO_PUBLIC_INPUT + 4*i, INPUT_SEED + 17*i);
    demo_checkpoint(1);

    demo_puts("[CORE] 2. COPY: PUBLIC -> PUBLIC\n");
    demo_require(caitsidhe_copy(&device, DEMO_PUBLIC_SOURCE, DEMO_PUBLIC_DEST, WORDS*4, 2) == CAITSIDHE_OK, 605);
    finish_job(&device, CAITSIDHE_HW_OK);
    for (i=0; i<WORDS; ++i)
        demo_require(demo_read(DEMO_PUBLIC_OUTPUT + 4*i) == INPUT_SEED + 17*i, 606);
    demo_checkpoint(2);

    demo_puts("[CORE] 3. XOR: PRIVATE com PUBLIC -> PRIVATE (em claro)\n");
    demo_require(caitsidhe_xor(&device, DEMO_PRIVATE_SOURCE, DEMO_PUBLIC_SOURCE,
                              DEMO_PRIVATE_DEST, WORDS*4, 3) == CAITSIDHE_OK, 607);
    finish_job(&device, CAITSIDHE_HW_OK);
    /* The result is inspected by the external observer, never by a CPU load. */
    demo_checkpoint(3);

    demo_puts("[CORE] 4. Tentativa de vazamento: PRIVATE -> PUBLIC\n");
    demo_require(caitsidhe_copy(&device, DEMO_PRIVATE_DEST, DEMO_PUBLIC_DEST, WORDS*4, 4) == CAITSIDHE_OK, 608);
    finish_job(&device, CAITSIDHE_HW_POLICY);
    for (i=0; i<WORDS; ++i)
        demo_require(demo_read(DEMO_PUBLIC_OUTPUT + 4*i) == INPUT_SEED + 17*i, 609);
    demo_checkpoint(4);

    demo_puts("[CORE] 5. Tentar load/store direto na RAM privada\n");
    demo_puts("  valor devolvido ao Core: 0x");
    demo_puthex(demo_read(DEMO_PRIVATE_INPUT)); demo_puts("\n");
    demo_write(DEMO_PRIVATE_INPUT, UINT32_C(0x11223344));
    demo_require(demo_read(DEMO_SIM_BASE + 8) == 1, 610);
    demo_require(demo_read(DEMO_SIM_BASE + 12) == 1, 611);
    demo_puts("  SLVERR: uma leitura e uma escrita bloqueadas\n");
    demo_checkpoint(5);
    demo_puts("[CORE] Demonstracao concluida\n");
    return 0;
}
