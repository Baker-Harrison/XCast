#include "CMonitor.h"
#include <CoreFoundation/CoreFoundation.h>
#include <string.h>
#include <stdlib.h>

typedef struct __IOHIDEvent *IOHIDEventRef;
typedef struct __IOHIDServiceClient *IOHIDServiceClientRef;
typedef struct __IOHIDEventSystemClient *IOHIDEventSystemClientRef;

extern IOHIDEventSystemClientRef IOHIDEventSystemClientCreate(CFAllocatorRef allocator);
extern int IOHIDEventSystemClientSetMatching(IOHIDEventSystemClientRef client, CFDictionaryRef match);
extern CFArrayRef IOHIDEventSystemClientCopyServices(IOHIDEventSystemClientRef client);
extern IOHIDEventRef IOHIDServiceClientCopyEvent(IOHIDServiceClientRef service, int64_t type, int32_t options, int64_t timestamp);
extern CFTypeRef IOHIDServiceClientCopyProperty(IOHIDServiceClientRef service, CFStringRef property);
extern double IOHIDEventGetFloatValue(IOHIDEventRef event, int32_t field);

#define kIOHIDEventTypeTemperature 15

static IOHIDEventSystemClientRef g_client = NULL;

static struct {
    CFArrayRef services;
    char (*names)[128];
    CFIndex count;
    CFAbsoluteTime fetched;
} g_cache = {0};

static const char *const k_summary_needles[] = {
    "pACC MTR", "eACC MTR", "GPU MTR", "NAND", "gas gauge", "PMU tdie"
};

static IOHIDEventSystemClientRef temp_client(void) {
    if (g_client) return g_client;
    IOHIDEventSystemClientRef client = IOHIDEventSystemClientCreate(kCFAllocatorDefault);
    if (!client) return NULL;
    int page = 0xff00;
    int usage = 5;
    CFNumberRef p = CFNumberCreate(kCFAllocatorDefault, kCFNumberIntType, &page);
    CFNumberRef u = CFNumberCreate(kCFAllocatorDefault, kCFNumberIntType, &usage);
    const void *keys[] = { CFSTR("PrimaryUsagePage"), CFSTR("PrimaryUsage") };
    const void *vals[] = { p, u };
    CFDictionaryRef match = CFDictionaryCreate(kCFAllocatorDefault, keys, vals, 2,
                                               &kCFTypeDictionaryKeyCallBacks,
                                               &kCFTypeDictionaryValueCallBacks);
    IOHIDEventSystemClientSetMatching(client, match);
    CFRelease(match);
    CFRelease(p);
    CFRelease(u);
    g_client = client;
    return client;
}

static int refresh_cache(void) {
    CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
    if (g_cache.services && now - g_cache.fetched < 60) return 1;
    IOHIDEventSystemClientRef client = temp_client();
    if (!client) return 0;
    CFArrayRef services = IOHIDEventSystemClientCopyServices(client);
    if (!services) return 0;
    if (g_cache.services) CFRelease(g_cache.services);
    free(g_cache.names);
    g_cache.services = services;
    g_cache.count = CFArrayGetCount(services);
    g_cache.names = calloc((size_t)(g_cache.count > 0 ? g_cache.count : 1), sizeof(*g_cache.names));
    g_cache.fetched = now;
    for (CFIndex i = 0; i < g_cache.count; i++) {
        IOHIDServiceClientRef svc = (IOHIDServiceClientRef)CFArrayGetValueAtIndex(services, i);
        CFTypeRef name = svc ? IOHIDServiceClientCopyProperty(svc, CFSTR("Product")) : NULL;
        if (name && CFGetTypeID(name) == CFStringGetTypeID()) {
            CFStringGetCString((CFStringRef)name, g_cache.names[i], sizeof(g_cache.names[i]), kCFStringEncodingUTF8);
        }
        if (name) CFRelease(name);
    }
    return 1;
}

static int matches_summary(const char *name) {
    for (size_t i = 0; i < sizeof(k_summary_needles) / sizeof(k_summary_needles[0]); i++) {
        if (strcasestr(name, k_summary_needles[i])) return 1;
    }
    return 0;
}

int hid_read_temperatures(int summary_only, hid_sensor_t *out, int max) {
    if (!refresh_cache()) return 0;
    int n = 0;
    for (CFIndex i = 0; i < g_cache.count && n < max; i++) {
        if (g_cache.names[i][0] == 0) continue;
        if (summary_only && !matches_summary(g_cache.names[i])) continue;
        IOHIDServiceClientRef svc = (IOHIDServiceClientRef)CFArrayGetValueAtIndex(g_cache.services, i);
        IOHIDEventRef ev = svc ? IOHIDServiceClientCopyEvent(svc, kIOHIDEventTypeTemperature, 0, 0) : NULL;
        if (!ev) continue;
        out[n].value = IOHIDEventGetFloatValue(ev, kIOHIDEventTypeTemperature << 16);
        memcpy(out[n].name, g_cache.names[i], sizeof(out[n].name));
        CFRelease(ev);
        n++;
    }
    return n;
}
