#import "corona_macos.h"

#import <AppKit/AppKit.h>
#import <CoreGraphics/CoreGraphics.h>
#import <Foundation/Foundation.h>
#import <IOKit/IOKitLib.h>
#import <IOKit/hid/IOHIDManager.h>
#import <IOKit/pwr_mgt/IOPMLib.h>
#import <os/lock.h>
#import <stdlib.h>
#import <string.h>
#import <unistd.h>

// ── Lid Angle Sensor (IOHIDManager) ─────────────────────────────────────────

typedef struct {
    IOHIDManagerRef manager;
    IOHIDDeviceRef device;
    os_unfair_lock lock;
} CoronaHidSensor;

static bool read_angle_unlocked(IOHIDDeviceRef device, double *out_angle) {
    uint8_t report[8] = {0};
    CFIndex report_len = (CFIndex)sizeof(report);
    IOReturn status = IOHIDDeviceGetReport(
        device,
        kIOHIDReportTypeFeature,
        (CFIndex)1,
        report,
        &report_len
    );
    if (status != kIOReturnSuccess || report_len < 3) {
        return false;
    }
    uint16_t raw = (uint16_t)report[1] | ((uint16_t)report[2] << 8);
    double angle = (double)raw;
    if (angle < 0.0 || angle > 360.0) {
        return false;
    }
    if (out_angle != NULL) {
        *out_angle = angle;
    }
    return true;
}

uint64_t corona_hid_open(void) {
    @autoreleasepool {
        IOHIDManagerRef mgr = IOHIDManagerCreate(kCFAllocatorDefault, kIOHIDOptionsTypeNone);
        if (mgr == NULL) {
            return 0;
        }
        NSDictionary *matching = @{
            @kIOHIDVendorIDKey: @(0x05AC),
            @kIOHIDProductIDKey: @(0x8104),
            @kIOHIDDeviceUsagePageKey: @(0x0020),
            @kIOHIDDeviceUsageKey: @(0x008A),
        };
        IOHIDManagerSetDeviceMatching(mgr, (__bridge CFDictionaryRef)matching);

        if (IOHIDManagerOpen(mgr, kIOHIDOptionsTypeNone) != kIOReturnSuccess) {
            CFRelease(mgr);
            return 0;
        }

        CFSetRef devices_cf = IOHIDManagerCopyDevices(mgr);
        if (devices_cf == NULL) {
            IOHIDManagerClose(mgr, kIOHIDOptionsTypeNone);
            CFRelease(mgr);
            return 0;
        }

        CFIndex count = CFSetGetCount(devices_cf);
        IOHIDDeviceRef found = NULL;
        if (count > 0) {
            const void **vals = (const void **)calloc((size_t)count, sizeof(void *));
            if (vals != NULL) {
                CFSetGetValues(devices_cf, vals);
                for (CFIndex i = 0; i < count; i++) {
                    IOHIDDeviceRef dev = (IOHIDDeviceRef)vals[i];
                    if (IOHIDDeviceOpen(dev, kIOHIDOptionsTypeNone) == kIOReturnSuccess) {
                        double probe = 0.0;
                        if (read_angle_unlocked(dev, &probe)) {
                            CFRetain(dev);
                            found = dev;
                            break;
                        }
                        IOHIDDeviceClose(dev, kIOHIDOptionsTypeNone);
                    }
                }
                free(vals);
            }
        }
        CFRelease(devices_cf);

        if (found == NULL) {
            IOHIDManagerClose(mgr, kIOHIDOptionsTypeNone);
            CFRelease(mgr);
            return 0;
        }

        CoronaHidSensor *sensor = (CoronaHidSensor *)calloc(1, sizeof(CoronaHidSensor));
        if (sensor == NULL) {
            IOHIDDeviceClose(found, kIOHIDOptionsTypeNone);
            CFRelease(found);
            IOHIDManagerClose(mgr, kIOHIDOptionsTypeNone);
            CFRelease(mgr);
            return 0;
        }
        sensor->manager = mgr;
        sensor->device = found;
        sensor->lock = OS_UNFAIR_LOCK_INIT;
        return (uint64_t)(uintptr_t)sensor;
    }
}

void corona_hid_close(uint64_t handle) {
    if (handle == 0) {
        return;
    }
    CoronaHidSensor *sensor = (CoronaHidSensor *)(uintptr_t)handle;
    os_unfair_lock_lock(&sensor->lock);
    IOHIDDeviceRef dev = sensor->device;
    IOHIDManagerRef mgr = sensor->manager;
    sensor->device = NULL;
    sensor->manager = NULL;
    os_unfair_lock_unlock(&sensor->lock);

    if (dev != NULL) {
        IOHIDDeviceClose(dev, kIOHIDOptionsTypeNone);
        CFRelease(dev);
    }
    if (mgr != NULL) {
        IOHIDManagerClose(mgr, kIOHIDOptionsTypeNone);
        CFRelease(mgr);
    }
    free(sensor);
}

uint8_t corona_hid_read_angle(uint64_t handle, double *out_angle) {
    if (handle == 0 || out_angle == NULL) {
        return 0;
    }
    CoronaHidSensor *sensor = (CoronaHidSensor *)(uintptr_t)handle;
    os_unfair_lock_lock(&sensor->lock);
    bool ok = false;
    if (sensor->device != NULL) {
        ok = read_angle_unlocked(sensor->device, out_angle);
    }
    os_unfair_lock_unlock(&sensor->lock);
    return ok ? 1 : 0;
}

// ── External Display Detector (CoreGraphics) ────────────────────────────────

uint8_t corona_display_has_external(void) {
    uint32_t count = 0;
    if (CGGetOnlineDisplayList(0, NULL, &count) != kCGErrorSuccess || count == 0) {
        return 0;
    }
    CGDirectDisplayID stack_buf[16];
    CGDirectDisplayID *displays = stack_buf;
    bool heap_alloc = false;
    if (count > 16) {
        displays = (CGDirectDisplayID *)calloc(count, sizeof(CGDirectDisplayID));
        if (displays == NULL) {
            return 0;
        }
        heap_alloc = true;
    }
    uint8_t has_ext = 0;
    if (CGGetOnlineDisplayList(count, displays, &count) == kCGErrorSuccess) {
        for (uint32_t i = 0; i < count; i++) {
            if (CGDisplayIsBuiltin(displays[i]) == 0) {
                has_ext = 1;
                break;
            }
        }
    }
    if (heap_alloc) {
        free(displays);
    }
    return has_ext;
}

uint32_t corona_os_getuid(void) {
    return (uint32_t)getuid();
}

uint8_t corona_workspace_open_file(const uint8_t *path_ptr, size_t path_len) {
    if (path_ptr == NULL || path_len == 0) {
        return 0;
    }
    @autoreleasepool {
        NSString *path = [[NSString alloc] initWithBytes:path_ptr
                                                  length:path_len
                                                encoding:NSUTF8StringEncoding];
        if (path == nil) {
            return 0;
        }
        NSURL *url = [NSURL fileURLWithPath:path];
        BOOL ok = [[NSWorkspace sharedWorkspace] openURL:url];
        return ok ? 1 : 0;
    }
}

uint8_t corona_is_running_from_applications(void) {
    @autoreleasepool {
        NSString *bundlePath = [[NSBundle mainBundle] bundlePath];
        return [bundlePath isEqualToString:@"/Applications/Corona.app"] ? 1 : 0;
    }
}

uint8_t corona_defaults_get_bool(const uint8_t *key_ptr, size_t key_len) {
    if (key_ptr == NULL || key_len == 0) {
        return 0;
    }
    @autoreleasepool {
        NSString *key = [[NSString alloc] initWithBytes:key_ptr
                                                 length:key_len
                                               encoding:NSUTF8StringEncoding];
        if (key == nil) {
            return 0;
        }
        return [[NSUserDefaults standardUserDefaults] boolForKey:key] ? 1 : 0;
    }
}

void corona_defaults_set_bool(const uint8_t *key_ptr, size_t key_len, uint8_t value) {
    if (key_ptr == NULL || key_len == 0) {
        return;
    }
    @autoreleasepool {
        NSString *key = [[NSString alloc] initWithBytes:key_ptr
                                                 length:key_len
                                               encoding:NSUTF8StringEncoding];
        if (key == nil) {
            return;
        }
        [[NSUserDefaults standardUserDefaults] setBool:(value != 0) forKey:key];
    }
}

// ── Power Sleep Gate (IORegisterForSystemPower + NSWorkspace Wake) ──────────

typedef struct {
    int32_t kind;   // 1 = will_sleep, 2 = did_wake
    uint64_t token; // IOKit notification token for will_sleep
} CoronaPowerEvent;

#define POWER_QUEUE_CAP 32

static os_unfair_lock g_power_lock = OS_UNFAIR_LOCK_INIT;
static io_connect_t g_root_port = 0;
static IONotificationPortRef g_notify_port = NULL;
static io_object_t g_notifier = 0;
static id g_wake_observer = nil;
static double g_max_hold_secs = 25.0;
static uint64_t g_pending_sleep_token = 0;
static bool g_sleep_token_active = false;
static CoronaPowerEvent g_power_queue[POWER_QUEUE_CAP];
static size_t g_power_head = 0;
static size_t g_power_tail = 0;

static void power_queue_push(int32_t kind, uint64_t token) {
    os_unfair_lock_lock(&g_power_lock);
    size_t next = (g_power_tail + 1) % POWER_QUEUE_CAP;
    if (next != g_power_head) {
        g_power_queue[g_power_tail].kind = kind;
        g_power_queue[g_power_tail].token = token;
        g_power_tail = next;
    }
    os_unfair_lock_unlock(&g_power_lock);
}

static void power_allow_sleep_locked(uint64_t token) {
    if (g_root_port != 0 && g_sleep_token_active && g_pending_sleep_token == token) {
        g_sleep_token_active = false;
        g_pending_sleep_token = 0;
        io_connect_t port = g_root_port;
        os_unfair_lock_unlock(&g_power_lock);
        IOAllowPowerChange(port, (long)token);
        return;
    }
    os_unfair_lock_unlock(&g_power_lock);
}

static void corona_power_callback(void *refcon, io_service_t service, natural_t messageType, void *messageArgument) {
    (void)refcon;
    (void)service;
    uint64_t token = (uint64_t)(uintptr_t)messageArgument;
    const uint32_t kCanSleep = 0xe0000270u;
    const uint32_t kWillSleep = 0xe0000280u;

    if (messageType == kCanSleep) {
        os_unfair_lock_lock(&g_power_lock);
        io_connect_t port = g_root_port;
        os_unfair_lock_unlock(&g_power_lock);
        if (port != 0) {
            IOAllowPowerChange(port, (long)token);
        }
    } else if (messageType == kWillSleep) {
        os_unfair_lock_lock(&g_power_lock);
        g_pending_sleep_token = token;
        g_sleep_token_active = true;
        double hold_cap = g_max_hold_secs;
        os_unfair_lock_unlock(&g_power_lock);

        power_queue_push(1, token);

        // Safety timer: release sleep after max_hold_secs even if Blood worker hangs.
        dispatch_after(
            dispatch_time(DISPATCH_TIME_NOW, (int64_t)(hold_cap * (double)NSEC_PER_SEC)),
            dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0),
            ^{
                os_unfair_lock_lock(&g_power_lock);
                power_allow_sleep_locked(token);
            }
        );
    }
}

uint8_t corona_power_start(double max_hold_seconds) {
    @autoreleasepool {
        os_unfair_lock_lock(&g_power_lock);
        if (g_root_port != 0) {
            os_unfair_lock_unlock(&g_power_lock);
            return 1;
        }
        double clamped = max_hold_seconds;
        if (clamped < 2.0) clamped = 2.0;
        if (clamped > 28.0) clamped = 28.0;
        g_max_hold_secs = clamped;
        os_unfair_lock_unlock(&g_power_lock);

        IONotificationPortRef port_ref = NULL;
        io_object_t notifier_obj = 0;
        io_connect_t port = IORegisterForSystemPower(NULL, &port_ref, corona_power_callback, &notifier_obj);
        if (port == 0 || port_ref == NULL) {
            return 0;
        }

        os_unfair_lock_lock(&g_power_lock);
        g_root_port = port;
        g_notify_port = port_ref;
        g_notifier = notifier_obj;
        os_unfair_lock_unlock(&g_power_lock);

        CFRunLoopAddSource(
            CFRunLoopGetMain(),
            IONotificationPortGetRunLoopSource(port_ref),
            kCFRunLoopCommonModes
        );

        g_wake_observer = [[NSWorkspace sharedWorkspace].notificationCenter
            addObserverForName:NSWorkspaceDidWakeNotification
                        object:nil
                         queue:[NSOperationQueue mainQueue]
                    usingBlock:^(NSNotification *note) {
                        (void)note;
                        power_queue_push(2, 0);
                    }];
        return 1;
    }
}

void corona_power_stop(void) {
    @autoreleasepool {
        if (g_wake_observer != nil) {
            [[NSWorkspace sharedWorkspace].notificationCenter removeObserver:g_wake_observer];
            g_wake_observer = nil;
        }
        os_unfair_lock_lock(&g_power_lock);
        io_object_t notifier_obj = g_notifier;
        IONotificationPortRef port_ref = g_notify_port;
        io_connect_t port = g_root_port;
        g_notifier = 0;
        g_notify_port = NULL;
        g_root_port = 0;
        g_sleep_token_active = false;
        g_pending_sleep_token = 0;
        os_unfair_lock_unlock(&g_power_lock);

        if (notifier_obj != 0) {
            IODeregisterForSystemPower(&notifier_obj);
        }
        if (port_ref != NULL) {
            CFRunLoopRemoveSource(
                CFRunLoopGetMain(),
                IONotificationPortGetRunLoopSource(port_ref),
                kCFRunLoopCommonModes
            );
            IONotificationPortDestroy(port_ref);
        }
        if (port != 0) {
            IOServiceClose(port);
        }
    }
}

int32_t corona_power_poll_event(uint64_t *out_token) {
    os_unfair_lock_lock(&g_power_lock);
    if (g_power_head == g_power_tail) {
        os_unfair_lock_unlock(&g_power_lock);
        if (out_token != NULL) *out_token = 0;
        return 0;
    }
    CoronaPowerEvent ev = g_power_queue[g_power_head];
    g_power_head = (g_power_head + 1) % POWER_QUEUE_CAP;
    os_unfair_lock_unlock(&g_power_lock);
    if (out_token != NULL) *out_token = ev.token;
    return ev.kind;
}

void corona_power_allow_sleep(uint64_t token) {
    os_unfair_lock_lock(&g_power_lock);
    power_allow_sleep_locked(token);
}
