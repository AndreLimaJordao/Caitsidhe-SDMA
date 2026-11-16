#include "caitsithe.h"
#include <stddef.h>

static int valid_device(const caitsithe_device_t *device)
{
    return device != NULL && device->read32 != NULL && device->write32 != NULL && (device->base & 0xffu) == 0 && device->base <= UINTPTR_MAX - 0xffu;
}

caitsithe_rc_t caitsithe_init(caitsithe_device_t *device, uintptr_t base, void *context,
                  caitsithe_read32_fn read32, caitsithe_write32_fn write32)
{
    if (device == NULL) return CAITSITHE_INVALID_ARGUMENT;
    device->base = base;
    device->context = context;
    device->read32 = read32;
    device->write32 = write32;
    if (!valid_device(device)) {
        device->read32 = NULL;
        device->write32 = NULL;
        return CAITSITHE_INVALID_ARGUMENT;
    }
    return CAITSITHE_OK;
}

caitsithe_rc_t caitsithe_export(caitsithe_device_t *device, uint64_t object_id, uint32_t destination, uint32_t max_status_reads, caitsithe_result_t *result)
{
    uint32_t status;
    const uint32_t offsets[] = {
        CAITSITHE_REG_ID_LO, CAITSITHE_REG_ID_HI, CAITSITHE_REG_OPERATION,
        CAITSITHE_REG_DESTINATION, CAITSITHE_REG_DOORBELL
    };
    const uint32_t values[] = {
        (uint32_t)object_id, (uint32_t)(object_id >> 32),
        CAITSITHE_OP_ENCRYPT_EXPORT, destination, 1
    };
    if (result != NULL) {
        result->status = 0;
        result->length = 0;
        result->status_reads = 0;
    }
    if (!valid_device(device) || result == NULL || max_status_reads == 0)
        return CAITSITHE_INVALID_ARGUMENT;

    for (unsigned i = 0; i < sizeof(offsets) / sizeof(offsets[0]); ++i) {
        if (device->write32(device->context, device->base + offsets[i], values[i]))
            return CAITSITHE_IO_ERROR;
    }
    for (uint32_t i = 0; i < max_status_reads; ++i) {
        result->status_reads = i + 1;
        if (device->read32(device->context, device->base + CAITSITHE_REG_STATUS, &status))
            return CAITSITHE_IO_ERROR;
        result->status = status;
        /* Fail closed if accumulated status contains error and done together. */
        if (status & CAITSITHE_STATUS_ERROR) return CAITSITHE_ERROR;
        if (status & CAITSITHE_STATUS_REJECTED) return CAITSITHE_REJECTED;
        if (status & CAITSITHE_STATUS_DONE) {
            uint32_t length;
            if (device->read32(device->context, device->base + CAITSITHE_REG_LENGTH, &length))
                return CAITSITHE_IO_ERROR;
            result->length = length;
            return CAITSITHE_OK;
        }
    }
    return CAITSITHE_TIMEOUT;
}
