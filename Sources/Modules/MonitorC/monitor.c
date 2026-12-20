#include "CMonitor.h"
#include <CoreFoundation/CoreFoundation.h>
#include <IOKit/IOKitLib.h>
#include <stdlib.h>
#include <string.h>

#define KERNEL_INDEX_SMC 2
#define SMC_CMD_READ_BYTES 5
#define SMC_CMD_READ_KEYINFO 9
#define kIOHIDEventTypeTemperature 15

typedef struct { char major, minor, build, reserved[1]; UInt16 release; } SMCKeyData_vers_t;
typedef struct { UInt16 version, length; UInt32 cpuPLimit, gpuPLimit, memPLimit; } SMCKeyData_pLimitData_t;
typedef struct { UInt32 dataSize, dataType; char dataAttributes; } SMCKeyData_keyInfo_t;
typedef struct {
    UInt32 key;
    SMCKeyData_vers_t vers;
    SMCKeyData_pLimitData_t pLimitData;
    SMCKeyData_keyInfo_t keyInfo;
    char result, status, data8;
    UInt32 data32;
    unsigned char bytes[32];
} SMCKeyData_t;

static io_connect_t g_conn = 0;

static UInt32 str_to_key(const char *s) {
    UInt32 k = 0;
    int ended = 0;
    for (int i = 0; i < 4; i++) {
        if (!ended && s[i] == 0) ended = 1;
        k = (k << 8) | (ended ? ' ' : (unsigned char)s[i]);
    }
    return k;
}

int smc_open(void) {
    if (g_conn) return 0;
    io_service_t svc = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"));
    if (!svc) return -1;
    kern_return_t r = IOServiceOpen(svc, mach_task_self(), 0, &g_conn);
    IOObjectRelease(svc);
    if (r != KERN_SUCCESS) { g_conn = 0; return -1; }
    return 0;
}

static int smc_query(const char *key, char cmd, uint32_t size, SMCKeyData_t *out) {
    if (smc_open() != 0) return -1;
    SMCKeyData_t in = {0};
    in.key = str_to_key(key);
    in.keyInfo.dataSize = size;
    in.data8 = cmd;
    size_t outSize = sizeof(SMCKeyData_t);
    return IOConnectCallStructMethod(g_conn, KERNEL_INDEX_SMC, &in, sizeof(in), out, &outSize) == KERN_SUCCESS && out->result == 0 ? 0 : -1;
}

int smc_key_info(const char *key, uint32_t *size, char *out_type) {
    SMCKeyData_t out = {0};
    if (smc_query(key, SMC_CMD_READ_KEYINFO, 0, &out) != 0) return -1;
    *size = out.keyInfo.dataSize;
    UInt32 t = out.keyInfo.dataType;
    out_type[0] = (char)((t >> 24) & 0xff);
    out_type[1] = (char)((t >> 16) & 0xff);
    out_type[2] = (char)((t >> 8) & 0xff);
    out_type[3] = (char)(t & 0xff);
    out_type[4] = 0;
    return 0;
}

int smc_read_key(const char *key, uint32_t size, uint8_t *out_bytes) {
    SMCKeyData_t out = {0};
    if (smc_query(key, SMC_CMD_READ_BYTES, size, &out) != 0) return -1;
    memcpy(out_bytes, out.bytes, size > 32 ? 32 : size);
    return 0;
}

typedef struct __IOHIDEvent *IOHIDEventRef;
typedef struct __IOHIDServiceClient *IOHIDServiceClientRef;
typedef struct __IOHIDEventSystemClient *IOHIDEventSystemClientRef;

extern IOHIDEventSystemClientRef IOHIDEventSystemClientCreate(CFAllocatorRef);
extern int IOHIDEventSystemClientSetMatching(IOHIDEventSystemClientRef, CFDictionaryRef);
extern CFArrayRef IOHIDEventSystemClientCopyServices(IOHIDEventSystemClientRef);
extern IOHIDEventRef IOHIDServiceClientCopyEvent(IOHIDServiceClientRef, int64_t, int32_t, int64_t);
extern CFTypeRef IOHIDServiceClientCopyProperty(IOHIDServiceClientRef, CFStringRef);
extern double IOHIDEventGetFloatValue(IOHIDEventRef, int32_t);

static IOHIDEventSystemClientRef g_client = NULL;
static struct { CFArrayRef services; char (*names)[128]; CFIndex count; CFAbsoluteTime fetched; } g_cache = {0};

static int refresh_hid(void) {
    CFAbsoluteTime now = CFAbsoluteTimeGetCurrent();
    if (g_cache.services && now - g_cache.fetched < 60) return 1;
    if (!g_client) {
        g_client = IOHIDEventSystemClientCreate(kCFAllocatorDefault);
        if (!g_client) return 0;
        int page = 0xff00, usage = 5;
        CFNumberRef p = CFNumberCreate(kCFAllocatorDefault, kCFNumberIntType, &page);
        CFNumberRef u = CFNumberCreate(kCFAllocatorDefault, kCFNumberIntType, &usage);
        const void *keys[] = { CFSTR("PrimaryUsagePage"), CFSTR("PrimaryUsage") };
        const void *vals[] = { p, u };
        CFDictionaryRef match = CFDictionaryCreate(kCFAllocatorDefault, keys, vals, 2, &kCFTypeDictionaryKeyCallBacks, &kCFTypeDictionaryValueCallBacks);
        IOHIDEventSystemClientSetMatching(g_client, match);
        CFRelease(match); CFRelease(p); CFRelease(u);
    }
    CFArrayRef services = IOHIDEventSystemClientCopyServices(g_client);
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

int hid_read_temperatures(int summary_only, hid_sensor_t *out, int max) {
    static const char *const needles[] = { "pACC MTR", "eACC MTR", "GPU MTR", "NAND", "gas gauge", "PMU tdie" };
    if (!refresh_hid()) return 0;
    int n = 0;
    for (CFIndex i = 0; i < g_cache.count && n < max; i++) {
        const char *name = g_cache.names[i];
        if (name[0] == 0) continue;
        if (summary_only) {
            int ok = 0;
            for (size_t j = 0; j < 6 && !ok; j++) ok = strcasestr(name, needles[j]) != NULL;
            if (!ok) continue;
        }
        IOHIDServiceClientRef svc = (IOHIDServiceClientRef)CFArrayGetValueAtIndex(g_cache.services, i);
        IOHIDEventRef ev = svc ? IOHIDServiceClientCopyEvent(svc, kIOHIDEventTypeTemperature, 0, 0) : NULL;
        if (!ev) continue;
        out[n].value = IOHIDEventGetFloatValue(ev, kIOHIDEventTypeTemperature << 16);
        memcpy(out[n].name, name, sizeof(out[n].name));
        CFRelease(ev);
        n++;
    }
    return n;
}
