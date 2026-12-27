#ifndef private_header_h
#define private_header_h

#import <ApplicationServices/ApplicationServices.h>

// Potential alternative 1?
// func allWindowsOnCurrentMacOsSpace() {
//     let options = CGWindowListOption(arrayLiteral: .excludeDesktopElements, .optionOnScreenOnly)
//     let windowsListInfo = CGWindowListCopyWindowInfo(options, CGWindowID(0))
//     let infoList = windowsListInfo as! [[String:Any]]
//     let windows = infoList.filter { $0["kCGWindowLayer"] as! Int == 0 }
//     print(windows.count)
//     for window in windows {
//             print(window)
//             print("Name: \(window["kCGWindowOwnerName"].unsafelyUnwrapped)")
//             print("PID: \(window["kCGWindowOwnerPID"].unsafelyUnwrapped)")
//             print("window ID: \(window["kCGWindowNumber"])")
//             print("---")
//     }
// }
//
// Alternative 2:
// @_silgen_name("_AXUIElementGetWindow")
// @discardableResult
// func _AXUIElementGetWindow(_ axUiElement: AXUIElement, _ id: inout CGWindowID) -> AXError
AXError _AXUIElementGetWindow(AXUIElementRef element, uint32_t *identifier);

// WindowServer geometry in points. A zero radius is a real square corner.
typedef struct {
    CGFloat topLeft, topRight, bottomRight, bottomLeft;
    bool available;
} SagradaCornerRadii;
SagradaCornerRadii SagradaWindowCornerRadii(CGWindowID windowID);

// Total process CPU time and physical footprint; sampled only in diagnostics.
typedef struct {
    uint64_t cpuNanoseconds;
    uint64_t footprintBytes;
} SagradaUsage;
SagradaUsage SagradaCurrentUsage(void);

// Only the centroid of an exact three-contact gesture crosses this boundary.
typedef void (*SagradaContactHandler)(uintptr_t device, int32_t count, double x, double y, double time);
bool SagradaStartTrackpad(SagradaContactHandler handler);
void SagradaStopTrackpad(void);

#endif
