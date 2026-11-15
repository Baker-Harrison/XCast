#ifndef CMONITOR_H
#define CMONITOR_H

#include <stdint.h>

// ---- Apple System Management Controller ----
int smc_open(void);
void smc_close(void);
uint32_t smc_key_count(void);
int smc_key_at_index(uint32_t index, char *out_key /* 5 bytes */);
int smc_key_info(const char *key, uint32_t *size, char *out_type /* 5 bytes */);
int smc_read_key(const char *key, uint32_t size, uint8_t *out_bytes /* 32 bytes */);

// ---- IOHID sensor hub (Apple Silicon temperatures, voltages, currents) ----
typedef struct {
    char name[128];
    double value;
} hid_sensor_t;

enum {
    HID_KIND_TEMPERATURE = 0,
    HID_KIND_VOLTAGE = 1,
    HID_KIND_CURRENT = 2,
};

int hid_read_sensors(int kind, hid_sensor_t *out, int max);

/// Like hid_read_sensors, but only sensors whose name contains one of `needles`
/// (case-insensitive) are queried. Service names are cached, so this is much cheaper.
int hid_read_sensors_matching(int kind, const char *const *needles, int nneedles, hid_sensor_t *out, int max);

#endif
