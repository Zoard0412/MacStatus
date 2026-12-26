#include "CSensors.h"
#include <IOKit/IOKitLib.h>
#include <string.h>
#include <math.h>

// Layout of the SMC user-client struct (must be exactly 80 bytes).
typedef struct { uint8_t major, minor, build, reserved; uint16_t release; } SMCVersion;
typedef struct { uint16_t version, length; uint32_t cpuPLimit, gpuPLimit, memPLimit; } SMCPLimitData;
typedef struct { uint32_t dataSize; uint32_t dataType; uint8_t dataAttributes; } SMCKeyInfoData;
typedef struct {
    uint32_t key;
    SMCVersion vers;
    SMCPLimitData pLimitData;
    SMCKeyInfoData keyInfo;
    uint8_t result, status, data8;
    uint32_t data32;
    uint8_t bytes[32];
} SMCParamStruct;

enum { kSMCUserClientOpen = 0, kSMCHandleYPCEvent = 2 };
enum { kSMCReadKey = 5, kSMCGetKeyFromIndex = 8, kSMCGetKeyInfo = 9 };

static io_connect_t g_conn = 0;

// Cache of key -> info to avoid a GetKeyInfo round-trip on every read.
#define KEY_CACHE_SIZE 64
static struct { uint32_t key; SMCKeyInfoData info; } g_cache[KEY_CACHE_SIZE];
static int g_cache_count = 0;

static uint32_t fourcc(const char *s) {
    return ((uint32_t)s[0] << 24) | ((uint32_t)s[1] << 16) | ((uint32_t)s[2] << 8) | (uint32_t)s[3];
}
static void unfourcc(uint32_t v, char out[5]) {
    out[0] = (char)(v >> 24); out[1] = (char)(v >> 16); out[2] = (char)(v >> 8); out[3] = (char)v; out[4] = 0;
}

static kern_return_t smc_call(SMCParamStruct *in, SMCParamStruct *out) {
    size_t outSize = sizeof(SMCParamStruct);
    return IOConnectCallStructMethod(g_conn, kSMCHandleYPCEvent, in, sizeof(SMCParamStruct), out, &outSize);
}

bool smc_open(void) {
    if (g_conn) return true;
    io_service_t svc = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"));
    if (!svc) return false;
    kern_return_t kr = IOServiceOpen(svc, mach_task_self(), 0, &g_conn);
    IOObjectRelease(svc);
    if (kr != KERN_SUCCESS) { g_conn = 0; return false; }
    return true;
}

void smc_close(void) {
    if (g_conn) { IOServiceClose(g_conn); g_conn = 0; }
    g_cache_count = 0;
}

static bool smc_key_info(uint32_t key, SMCKeyInfoData *info) {
    for (int i = 0; i < g_cache_count; i++) if (g_cache[i].key == key) { *info = g_cache[i].info; return true; }
    SMCParamStruct in, out;
    memset(&in, 0, sizeof in); memset(&out, 0, sizeof out);
    in.key = key; in.data8 = kSMCGetKeyInfo;
    if (smc_call(&in, &out) != KERN_SUCCESS || out.result != 0) return false;
    *info = out.keyInfo;
    if (g_cache_count < KEY_CACHE_SIZE) { g_cache[g_cache_count].key = key; g_cache[g_cache_count].info = *info; g_cache_count++; }
    return true;
}

uint32_t smc_key_count(void) {
    double v;
    if (!smc_read_double("#KEY", &v)) return 0;
    return (uint32_t)v;
}

bool smc_key_at_index(uint32_t index, smc_key_info_t *outInfo) {
    if (!g_conn) return false;
    SMCParamStruct in, out;
    memset(&in, 0, sizeof in); memset(&out, 0, sizeof out);
    in.data8 = kSMCGetKeyFromIndex; in.data32 = index;
    if (smc_call(&in, &out) != KERN_SUCCESS || out.result != 0) return false;
    SMCKeyInfoData info;
    if (!smc_key_info(out.key, &info)) return false;
    unfourcc(out.key, outInfo->key);
    unfourcc(info.dataType, outInfo->type);
    outInfo->size = info.dataSize;
    return true;
}

bool smc_read_double(const char *keyStr, double *outVal) {
    if (!g_conn || strlen(keyStr) != 4) return false;
    uint32_t key = fourcc(keyStr);
    SMCKeyInfoData info;
    if (!smc_key_info(key, &info)) return false;

    SMCParamStruct in, out;
    memset(&in, 0, sizeof in); memset(&out, 0, sizeof out);
    in.key = key; in.keyInfo.dataSize = info.dataSize; in.data8 = kSMCReadKey;
    if (smc_call(&in, &out) != KERN_SUCCESS || out.result != 0) return false;

    char type[5]; unfourcc(info.dataType, type);
    const uint8_t *b = out.bytes;
    uint32_t n = info.dataSize;

    if (strcmp(type, "flt ") == 0 && n == 4) { float f; memcpy(&f, b, 4); *outVal = f; }
    else if (strcmp(type, "ui8 ") == 0 && n >= 1) *outVal = b[0];
    else if (strcmp(type, "ui16") == 0 && n >= 2) *outVal = (uint16_t)((b[0] << 8) | b[1]);
    else if (strcmp(type, "ui32") == 0 && n >= 4) *outVal = (uint32_t)(((uint32_t)b[0] << 24) | ((uint32_t)b[1] << 16) | ((uint32_t)b[2] << 8) | b[3]);
    else if (strcmp(type, "si8 ") == 0 && n >= 1) *outVal = (int8_t)b[0];
    else if (strcmp(type, "si16") == 0 && n >= 2) *outVal = (int16_t)((b[0] << 8) | b[1]);
    else if (strcmp(type, "sp78") == 0 && n >= 2) *outVal = (int16_t)((b[0] << 8) | b[1]) / 256.0;
    else if (strcmp(type, "fpe2") == 0 && n >= 2) *outVal = (uint16_t)((b[0] << 8) | b[1]) / 4.0;
    else return false;

    return !isnan(*outVal);
}
