#ifndef CMONITOR_H
#define CMONITOR_H

#include <stdint.h>

int smc_open(void);
void smc_close(void);
int smc_key_info(const char *key, uint32_t *size, char *out_type);
int smc_read_key(const char *key, uint32_t size, uint8_t *out_bytes);

typedef struct {
    char name[128];
    double value;
} hid_sensor_t;

int hid_read_temperatures(int summary_only, hid_sensor_t *out, int max);

#endif
