#ifndef CAITSITHE_H
#define CAITSITHE_H

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

enum {
    CAITSITHE_REG_ID_LO = 0x00, CAITSITHE_REG_ID_HI = 0x04,
    CAITSITHE_REG_OPERATION = 0x08, CAITSITHE_REG_DESTINATION = 0x0c,
    CAITSITHE_REG_DOORBELL = 0x10, CAITSITHE_REG_STATUS = 0x14,
    CAITSITHE_REG_LENGTH = 0x18,
    CAITSITHE_STATUS_DONE = 1, CAITSITHE_STATUS_ERROR = 2, CAITSITHE_STATUS_REJECTED = 4,
    CAITSITHE_OP_ENCRYPT_EXPORT = 2
};

typedef enum {
    CAITSITHE_OK = 0,
    CAITSITHE_ERROR,
    CAITSITHE_REJECTED,
    CAITSITHE_TIMEOUT,
    CAITSITHE_IO_ERROR,
    CAITSITHE_INVALID_ARGUMENT
} caitsithe_rc_t;

/* Return zero on success. Accesses must be ordered, synchronous 32-bit MMIO.
 * Nonzero means the platform adapter detected an I/O error. The adapter must
 * arrange ordering before returning; volatile alone is not a hardware fence. */
typedef int (*caitsithe_read32_fn)(void *context, uintptr_t address, uint32_t *value);
typedef int (*caitsithe_write32_fn)(void *context, uintptr_t address, uint32_t value);

typedef struct {
    uintptr_t base;
    void *context;
    caitsithe_read32_fn read32;
    caitsithe_write32_fn write32;
} caitsithe_device_t;

typedef struct {
    uint32_t status;
    uint32_t length;
    uint32_t status_reads;
} caitsithe_result_t;

caitsithe_rc_t caitsithe_init(caitsithe_device_t *device, uintptr_t base, void *context,
                  caitsithe_read32_fn read32, caitsithe_write32_fn write32);

/* One caller/job at a time. Hardware must be initialized and ready before use.
 * max_status_reads is a polling budget, NOT milliseconds or a bus timeout.
 * This call does not clear staging, cancel jobs or read ciphertext/tag/nonce.
 * After timeout/I/O error, resolve the previous job before issuing another.
 * A published result requires privileged cleanup before the next export. */
caitsithe_rc_t caitsithe_export(caitsithe_device_t *device, uint64_t object_id,
                    uint32_t destination, uint32_t max_status_reads,
                    caitsithe_result_t *result);

#ifdef __cplusplus
}
#endif
#endif
