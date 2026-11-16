#include "caitsithe_riscv_io.h"

enum { MAIL_FINISH=0, MAIL_STAGE=1, MAIL_STATUS=2, MAIL_LENGTH=3, MAIL_RC=4 };
static volatile uint32_t *const mailbox = (volatile uint32_t *)0x50000000u;
volatile uint32_t initialized_probe = 0x13579bdfu;
volatile uint32_t bss_probe[4];

static _Noreturn void finish(uint32_t code)
{
    __asm__ volatile ("fence iorw, iorw" ::: "memory");
    mailbox[MAIL_FINISH] = code;
    for (;;) { __asm__ volatile ("" ::: "memory"); }
}

/* Real stack traffic and byte/halfword stores, exercising RAM strobes. */
__attribute__((noinline)) static int check_memory(void)
{
    volatile uint8_t bytes[8];
    volatile uint16_t halves[4];
    if (initialized_probe != 0x13579bdfu) return 0;
    for (unsigned i=0; i<4; ++i) if (bss_probe[i] != 0) return 0;
    for (unsigned i=0; i<8; ++i) bytes[i]=(uint8_t)(0x30u+i);
    for (unsigned i=0; i<4; ++i) halves[i]=(uint16_t)(0x1200u+i);
    for (unsigned i=0; i<8; ++i) if(bytes[i] != 0x30u+i) return 0;
    for (unsigned i=0; i<4; ++i) if(halves[i] != 0x1200u+i) return 0;
    return 1;
}

int main(void)
{
    mailbox[MAIL_STAGE]=1;
    if (!check_memory()) finish(0xdead0010u);
    mailbox[MAIL_STAGE]=2;

#if defined(DEMO_BUS_FAULT)
    /* The private object's numeric address is deliberately unmapped here. */
    uint32_t forbidden = *(volatile uint32_t *)0x1000u;
    mailbox[MAIL_STATUS]=forbidden;
    finish(0xdead0020u); /* Must never be reached. */
#else
    caitsithe_device_t device;
    caitsithe_result_t result;
    caitsithe_rc_t rc;
    rc=caitsithe_riscv_init(&device,(uintptr_t)0x40000000u);
    if(rc!=CAITSITHE_OK)finish(0xdead0030u);

    /* First prove that a real CPU command for an unknown object is denied. */
    rc=caitsithe_export(&device,UINT64_C(0xdead),0x3000u,10000u,&result);
    mailbox[MAIL_RC]=(uint32_t)rc;
    mailbox[MAIL_STATUS]=result.status;
    mailbox[MAIL_LENGTH]=result.length;
    if(rc!=CAITSITHE_REJECTED || result.status!=4 || result.length!=0)
        finish(0xdead0040u);
    mailbox[MAIL_STAGE]=3;

    rc=caitsithe_export(&device,UINT64_C(0x1024),0x3000u,10000u,&result);
    mailbox[MAIL_RC]=(uint32_t)rc;
    mailbox[MAIL_STATUS]=result.status;
    mailbox[MAIL_LENGTH]=result.length;
    if(rc!=CAITSITHE_OK || result.status!=1 || result.length!=8)
        finish(0xdead0050u);
    mailbox[MAIL_STAGE]=4;
    finish(0xc0deca17u);
#endif
}
