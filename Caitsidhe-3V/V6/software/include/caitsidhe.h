#ifndef CAITSIDHE_H
#define CAITSIDHE_H

#include <stdint.h>
#include <stddef.h>

#ifdef __cplusplus
extern "C" {
#endif

#define CAITSIDHE_ABI_VERSION UINT32_C(0x00010000)
#define CAITSIDHE_STATUS_BUSY UINT32_C(1)
#define CAITSIDHE_STATUS_DONE UINT32_C(2)

enum caitsidhe_register {
    CAITSIDHE_REG_COMMAND = 0x00,
    CAITSIDHE_REG_STATUS = 0x04,
    CAITSIDHE_REG_VERSION = 0x08,
    CAITSIDHE_REG_COMPLETED_COOKIE = 0x0c,
    CAITSIDHE_REG_SOURCE_A = 0x10,
    CAITSIDHE_REG_SOURCE_B = 0x14,
    CAITSIDHE_REG_DESTINATION = 0x18,
    CAITSIDHE_REG_LENGTH = 0x1c,
    CAITSIDHE_REG_OPCODE = 0x20,
    CAITSIDHE_REG_COOKIE = 0x24
};

/* API return codes describe transport/software state, not the hardware job result. */
enum caitsidhe_rc {
    CAITSIDHE_OK = 0,
    CAITSIDHE_EINVAL = -1,
    CAITSIDHE_EVERSION = -2,
    CAITSIDHE_EBUSY = -3,
    CAITSIDHE_EAGAIN = -4,
    CAITSIDHE_ETIMEOUT = -5,
    CAITSIDHE_EPENDING = -6,
    CAITSIDHE_EPROTO = -7
};

enum caitsidhe_hw_error {
    CAITSIDHE_HW_OK = 0,
    CAITSIDHE_HW_HANDLE = 1,
    CAITSIDHE_HW_OPCODE = 2,
    CAITSIDHE_HW_LENGTH = 3,
    CAITSIDHE_HW_UNPUBLISHED = 4,
    CAITSIDHE_HW_ALIAS = 5,
    CAITSIDHE_HW_POLICY = 6,
    CAITSIDHE_HW_READ = 7,
    CAITSIDHE_HW_WRITE = 8
};

enum caitsidhe_opcode { CAITSIDHE_COPY = 0, CAITSIDHE_XOR = 1 };
typedef uint32_t caitsidhe_handle_t;

typedef struct {
    uint32_t opcode;
    caitsidhe_handle_t source_a;
    caitsidhe_handle_t source_b;
    caitsidhe_handle_t destination;
    uint32_t length;
    uint32_t cookie;
} caitsidhe_command_t;

typedef struct {
    uint32_t cookie;
    uint32_t hardware_error;
} caitsidhe_result_t;

/* Callbacks use byte offsets. They must perform actual 32-bit accesses.
 * barrier orders CPU memory/MMIO, but is NOT cache maintenance.
 * Bus faults are handled by the platform, outside this API.
 */
typedef struct {
    void *context;
    uint32_t (*read32)(void *context, uint32_t offset);
    void (*write32)(void *context, uint32_t offset, uint32_t value);
    void (*barrier)(void *context);
} caitsidhe_io_t;

typedef struct { caitsidhe_io_t io; } caitsidhe_t;

/* Initialization checks VERSION. Failed initialization leaves the device unusable. */
int caitsidhe_init(caitsidhe_t *device, const caitsidhe_io_t *io);
int caitsidhe_init_mmio(caitsidhe_t *device, uintptr_t base);
int caitsidhe_get_status(caitsidhe_t *device, uint32_t *status);
/* Single owner: serialize this API with other callers/interrupt handlers. */
int caitsidhe_submit(caitsidhe_t *device, const caitsidhe_command_t *command);
int caitsidhe_copy(caitsidhe_t *device, caitsidhe_handle_t source,
                  caitsidhe_handle_t destination, uint32_t bytes, uint32_t cookie);
int caitsidhe_xor(caitsidhe_t *device, caitsidhe_handle_t a, caitsidhe_handle_t b,
                 caitsidhe_handle_t destination, uint32_t bytes, uint32_t cookie);
/* poll/wait do NOT acknowledge completion. Successful transport may contain HW_POLICY. */
int caitsidhe_poll(caitsidhe_t *device, caitsidhe_result_t *result);
int caitsidhe_wait(caitsidhe_t *device, uint32_t max_polls, caitsidhe_result_t *result);
int caitsidhe_ack(caitsidhe_t *device);
/* execute = submit + wait + ACK; returns OK for a completed job, even a rejected job.
 * On timeout, the job stays outstanding. Continue poll/wait; do NOT reset or resubmit.
 */
int caitsidhe_execute(caitsidhe_t *device, const caitsidhe_command_t *command,
                     uint32_t max_polls, caitsidhe_result_t *result);

#ifdef __cplusplus
}
#endif
#endif
