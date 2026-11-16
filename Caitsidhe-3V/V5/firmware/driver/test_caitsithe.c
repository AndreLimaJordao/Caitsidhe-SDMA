#include "caitsithe.h"
#include <assert.h>
#include <stdio.h>
#include <string.h>

typedef struct {
    uintptr_t base;
    uint32_t offsets[5], values[5];
    unsigned writes, polls, length_reads, accesses, fail_at;
    unsigned complete_after;
    uint32_t terminal_status;
} mock_t;

static int mock_write(void *context, uintptr_t address, uint32_t value)
{
    mock_t *m = context;
    if (++m->accesses == m->fail_at) return -1;
    assert(m->writes < 5);
    assert(address >= m->base && address < m->base + 0x100u);
    m->offsets[m->writes] = (uint32_t)(address - m->base);
    m->values[m->writes++] = value;
    return 0;
}

static int mock_read(void *context, uintptr_t address, uint32_t *value)
{
    mock_t *m = context;
    if (++m->accesses == m->fail_at) return -1;
    assert(m->writes == 5);
    assert(m->offsets[4] == CAITSITHE_REG_DOORBELL && m->values[4] == 1);
    if (address == m->base + CAITSITHE_REG_STATUS) {
        ++m->polls;
        *value = m->polls >= m->complete_after ? m->terminal_status : 0;
    } else {
        assert(address == m->base + CAITSITHE_REG_LENGTH);
        assert(m->polls >= m->complete_after);
        assert(m->terminal_status == CAITSITHE_STATUS_DONE);
        ++m->length_reads;
        *value = 8;
    }
    return 0;
}

static void setup(caitsithe_device_t *device, mock_t *m)
{
    memset(m, 0, sizeof(*m));
    m->base = 0x41000000u;
    m->complete_after = 3;
    m->terminal_status = CAITSITHE_STATUS_DONE;
    assert(caitsithe_init(device, m->base, m, mock_read, mock_write) == CAITSITHE_OK);
    assert(m->accesses == 0); /* Initialization must not trigger hardware. */
}

int main(void)
{
    caitsithe_device_t device;
    caitsithe_result_t result;
    mock_t m;
    setup(&device, &m);
    assert(caitsithe_export(&device, UINT64_C(0x1234567800001024), 0x3000, 10, &result) == CAITSITHE_OK);
    assert(result.status == 1 && result.length == 8 && result.status_reads == 3);
    assert(m.writes == 5 && m.length_reads == 1);
    assert(m.offsets[0] == 0 && m.values[0] == 0x1024);
    assert(m.offsets[1] == 4 && m.values[1] == 0x12345678);
    assert(m.offsets[2] == 8 && m.values[2] == 2);
    assert(m.offsets[3] == 12 && m.values[3] == 0x3000);
    puts("PASS DRIVER: 64-bit ID, relocated base, ordered command and completed result");

    /* Terminal status combinations must fail closed and never read length. */
    const uint32_t flags[] = {2, 4, 3, 5, 7};
    for (unsigned i = 0; i < sizeof(flags)/sizeof(flags[0]); ++i) {
        setup(&device, &m);
        m.terminal_status = flags[i];
        caitsithe_rc_t expected = (flags[i] & 2) ? CAITSITHE_ERROR : CAITSITHE_REJECTED;
        assert(caitsithe_export(&device, 0x1024, 0x3000, 10, &result) == expected);
        assert(result.status == flags[i] && result.length == 0 && m.length_reads == 0);
    }
    puts("PASS DRIVER: rejection/error precedence and no result read on failure");

    setup(&device, &m);
    result.length = 999;
    assert(caitsithe_export(&device, 0x1024, 0x3000, 2, &result) == CAITSITHE_TIMEOUT);
    assert(m.polls == 2 && result.status_reads == 2);
    assert(result.length == 0 && m.length_reads == 0);
    setup(&device, &m);
    assert(caitsithe_export(&device, 0x1024, 0x3000, 3, &result) == CAITSITHE_OK);
    puts("PASS DRIVER: exact polling budget, success at budget boundary, no stale length");

    /* Five writes, three status reads, one length read in the successful job.
     * Inject a platform failure at every one of these accesses. */
    for (unsigned access = 1; access <= 9; ++access) {
        setup(&device, &m);
        m.fail_at = access;
        assert(caitsithe_export(&device, 0x1024, 0x3000, 10, &result) == CAITSITHE_IO_ERROR);
        assert(m.accesses == access && result.length == 0);
    }
    puts("PASS DRIVER: platform I/O failures stop processing at every access stage");

    setup(&device, &m);
    assert(caitsithe_export(&device, 0x1024, 0x3000, 0, &result) == CAITSITHE_INVALID_ARGUMENT);
    assert(caitsithe_export(&device, 0x1024, 0x3000, 10, NULL) == CAITSITHE_INVALID_ARGUMENT);
    assert(caitsithe_export(NULL, 0x1024, 0x3000, 10, &result) == CAITSITHE_INVALID_ARGUMENT);
    assert(m.accesses == 0);
    assert(caitsithe_init(&device, m.base + 4, &m, mock_read, mock_write) == CAITSITHE_INVALID_ARGUMENT);
    assert(caitsithe_export(&device, 0x1024, 0x3000, 10, &result) == CAITSITHE_INVALID_ARGUMENT);
    assert(caitsithe_init(&device, m.base, &m, NULL, mock_write) == CAITSITHE_INVALID_ARGUMENT);
    assert(caitsithe_init(NULL, m.base, &m, mock_read, mock_write) == CAITSITHE_INVALID_ARGUMENT);
    assert(m.accesses == 0);
    puts("PASS DRIVER: invalid arguments cause no MMIO access");
    puts("PASS DRIVER: all host contract tests completed");
    return 0;
}
