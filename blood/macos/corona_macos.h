#ifndef CORONA_MACOS_H
#define CORONA_MACOS_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

// ── Hardware: IOKit HID Lid Angle Sensor & CoreGraphics Display Detector ──

// Opens the Apple Silicon / Intel lid angle sensor (VID 0x05AC, PID 0x8104,
// UsagePage 0x0020, Usage 0x008A). Returns a non-zero opaque handle on success,
// or 0 if unavailable.
uint64_t corona_hid_open(void);

// Closes a previously opened sensor handle (0 is a no-op).
void corona_hid_close(uint64_t handle);

// Reads the lid angle in degrees (0..360) into *out_angle.
// Returns 1 on success, 0 on failure.
uint8_t corona_hid_read_angle(uint64_t handle, double *out_angle);

// Returns 1 if any online display is non-built-in, else 0.
uint8_t corona_display_has_external(void);

// Returns current process UID (getuid()).
uint32_t corona_os_getuid(void);

// Opens a local file path via NSWorkspace (e.g. ~/.config/corona/config.json).
// Returns 1 on success, 0 on failure.
uint8_t corona_workspace_open_file(const uint8_t *path_ptr, size_t path_len);

// Returns 1 if the current binary is running inside /Applications/Corona.app, else 0.
uint8_t corona_is_running_from_applications(void);

// Reads a boolean flag from NSUserDefaults standardUserDefaults.
uint8_t corona_defaults_get_bool(const uint8_t *key_ptr, size_t key_len);

// Writes a boolean flag to NSUserDefaults standardUserDefaults.
void corona_defaults_set_bool(const uint8_t *key_ptr, size_t key_len, uint8_t value);

// ── Power Management: IOKit Sleep Gate & Wake Observer ──

// Power event kinds returned by corona_power_poll_event:
//   0 = none
//   1 = system_will_sleep (out_token holds IOKit notification token; call
//       corona_power_allow_sleep(token) when handoff completes)
//   2 = system_did_wake
uint8_t corona_power_start(double max_hold_seconds);
void corona_power_stop(void);
int32_t corona_power_poll_event(uint64_t *out_token);
void corona_power_allow_sleep(uint64_t token);

// ── Menu-Bar App UI: Native AppKit NSStatusItem + NSPopover ──

// UI event codes returned by corona_menubar_poll_event:
//   0 = none
//   1 = hand_over_now
//   2 = pull_back_now
//   3 = refresh_status
//   4 = toggle_auto_handoff (value in *out_flag: 0 or 1)
//   5 = toggle_only_busy (value in *out_flag: 0 or 1)
//   6 = toggle_launch_at_login (value in *out_flag: 0 or 1)
//   7 = open_config
//   8 = reload_config
//   9 = quit_app
uint8_t corona_menubar_init(void);

// Pushes a UTF-8 JSON snapshot from Blood CoronaController to update the
// NSStatusItem label/icon and NSPopover views on the main thread.
void corona_menubar_update_state(const uint8_t *json_ptr, size_t json_len);

// Non-blocking poll for the next user action triggered from the popover.
int32_t corona_menubar_poll_event(uint8_t *out_flag);

// Runs the NSApplication main event loop on thread 0 until Quit is triggered.
void corona_menubar_run_loop(void);

// Stops the NSApplication main event loop programmatically (for tests / clean shutdown).
void corona_menubar_stop_loop(void);

#endif // CORONA_MACOS_H
