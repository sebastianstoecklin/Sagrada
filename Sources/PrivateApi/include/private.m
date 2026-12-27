#import "private.h"
#import <dispatch/dispatch.h>
#import <dlfcn.h>
#import <libproc.h>
#import <time.h>
#import <unistd.h>

SagradaUsage SagradaCurrentUsage(void) {
    struct rusage_info_v2 info = {0};
    if (proc_pid_rusage(getpid(), RUSAGE_INFO_V2, (rusage_info_t *)&info) != 0) return (SagradaUsage){0};
    return (SagradaUsage){clock_gettime_nsec_np(CLOCK_PROCESS_CPUTIME_ID), info.ri_phys_footprint};
}

static SagradaCornerRadii readCorners(CFArrayRef radii) {
    SagradaCornerRadii unavailable = {0};
    if (!radii || CFArrayGetCount(radii) != 4) return unavailable;
    CGFloat r[4];
    for (int i = 0; i < 4; i++) {
        CFNumberRef n = CFArrayGetValueAtIndex(radii, i);
        if (CFGetTypeID(n) != CFNumberGetTypeID() ||
            !CFNumberGetValue(n, kCFNumberCGFloatType, &r[i]) ||
            !isfinite(r[i]) || r[i] < 0) return unavailable;
    }
    return (SagradaCornerRadii){r[0], r[1], r[2], r[3], true};
}

// Same optional SkyLight query used by the bundled JankyBorders. Do not link
// against a private framework or require screen capture to read window geometry.
SagradaCornerRadii SagradaWindowCornerRadii(CGWindowID windowID) {
    static int (*connection)(void);
    static CFTypeRef (*queryWindows)(int, CFArrayRef, uint32_t);
    static CFTypeRef (*copyWindows)(CFTypeRef);
    static bool (*advance)(CFTypeRef);
    static CFArrayRef (*cornerRadii)(CFTypeRef);
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        void *lib = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY | RTLD_LOCAL);
        if (!lib) return;
        connection = dlsym(lib, "SLSMainConnectionID");
        queryWindows = dlsym(lib, "SLSWindowQueryWindows");
        copyWindows = dlsym(lib, "SLSWindowQueryResultCopyWindows");
        advance = dlsym(lib, "SLSWindowIteratorAdvance");
        cornerRadii = dlsym(lib, "SLSWindowIteratorGetCornerRadii");
    });
    SagradaCornerRadii result = {0};
    if (!connection || !queryWindows || !copyWindows || !advance || !cornerRadii) return result;
    CFNumberRef number = CFNumberCreate(NULL, kCFNumberSInt32Type, &windowID);
    const void *values[] = {number};
    CFArrayRef ids = CFArrayCreate(NULL, values, 1, &kCFTypeArrayCallBacks);
    CFTypeRef query = queryWindows(connection(), ids, 0);
    CFRelease(ids);
    CFRelease(number);
    if (!query) return result;
    CFTypeRef iterator = copyWindows(query);
    if (iterator && advance(iterator)) {
        CFArrayRef radii = cornerRadii(iterator);
        result = readCorners(radii);
        if (radii) CFRelease(radii);
    }
    if (iterator) CFRelease(iterator);
    CFRelease(query);
    return result;
}
