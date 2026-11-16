#ifndef CAITSITHE_MB_V_H
#define CAITSITHE_MB_V_H
#include "caitsithe.h"

/* For a Vitis standalone application using the MicroBlaze V RISC-V toolchain.
 * Configure the peripheral region as uncached device I/O. */
caitsithe_rc_t caitsithe_mb_v_init(caitsithe_device_t *device, uintptr_t base);
#endif
