#ifndef CSENSORS_H
#define CSENSORS_H

#include <stdint.h>
#include <stdbool.h>
#include <CoreFoundation/CoreFoundation.h>

// ---- SMC (System Management Controller) ----
typedef struct {
    char key[5];
    char type[5];
    uint32_t size;
} smc_key_info_t;

/// Opens the AppleSMC connection. Returns false if unavailable.
bool smc_open(void);
void smc_close(void);
/// Number of keys exposed by the SMC (0 on failure).
uint32_t smc_key_count(void);
/// Key at index (for enumeration). Returns false on failure.
bool smc_key_at_index(uint32_t index, smc_key_info_t *out);
/// Reads a numeric key (flt, fpXX, spXX, ui8/16/32, si8/16) as double. Returns false on failure.
bool smc_read_double(const char *key, double *out);

// ---- HID temperature sensors (Apple Silicon) ----
/// Creates the HID event system client and caches temperature services. Returns sensor count.
int hid_temp_open(void);
void hid_temp_close(void);
/// Name of sensor at index, copied to buf. Returns false if out of range.
bool hid_temp_name(int index, char *buf, int buflen);
/// Current reading of sensor at index in °C. Returns NAN if unavailable.
double hid_temp_value(int index);

// ---- Network byte counters ----
typedef struct {
    uint32_t index;
    uint64_t in_bytes;
    uint64_t out_bytes;
} net_counter_t;

/// Full 64-bit counters of the physical interfaces ("en…": Wi-Fi, Ethernet, USB/Thunderbolt).
/// Returns the number of entries written, or -1 on failure.
int net_counters(net_counter_t *out, int max);

#endif
