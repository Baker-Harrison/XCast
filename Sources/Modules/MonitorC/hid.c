#include "CMonitor.h"
#include <CoreFoundation/CoreFoundation.h>
#include <string.h>
#include <stdlib.h>

// Private IOKit HID event system API (exported by IOKit.framework).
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
#define kIOHIDEventTypePower 25

static IOHIDEventSystemClientRef g_clients[3] = {0};

static IOHIDEventSystemClientRef client_for(int kind, int usage) {
    if (g_clients[kind]) return g_clients[kind];
    IOHIDEventSystemClientRef client = IOHIDEventSystemClientCreate(kCFAllocatorDefault);
    if (!client) return NULL;
    int page = 0xff00;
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
    g_clients[kind] = client;
    return client;
}

// Cached service list + names per kind (refreshed every 60 s, since sensors rarely change).
typedef struct {
    CFArrayRef services;
    char (*names)[128];
    CFIndex count;
    CFAbsoluteTime fetched;
} hid_cache_t;

static hid_cache_t g_cache[3] = {{0}};

static int kind_params(int kind, int *usage, int *type) {
    switch (kind) {
        case HID_KIND_TEMPERATURE: *usage = 5; *type = kIOHIDEventTypeTemperature; return 1;
        case HID_KIND_VOLTAGE:     *usage = 3; *type = kIOHIDEventTypePower; return 1;
        case HID_KIND_CURRENT:     *usage = 2; *type = kIOHIDEventTypePower; return 1;
        default: return 0;
    }
}

static hid_cache_t *cache_for(int kind, int usage) {
    hid_cache_t *c = &g_cache[kind];
    CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
    if (c->services && now - c->fetched < 60) return c;

    IOHIDEventSystemClientRef client = client_for(kind, usage);
    if (!client) return NULL;
    CFArrayRef services = IOHIDEventSystemClientCopyServices(client);
    if (!services) return NULL;

    if (c->services) CFRelease(c->services);
    free(c->names);
    c->services = services;
    c->count = CFArrayGetCount(services);
    c->names = calloc((size_t)(c->count > 0 ? c->count : 1), sizeof(*c->names));
    c->fetched = now;
    for (CFIndex i = 0; i < c->count; i++) {
        IOHIDServiceClientRef svc = (IOHIDServiceClientRef)CFArrayGetValueAtIndex(services, i);
        CFTypeRef name = svc ? IOHIDServiceClientCopyProperty(svc, CFSTR("Product")) : NULL;
        if (name && CFGetTypeID(name) == CFStringGetTypeID()) {
            CFStringGetCString((CFStringRef)name, c->names[i], sizeof(c->names[i]), kCFStringEncodingUTF8);
        }
        if (name) CFRelease(name);
    }
    return c;
}

static int matches(const char *name, const char *const *needles, int n) {
    if (!needles || n == 0) return 1;
    for (int i = 0; i < n; i++) {
        if (strcasestr(name, needles[i])) return 1;
    }
    return 0;
}

int hid_read_sensors_matching(int kind, const char *const *needles, int nneedles, hid_sensor_t *out, int max) {
    int usage, type;
    if (!kind_params(kind, &usage, &type)) return 0;
    hid_cache_t *c = cache_for(kind, usage);
    if (!c) return 0;
    int n = 0;
    for (CFIndex i = 0; i < c->count && n < max; i++) {
        if (c->names[i][0] == 0 || !matches(c->names[i], needles, nneedles)) continue;
        IOHIDServiceClientRef svc = (IOHIDServiceClientRef)CFArrayGetValueAtIndex(c->services, i);
        IOHIDEventRef ev = svc ? IOHIDServiceClientCopyEvent(svc, type, 0, 0) : NULL;
        if (!ev) continue;
        out[n].value = IOHIDEventGetFloatValue(ev, type << 16);
        memcpy(out[n].name, c->names[i], sizeof(out[n].name));
        CFRelease(ev);
        n++;
    }
    return n;
}

int hid_read_sensors(int kind, hid_sensor_t *out, int max) {
    return hid_read_sensors_matching(kind, NULL, 0, out, max);
}
