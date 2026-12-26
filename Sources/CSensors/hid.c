#include "CSensors.h"
#include <IOKit/hidsystem/IOHIDEventSystemClient.h>
#include <string.h>
#include <math.h>

// Private IOKit HID API (exported by IOKit.framework) used to read Apple Silicon temperature sensors.
typedef struct __IOHIDEvent *IOHIDEventRef;
typedef struct __IOHIDServiceClient *IOHIDServiceClientRef;
extern IOHIDEventSystemClientRef IOHIDEventSystemClientCreate(CFAllocatorRef allocator);
extern int IOHIDEventSystemClientSetMatching(IOHIDEventSystemClientRef client, CFDictionaryRef match);
extern IOHIDEventRef IOHIDServiceClientCopyEvent(IOHIDServiceClientRef service, int64_t type, int32_t options, int64_t timestamp);
extern CFTypeRef IOHIDServiceClientCopyProperty(IOHIDServiceClientRef service, CFStringRef key);
extern double IOHIDEventGetFloatValue(IOHIDEventRef event, int32_t field);

#define kIOHIDEventTypeTemperature 15
#define IOHIDEventFieldBase(type) ((type) << 16)

static IOHIDEventSystemClientRef g_client = NULL;
static CFArrayRef g_services = NULL;

int hid_temp_open(void) {
    if (g_services) return (int)CFArrayGetCount(g_services);
    g_client = IOHIDEventSystemClientCreate(kCFAllocatorDefault);
    if (!g_client) return 0;

    int page = 0xff00, usage = 5; // kHIDPage_AppleVendor / TemperatureSensor
    CFNumberRef p = CFNumberCreate(kCFAllocatorDefault, kCFNumberIntType, &page);
    CFNumberRef u = CFNumberCreate(kCFAllocatorDefault, kCFNumberIntType, &usage);
    const void *keys[] = { CFSTR("PrimaryUsagePage"), CFSTR("PrimaryUsage") };
    const void *vals[] = { p, u };
    CFDictionaryRef match = CFDictionaryCreate(kCFAllocatorDefault, keys, vals, 2,
                                               &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
    CFRelease(p); CFRelease(u);
    IOHIDEventSystemClientSetMatching(g_client, match);
    CFRelease(match);

    g_services = IOHIDEventSystemClientCopyServices(g_client);
    return g_services ? (int)CFArrayGetCount(g_services) : 0;
}

void hid_temp_close(void) {
    if (g_services) { CFRelease(g_services); g_services = NULL; }
    if (g_client) { CFRelease(g_client); g_client = NULL; }
}

bool hid_temp_name(int index, char *buf, int buflen) {
    if (!g_services || index < 0 || index >= CFArrayGetCount(g_services)) return false;
    IOHIDServiceClientRef svc = (IOHIDServiceClientRef)CFArrayGetValueAtIndex(g_services, index);
    CFTypeRef name = IOHIDServiceClientCopyProperty(svc, CFSTR("Product"));
    bool ok = false;
    if (name) {
        if (CFGetTypeID(name) == CFStringGetTypeID())
            ok = CFStringGetCString((CFStringRef)name, buf, buflen, kCFStringEncodingUTF8);
        CFRelease(name);
    }
    return ok;
}

double hid_temp_value(int index) {
    if (!g_services || index < 0 || index >= CFArrayGetCount(g_services)) return NAN;
    IOHIDServiceClientRef svc = (IOHIDServiceClientRef)CFArrayGetValueAtIndex(g_services, index);
    IOHIDEventRef ev = IOHIDServiceClientCopyEvent(svc, kIOHIDEventTypeTemperature, 0, 0);
    if (!ev) return NAN;
    double v = IOHIDEventGetFloatValue(ev, IOHIDEventFieldBase(kIOHIDEventTypeTemperature));
    CFRelease(ev);
    return v;
}
