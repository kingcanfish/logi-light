import Foundation
import IOKit.hid

/// Minimal HID++ 2.0 client for a wired Logitech device (device index 0xFF, long reports 0x11).
final class HIDPPDevice {
    static let logitechVID = 0x046D
    let device: IOHIDDevice
    let productID: Int
    let name: String
    private var inputBuffer = [UInt8](repeating: 0, count: 64)
    private var pending: [[UInt8]] = []
    private var featureCache: [UInt16: UInt8] = [:]
    private static let swID: UInt8 = 0x0A

    init(device: IOHIDDevice) {
        self.device = device
        self.productID = (IOHIDDeviceGetProperty(device, kIOHIDProductIDKey as CFString) as? Int) ?? 0
        self.name = (IOHIDDeviceGetProperty(device, kIOHIDProductKey as CFString) as? String) ?? "?"
    }

    /// USB interface number of this HID interface (from the parent IOUSBHostInterface).
    var usbInterface: Int? {
        let service = IOHIDDeviceGetService(device)
        return IORegistryEntrySearchCFProperty(service, kIOServicePlane, "bInterfaceNumber" as CFString, kCFAllocatorDefault,
                                               IOOptionBits(kIORegistryIterateRecursively | kIORegistryIterateParents)) as? Int
    }

    /// Find the HID++ interface of a Logitech device that takes 20-byte long reports.
    static func find(productID: Int? = nil) -> HIDPPDevice? {
        let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        var match: [String: Any] = [kIOHIDVendorIDKey: logitechVID]
        if let productID { match[kIOHIDProductIDKey] = productID }
        IOHIDManagerSetDeviceMatching(manager, match as CFDictionary)
        guard let set = IOHIDManagerCopyDevices(manager) as? Set<IOHIDDevice> else { return nil }
        for dev in set {
            let outSize = (IOHIDDeviceGetProperty(dev, kIOHIDMaxOutputReportSizeKey as CFString) as? Int) ?? 0
            if outSize >= 20 { return HIDPPDevice(device: dev) }
        }
        return nil
    }

    func open() throws {
        let r = IOHIDDeviceOpen(device, IOOptionBits(kIOHIDOptionsTypeNone))
        guard r == kIOReturnSuccess else { throw err("IOHIDDeviceOpen failed: 0x\(String(UInt32(bitPattern: r), radix: 16))") }
        IOHIDDeviceScheduleWithRunLoop(device, CFRunLoopGetCurrent(), CFRunLoopMode.defaultMode.rawValue)
        let ctx = Unmanaged.passUnretained(self).toOpaque()
        inputBuffer.withUnsafeMutableBufferPointer { buf in
            IOHIDDeviceRegisterInputReportCallback(device, buf.baseAddress!, buf.count, { ctx, _, _, _, _, report, length in
                let me = Unmanaged<HIDPPDevice>.fromOpaque(ctx!).takeUnretainedValue()
                me.pending.append(Array(UnsafeBufferPointer(start: report, count: length)))
            }, ctx)
        }
    }

    func close() {
        IOHIDDeviceUnscheduleFromRunLoop(device, CFRunLoopGetCurrent(), CFRunLoopMode.defaultMode.rawValue)
        IOHIDDeviceClose(device, IOOptionBits(kIOHIDOptionsTypeNone))
    }

    /// Send a request and wait for the matching response. Returns the 16 parameter bytes.
    @discardableResult
    func request(featureIndex: UInt8, function: UInt8, params: [UInt8] = [], timeout: TimeInterval = 1.0) throws -> [UInt8] {
        var report = [UInt8](repeating: 0, count: 20)
        report[0] = 0x11; report[1] = 0xFF; report[2] = featureIndex
        report[3] = (function << 4) | Self.swID
        for (i, b) in params.prefix(16).enumerated() { report[4 + i] = b }
        pending.removeAll()
        let r = IOHIDDeviceSetReport(device, kIOHIDReportTypeOutput, 0x11, report, report.count)
        guard r == kIOReturnSuccess else { throw err("SetReport failed: 0x\(String(UInt32(bitPattern: r), radix: 16))") }
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            CFRunLoopRunInMode(.defaultMode, 0.02, true)
            while !pending.isEmpty {
                let resp = pending.removeFirst()
                guard resp.count >= 4, resp[0] == 0x11 || resp[0] == 0x10, resp[1] == 0xFF else { continue }
                if resp[2] == 0xFF, resp.count >= 6, resp[3] == featureIndex, resp[4] == report[3] {
                    throw err("HID++ error \(resp[5]) for feature 0x\(String(featureIndex, radix: 16)) fn \(function)")
                }
                if resp[2] == featureIndex, resp[3] == report[3] {
                    return Array(resp.dropFirst(4)) + [UInt8](repeating: 0, count: max(0, 20 - resp.count))
                }
            }
        }
        throw err("timeout waiting for feature 0x\(String(featureIndex, radix: 16)) fn \(function)")
    }

    /// Resolve a feature ID to its index via IRoot. Returns nil if unsupported.
    func featureIndex(_ id: UInt16) throws -> UInt8? {
        if let c = featureCache[id] { return c }
        let resp = try request(featureIndex: 0, function: 0, params: [UInt8(id >> 8), UInt8(id & 0xFF)])
        let idx = resp[0]
        guard idx != 0 else { return nil }
        featureCache[id] = idx
        return idx
    }

    private func err(_ s: String) -> NSError { NSError(domain: "HIDPP", code: 1, userInfo: [NSLocalizedDescriptionKey: s]) }
}

func hex(_ b: [UInt8]) -> String { b.map { String(format: "%02x", $0) }.joined(separator: " ") }
