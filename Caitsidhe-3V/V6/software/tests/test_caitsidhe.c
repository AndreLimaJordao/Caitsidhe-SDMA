#include "caitsidhe.h"
#include <assert.h>
#include <stdio.h>
#include <string.h>

typedef struct {
    uint32_t regs[10];
    unsigned polls, complete_after, hardware_error;
    unsigned writes, starts, acks, barriers, sequence, last_parameter, last_barrier;
    uint32_t active_cookie;
} mock_t;

static uint32_t read32(void *context, uint32_t offset)
{
    mock_t *m = context;
    assert(offset <= CAITSIDHE_REG_COOKIE && offset % 4 == 0);
    if (offset == CAITSIDHE_REG_STATUS && (m->regs[1] & CAITSIDHE_STATUS_BUSY) &&
        m->complete_after != 0 && ++m->polls >= m->complete_after) {
        m->regs[1] = CAITSIDHE_STATUS_DONE | (m->hardware_error << 8);
        m->regs[3] = m->active_cookie;
    }
    return m->regs[offset / 4];
}

static void write32(void *context, uint32_t offset, uint32_t value)
{
    mock_t *m = context;
    ++m->writes;
    ++m->sequence;
    if (offset == CAITSIDHE_REG_COMMAND && value == 1) {
        assert(m->regs[1] == 0);
        assert(m->last_barrier > m->last_parameter);
        m->regs[1] = CAITSIDHE_STATUS_BUSY;
        m->active_cookie = m->regs[9];
        m->polls = 0;
        ++m->starts;
    } else if (offset == CAITSIDHE_REG_COMMAND && value == 2) {
        assert((m->regs[1] & 3u) == CAITSIDHE_STATUS_DONE);
        m->regs[1] = 0;
        ++m->acks;
    } else {
        assert(offset >= CAITSIDHE_REG_SOURCE_A && offset <= CAITSIDHE_REG_COOKIE && offset % 4 == 0);
        m->regs[offset / 4] = value;
        m->last_parameter = m->sequence;
    }
}

static void barrier(void *context)
{
    mock_t *m = context;
    ++m->barriers;
    m->last_barrier = ++m->sequence;
}

int main(void)
{
    mock_t m;
    caitsidhe_t device;
    caitsidhe_io_t io;
    caitsidhe_command_t command = {CAITSIDHE_COPY, 0x10000, 0, 0x10003, 256, 123};
    caitsidhe_result_t result = {999, 999};
    unsigned before;
    uint32_t status;
    memset(&m, 0, sizeof(m));
    io.context = &m; io.read32 = read32; io.write32 = write32; io.barrier = barrier;

    assert(caitsidhe_init(NULL, &io) == CAITSIDHE_EINVAL);
    assert(caitsidhe_init(&device, &io) == CAITSIDHE_EVERSION);
    assert(caitsidhe_get_status(&device, &status) == CAITSIDHE_EINVAL);
    m.regs[2] = CAITSIDHE_ABI_VERSION;
    assert(caitsidhe_init(&device, &io) == CAITSIDHE_OK);
    assert(caitsidhe_init(&device, &device.io) == CAITSIDHE_OK);
    assert(caitsidhe_init_mmio(&device, 3) == CAITSIDHE_EINVAL);
    assert(caitsidhe_submit(&device, &command) == CAITSIDHE_EINVAL);
    assert(caitsidhe_init(&device, &io) == CAITSIDHE_OK);
    assert(caitsidhe_ack(&device) == CAITSIDHE_EAGAIN);
    assert(caitsidhe_poll(&device, &result) == CAITSIDHE_EAGAIN);
    assert(result.cookie == 999 && result.hardware_error == 999);

    before = m.writes;
    command.length = 0; assert(caitsidhe_submit(&device, &command) == CAITSIDHE_EINVAL);
    command.length = 3; assert(caitsidhe_submit(&device, &command) == CAITSIDHE_EINVAL);
    command.length = 16; command.opcode = 9; assert(caitsidhe_submit(&device, &command) == CAITSIDHE_EINVAL);
    assert(caitsidhe_execute(&device, &command, 1, NULL) == CAITSIDHE_EINVAL);
    assert(m.writes == before);
    command.opcode = CAITSIDHE_COPY;
    m.complete_after = 4; m.hardware_error = CAITSIDHE_HW_POLICY;
    assert(caitsidhe_submit(&device, &command) == CAITSIDHE_OK);
    assert(m.starts == 1 && m.writes == before + 7);
    assert(m.regs[4] == command.source_a && m.regs[6] == command.destination && m.regs[7] == command.length);
    assert(caitsidhe_submit(&device, &command) == CAITSIDHE_EBUSY);
    assert(caitsidhe_ack(&device) == CAITSIDHE_EBUSY);
    assert(caitsidhe_wait(&device, 1, &result) == CAITSIDHE_ETIMEOUT);
    assert(m.acks == 0 && m.starts == 1 && result.cookie == 999);
    assert(caitsidhe_poll(&device, &result) == CAITSIDHE_OK);
    assert(result.hardware_error == CAITSIDHE_HW_POLICY && result.cookie == 123);
    assert(caitsidhe_submit(&device, &command) == CAITSIDHE_EPENDING);
    assert(caitsidhe_poll(&device, &result) == CAITSIDHE_OK);
    assert(caitsidhe_ack(&device) == CAITSIDHE_OK);
    assert(m.acks == 1);

    m.complete_after = 1; m.hardware_error = CAITSIDHE_HW_OK;
    assert(caitsidhe_xor(&device, 0x10001, 0x10000, 0x10004, 32, 456) == CAITSIDHE_OK);
    assert(m.regs[5] == 0x10000 && m.regs[8] == CAITSIDHE_XOR);
    assert(caitsidhe_wait(&device, 10, &result) == CAITSIDHE_OK && result.cookie == 456);
    assert(caitsidhe_ack(&device) == CAITSIDHE_OK);
    assert(caitsidhe_copy(&device, 0x10000, 0x10003, 4, 789) == CAITSIDHE_OK);
    assert(caitsidhe_wait(&device, 10, &result) == CAITSIDHE_OK && result.cookie == 789);
    assert(m.regs[8] == CAITSIDHE_COPY && m.regs[5] == 0);
    assert(caitsidhe_ack(&device) == CAITSIDHE_OK);

    m.hardware_error = CAITSIDHE_HW_HANDLE; command.source_a = 0x20000;
    assert(caitsidhe_execute(&device, &command, 10, &result) == CAITSIDHE_OK);
    assert(result.hardware_error == CAITSIDHE_HW_HANDLE);
    before = m.acks;
    assert(caitsidhe_execute(&device, &command, 0, &result) == CAITSIDHE_ETIMEOUT);
    assert(m.acks == before); // timeout never cancels or ACKs a job
    assert(caitsidhe_wait(&device, 10, &result) == CAITSIDHE_OK);
    assert(caitsidhe_ack(&device) == CAITSIDHE_OK);
    m.complete_after = 0; m.regs[1] = 3;
    assert(caitsidhe_poll(&device, &result) == CAITSIDHE_EPROTO);
    io.barrier = NULL;
    assert(caitsidhe_init(&device, &io) == CAITSIDHE_EINVAL);
    assert(caitsidhe_wait(&device, 1, &result) == CAITSIDHE_EINVAL);
    puts("PASS C library: ABI, MMIO sequencing/barriers, validation, async, cookies, errors, ACK and timeout recovery");
    return 0;
}
