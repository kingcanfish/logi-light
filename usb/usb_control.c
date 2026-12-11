#include "usb_control.h"
#include <CoreFoundation/CoreFoundation.h>
#include <IOKit/IOKitLib.h>
#include <IOKit/IOCFPlugIn.h>
#include <IOKit/usb/IOUSBLib.h>

static void set_int(CFMutableDictionaryRef dict, CFStringRef key, int value) {
    CFNumberRef n = CFNumberCreate(kCFAllocatorDefault, kCFNumberIntType, &value);
    CFDictionarySetValue(dict, key, n);
    CFRelease(n);
}

int usb_hid_set_output_report(uint16_t vid, uint16_t pid, uint8_t interface,
                              const uint8_t *data, uint16_t length) {
    CFMutableDictionaryRef match = IOServiceMatching("IOUSBHostDevice");
    set_int(match, CFSTR("idVendor"), vid);
    set_int(match, CFSTR("idProduct"), pid);
    io_service_t service = IOServiceGetMatchingService(kIOMainPortDefault, match); // consumes match
    if (!service) return kIOReturnNotFound;

    IOCFPlugInInterface **plugin = NULL;
    SInt32 score = 0;
    kern_return_t kr = IOCreatePlugInInterfaceForService(service, kIOUSBDeviceUserClientTypeID,
                                                         kIOCFPlugInInterfaceID, &plugin, &score);
    IOObjectRelease(service);
    if (kr != kIOReturnSuccess || !plugin) return kr ? kr : kIOReturnError;

    IOUSBDeviceInterface **dev = NULL;
    HRESULT hr = (*plugin)->QueryInterface(plugin, CFUUIDGetUUIDBytes(kIOUSBDeviceInterfaceID), (LPVOID *)&dev);
    IODestroyPlugInInterface(plugin);
    if (hr || !dev) return kIOReturnError;

    IOUSBDevRequest req = {
        .bmRequestType = USBmakebmRequestType(kUSBOut, kUSBClass, kUSBInterface),
        .bRequest = 0x09,                           // HID SET_REPORT
        .wValue = (uint16_t)((0x02 << 8) | data[0]), // report type Output, report ID
        .wIndex = interface,
        .wLength = length,
        .pData = (void *)data,
    };
    kr = (*dev)->DeviceRequest(dev, &req);
    (*dev)->Release(dev);
    return kr;
}
