#include "caitsidhe.h"
#include "demo_platform.h"

static void expect_policy(caitsidhe_t *device, uint32_t a, uint32_t b,
                          uint32_t destination, uint32_t opcode, uint32_t cookie)
{
    caitsidhe_result_t result;
    const caitsidhe_command_t command = {opcode, a, b, destination, 16, cookie};
    demo_require(caitsidhe_execute(device, &command, 20000, &result) == CAITSIDHE_OK, 301);
    demo_require(result.hardware_error == CAITSIDHE_HW_POLICY && result.cookie == cookie, 302);
}

int main(void)
{
    caitsidhe_t device;
    uint32_t i;
    demo_require(caitsidhe_init_mmio(&device, DEMO_CAITSIDHE_BASE) == CAITSIDHE_OK, 303);
    demo_puts("policy_denials: private -> public\n");
    expect_policy(&device, DEMO_PRIVATE_SOURCE, 0, DEMO_PUBLIC_DEST, CAITSIDHE_COPY, 31);
    demo_puts("policy_denials: private -> public label in private RAM\n");
    expect_policy(&device, DEMO_PRIVATE_SOURCE, 0, DEMO_PUBLIC_IN_PRIVATE, CAITSIDHE_COPY, 32);
    demo_puts("policy_denials: isolated operand -> private\n");
    expect_policy(&device, DEMO_PUBLIC_SOURCE, DEMO_ISOLATED_SOURCE, DEMO_PRIVATE_DEST, CAITSIDHE_XOR, 33);
    for (i=0; i<64; ++i)
        demo_require(demo_read(DEMO_PUBLIC_OUTPUT + 4*i) == UINT32_C(0xbad0bad0), 304);
    demo_puts("PASS policy_denials: three forbidden flows rejected\n");
    return 0;
}
