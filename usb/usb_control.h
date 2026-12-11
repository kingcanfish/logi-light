#pragma once
#include <stdint.h>

/// Send a HID SET_REPORT(Output) class request on the device's default control pipe.
/// This goes below the HID layer, so it still works while the screen is locked
/// (macOS blocks HID access to keyboard-class interfaces then). Fire-and-forget: no response is read.
/// `data[0]` must be the report ID. Returns 0 (kIOReturnSuccess) or an IOReturn error code.
int usb_hid_set_output_report(uint16_t vid, uint16_t pid, uint8_t interface,
                              const uint8_t *data, uint16_t length);
