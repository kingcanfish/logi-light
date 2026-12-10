import Foundation

guard let dev = HIDPPDevice.find() else { print("no HID++ interface found"); exit(1) }
print("device: \(dev.name) pid=0x\(String(dev.productID, radix: 16))")
try dev.open()

// Feature set (0x0001): enumerate all features
if let fs = try dev.featureIndex(0x0001) {
    let count = Int(try dev.request(featureIndex: fs, function: 0)[0])
    for i in 1...count {
        let r = try dev.request(featureIndex: fs, function: 1, params: [UInt8(i)])
        print(String(format: "  feature idx %2d: 0x%02x%02x", i, r[0], r[1]))
    }
}

if let led = try dev.featureIndex(0x8070) {
    print("0x8070 COLOR_LED_EFFECTS at index \(led)")
    let info = try dev.request(featureIndex: led, function: 0)
    print("  info: \(hex(info))")
    let zones = Int(info[0])
    for z in 0..<zones {
        let zi = try dev.request(featureIndex: led, function: 1, params: [UInt8(z)])
        print("  zone \(z) info: \(hex(zi))")
        let nEffects = Int(zi[3])
        for e in 0..<nEffects {
            let ei = try dev.request(featureIndex: led, function: 2, params: [UInt8(z), UInt8(e)])
            print("    effect \(e): \(hex(ei))")
        }
        if let cur = try? dev.request(featureIndex: led, function: 0xE, params: [UInt8(z)]) {
            print("  zone \(z) current effect: \(hex(cur))")
        } else { print("  zone \(z) current effect: (get not supported)") }
    }
}
dev.close()
