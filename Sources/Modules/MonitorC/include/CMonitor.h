#ifndef CMONITOR_H
#define CMONITOR_H

#include <stdint.h>

int smc_open(void);
void smc_close(void);
uint32_t smc_key_count(void);
int smc_key_at_index(uint32_t index, char *out_key );
int smc_key_info(const char *key, uint32_t *size, char *out_type );
int smc_read_key(const char *key, uint32_t size, uint8_t *out_bytes );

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

int hid_read_sensors_matching(int kind, const char *const *needles, int nneedles, hid_sensor_t *out, int max);

#endif
