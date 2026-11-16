#include "caitsidhe.h"
#if !defined(__riscv)
#include <stdatomic.h>
#endif

static int ready(const caitsidhe_t *d)
{
    return d != NULL && d->io.read32 != NULL && d->io.write32 != NULL && d->io.barrier != NULL;
}

static uint32_t mmio_read(void *context, uint32_t offset)
{
    return *(volatile uint32_t *)((uintptr_t)context + offset);
}

static void mmio_write(void *context, uint32_t offset, uint32_t value)
{
    *(volatile uint32_t *)((uintptr_t)context + offset) = value;
}

static void mmio_barrier(void *context)
{
    (void)context;
#if defined(__riscv)
    __asm__ volatile ("fence iorw, iorw" ::: "memory");
#else
    atomic_thread_fence(memory_order_seq_cst);
#endif
}

int caitsidhe_init(caitsidhe_t *d, const caitsidhe_io_t *io)
{
    caitsidhe_io_t copy;
    if (d == NULL) return CAITSIDHE_EINVAL;
    /* Copy before clearing d: permits reinitialization with &d->io. */
    if (io == NULL) {
        d->io.read32 = NULL;
        return CAITSIDHE_EINVAL;
    }
    copy = *io;
    d->io.read32 = NULL;
    if (copy.read32 == NULL || copy.write32 == NULL || copy.barrier == NULL)
        return CAITSIDHE_EINVAL;
    copy.barrier(copy.context);
    if (copy.read32(copy.context, CAITSIDHE_REG_VERSION) != CAITSIDHE_ABI_VERSION)
        return CAITSIDHE_EVERSION;
    d->io = copy;
    return CAITSIDHE_OK;
}

int caitsidhe_init_mmio(caitsidhe_t *d, uintptr_t base)
{
    caitsidhe_io_t io;
    if (d == NULL) return CAITSIDHE_EINVAL;
    d->io.read32 = NULL;
    if ((base & 3u) != 0 || base > UINTPTR_MAX - CAITSIDHE_REG_COOKIE)
        return CAITSIDHE_EINVAL;
    io.context = (void *)base;
    io.read32 = mmio_read;
    io.write32 = mmio_write;
    io.barrier = mmio_barrier;
    return caitsidhe_init(d, &io);
}

int caitsidhe_get_status(caitsidhe_t *d, uint32_t *status)
{
    if (!ready(d) || status == NULL) return CAITSIDHE_EINVAL;
    d->io.barrier(d->io.context);
    *status = d->io.read32(d->io.context, CAITSIDHE_REG_STATUS);
    return CAITSIDHE_OK;
}

int caitsidhe_submit(caitsidhe_t *d, const caitsidhe_command_t *command)
{
    uint32_t status;
    if (!ready(d) || command == NULL || command->opcode > CAITSIDHE_XOR ||
        command->length == 0 || (command->length & 3u) != 0) return CAITSIDHE_EINVAL;
    (void)caitsidhe_get_status(d, &status);
    if (status & CAITSIDHE_STATUS_BUSY) return CAITSIDHE_EBUSY;
    if (status & CAITSIDHE_STATUS_DONE) return CAITSIDHE_EPENDING;
    d->io.write32(d->io.context, CAITSIDHE_REG_SOURCE_A, command->source_a);
    d->io.write32(d->io.context, CAITSIDHE_REG_SOURCE_B, command->source_b);
    d->io.write32(d->io.context, CAITSIDHE_REG_DESTINATION, command->destination);
    d->io.write32(d->io.context, CAITSIDHE_REG_LENGTH, command->length);
    d->io.write32(d->io.context, CAITSIDHE_REG_OPCODE, command->opcode);
    d->io.write32(d->io.context, CAITSIDHE_REG_COOKIE, command->cookie);
    d->io.barrier(d->io.context);
    d->io.write32(d->io.context, CAITSIDHE_REG_COMMAND, 1);
    d->io.barrier(d->io.context);
    return CAITSIDHE_OK;
}

int caitsidhe_copy(caitsidhe_t *d, caitsidhe_handle_t source,
                  caitsidhe_handle_t destination, uint32_t bytes, uint32_t cookie)
{
    const caitsidhe_command_t command = {CAITSIDHE_COPY, source, 0, destination, bytes, cookie};
    return caitsidhe_submit(d, &command);
}

int caitsidhe_xor(caitsidhe_t *d, caitsidhe_handle_t a, caitsidhe_handle_t b,
                 caitsidhe_handle_t destination, uint32_t bytes, uint32_t cookie)
{
    const caitsidhe_command_t command = {CAITSIDHE_XOR, a, b, destination, bytes, cookie};
    return caitsidhe_submit(d, &command);
}

int caitsidhe_poll(caitsidhe_t *d, caitsidhe_result_t *result)
{
    uint32_t status;
    if (!ready(d) || result == NULL) return CAITSIDHE_EINVAL;
    (void)caitsidhe_get_status(d, &status);
    if (!(status & CAITSIDHE_STATUS_DONE)) return CAITSIDHE_EAGAIN;
    if (status & CAITSIDHE_STATUS_BUSY) return CAITSIDHE_EPROTO;
    result->hardware_error = (status >> 8) & 0xffu;
    result->cookie = d->io.read32(d->io.context, CAITSIDHE_REG_COMPLETED_COOKIE);
    d->io.barrier(d->io.context);
    return CAITSIDHE_OK;
}

int caitsidhe_wait(caitsidhe_t *d, uint32_t max_polls, caitsidhe_result_t *result)
{
    uint32_t i;
    int rc;
    if (!ready(d) || result == NULL) return CAITSIDHE_EINVAL;
    for (i = 0; i < max_polls; ++i) {
        rc = caitsidhe_poll(d, result);
        if (rc != CAITSIDHE_EAGAIN) return rc;
    }
    return CAITSIDHE_ETIMEOUT;
}

int caitsidhe_ack(caitsidhe_t *d)
{
    uint32_t status;
    if (!ready(d)) return CAITSIDHE_EINVAL;
    (void)caitsidhe_get_status(d, &status);
    if (status & CAITSIDHE_STATUS_BUSY) return CAITSIDHE_EBUSY;
    if (!(status & CAITSIDHE_STATUS_DONE)) return CAITSIDHE_EAGAIN;
    d->io.write32(d->io.context, CAITSIDHE_REG_COMMAND, 2);
    d->io.barrier(d->io.context);
    return CAITSIDHE_OK;
}

int caitsidhe_execute(caitsidhe_t *d, const caitsidhe_command_t *command,
                     uint32_t max_polls, caitsidhe_result_t *result)
{
    int rc;
    if (result == NULL) return CAITSIDHE_EINVAL;
    rc = caitsidhe_submit(d, command);
    if (rc != CAITSIDHE_OK) return rc;
    rc = caitsidhe_wait(d, max_polls, result);
    if (rc != CAITSIDHE_OK) return rc;
    return caitsidhe_ack(d);
}
