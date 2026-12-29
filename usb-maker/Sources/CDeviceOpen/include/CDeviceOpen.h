#ifndef CDEVICEOPEN_H
#define CDEVICEOPEN_H

#include <stdint.h>

enum {
    BMC_OPEN_CANCELLED = -1,
    BMC_OPEN_FAILED = -2,
};

/// Opens one raw disk device for reading and writing.
///
/// macOS shows its own password prompt, and the right it grants names this one
/// device only. The app itself never runs as an administrator: Apple's authopen
/// tool opens the device and passes back the open descriptor.
/// Returns a descriptor, or one of the BMC_OPEN_ values.
int bmc_open_device(const char *device_path, const char *prompt);

/// Size of an open disk device. Returns 0, or -1 with errno set.
int bmc_device_geometry(int fd, uint64_t *block_count, uint32_t *block_size);

/// Pushes everything out of the stick's own cache. Returns 0, or -1.
int bmc_device_flush(int fd);

#endif
