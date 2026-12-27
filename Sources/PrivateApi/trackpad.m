#import "private.h"
#import <dispatch/dispatch.h>
#import <dlfcn.h>
#import <stdatomic.h>

// AppKit only delivers .swipe if the system did not claim the gesture. Use the
// optional contact stream while workspace swiping is enabled. Never consume,
// synthesize, or change macOS gestures. AppKit remains the fallback.
typedef struct {
    int32_t frame;
    double timestamp;
    int32_t identifier, state, finger, hand;
    float x, y, vx, vy;
    float size;
    int32_t reserved;
    float angle, major, minor, absolute[4];
    int32_t unused[2];
    float density;
} Contact;
_Static_assert(sizeof(Contact) == 96, "Unexpected contact layout");
typedef int (*FrameHandler)(const void *, const Contact *, int32_t, double, int32_t);
static _Atomic(SagradaContactHandler) receiver;
static CFMutableArrayRef devices;
static CFArrayRef (*deviceList)(void);
static void (*subscribe)(const void *, FrameHandler);
static void (*unsubscribe)(const void *, FrameHandler);
static void (*start)(const void *, int);
static void (*stop)(const void *);
static bool (*running)(const void *);

static int contacts(const void *device, const Contact *points, int32_t count, double time, int32_t frame) {
    SagradaContactHandler notify = atomic_load(&receiver);
    if (!notify || count < 0 || !isfinite(time)) return 0;
    double x = 0, y = 0;
    if (count == 3) {
        if (!points) return 0;
        for (int i = 0; i < 3; i++) {
            Contact p = points[i];
            if (p.state != 4 || !(p.x >= 0 && p.x <= 1 && p.y >= 0 && p.y <= 1)) return 0;
            x += p.x / 3.0;
            y += p.y / 3.0;
        }
    }
    notify((uintptr_t)device, count, x, y, time);
    return 0;
}

void SagradaStopTrackpad(void) {
    atomic_store(&receiver, NULL);
    if (!devices) return;
    for (CFIndex i = 0; i < CFArrayGetCount(devices); i++) {
        const void *device = CFArrayGetValueAtIndex(devices, i);
        unsubscribe(device, contacts);
        stop(device);
    }
    CFRelease(devices);
    devices = NULL;
}

bool SagradaStartTrackpad(SagradaContactHandler handler) {
    SagradaStopTrackpad();
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        void *lib = dlopen("/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport", RTLD_LOCAL | RTLD_LAZY);
        if (!lib) return;
        deviceList = dlsym(lib, "MTDeviceCreateList");
        subscribe = dlsym(lib, "MTRegisterContactFrameCallback");
        unsubscribe = dlsym(lib, "MTUnregisterContactFrameCallback");
        start = dlsym(lib, "MTDeviceStart");
        stop = dlsym(lib, "MTDeviceStop");
        running = dlsym(lib, "MTDeviceIsRunning");
    });
    if (!handler || !deviceList || !subscribe || !unsubscribe || !start || !stop || !running) return false;
    CFArrayRef available = deviceList();
    if (!available) return false;
    devices = CFArrayCreateMutable(NULL, 0, &kCFTypeArrayCallBacks);
    for (CFIndex i = 0; i < CFArrayGetCount(available); i++) {
        const void *device = CFArrayGetValueAtIndex(available, i);
        if (running(device)) continue;
        subscribe(device, contacts);
        start(device, 0);
        if (running(device)) CFArrayAppendValue(devices, device);
        else unsubscribe(device, contacts);
    }
    CFRelease(available);
    if (!CFArrayGetCount(devices)) { SagradaStopTrackpad(); return false; }
    atomic_store(&receiver, handler);
    return true;
}
