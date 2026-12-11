import AppKit
import IOKit.hid

// logi-light: turn a Logitech LIGHTSYNC mouse's LEDs off while the displays sleep, and back on when they wake.
//
// Uses HID++ 2.0 feature 0x8071 (RGB Effects):
//   fn 5 ManageSWControl [0x01, 0x01] -> host takes control of the LEDs
//   fn 1 SetRgbClusterEffect [cluster 0, effect 0 (disabled), 10 param bytes, 0x01]
//   fn 5 ManageSWControl [0x01, 0x00] -> give control back; the mouse reloads its onboard-profile lighting
//
// While the screen is locked macOS refuses HID access to the mouse's HID++ interface (it is keyboard-class),
// so commands then go out as raw USB SET_REPORT control requests instead (see usb/usb_control.c).

let rgbEffects: UInt16 = 0x8071

func log(_ s: String) {
    let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd HH:mm:ss"
    print("[\(f.string(from: Date()))] \(s)")
    fflush(stdout)
}

func fail(_ code: Int, _ msg: String) -> NSError {
    NSError(domain: "logi-light", code: code, userInfo: [NSLocalizedDescriptionKey: msg])
}

typealias Command = (function: UInt8, params: [UInt8])
let offCommands: [Command] = [(5, [0x01, 0x01]), (1, [0x00, 0x00] + [UInt8](repeating: 0, count: 10) + [0x01])]
let onCommands: [Command] = [(5, [0x01, 0x00])]

/// Where to send raw HID++ reports over USB. Learned over HID while the session is unlocked and saved,
/// because while the screen is locked macOS refuses HID access to the mouse's keyboard-class interface.
struct USBTarget: Codable {
    var productID: Int
    var usbInterface: Int
    var featureIndex: UInt8
    static let key = "usbTarget"

    static func load() -> USBTarget? {
        UserDefaults.standard.data(forKey: key).flatMap { try? JSONDecoder().decode(USBTarget.self, from: $0) }
    }
    func save() {
        if let d = try? JSONEncoder().encode(self) { UserDefaults.standard.set(d, forKey: Self.key) }
    }

    func send(_ cmd: Command) throws {
        var report = [UInt8](repeating: 0, count: 20)
        report[0] = 0x11; report[1] = 0xFF; report[2] = featureIndex; report[3] = (cmd.function << 4) | 0x0A
        for (i, b) in cmd.params.prefix(16).enumerated() { report[4 + i] = b }
        let kr = usb_hid_set_output_report(UInt16(HIDPPDevice.logitechVID), UInt16(productID), UInt8(usbInterface), report, 20)
        guard kr == 0 else { throw fail(3, "USB SET_REPORT failed: 0x\(String(UInt32(bitPattern: kr), radix: 16))") }
    }
}

/// Send commands over HID (acknowledged by the mouse); if HID is refused (screen locked), fall back to raw USB.
/// Returns which path was used.
func perform(_ commands: [Command]) throws -> String {
    do {
        guard let dev = HIDPPDevice.find() else { throw fail(1, "Logitech HID++ device not found") }
        try dev.open()
        defer { dev.close() }
        guard let idx = try dev.featureIndex(rgbEffects) else { throw fail(2, "\(dev.name) has no RGB Effects (0x8071) feature") }
        if let iface = dev.usbInterface {
            USBTarget(productID: dev.productID, usbInterface: iface, featureIndex: idx).save()
        }
        for c in commands { try dev.request(featureIndex: idx, function: c.function, params: c.params) }
        return "hid"
    } catch let hidError {
        guard let target = USBTarget.load() else { throw hidError }
        for c in commands { try target.send(c) }
        return "usb, hid refused: \(hidError.localizedDescription)"
    }
}

func lightsOff() throws -> String { try perform(offCommands) }
func lightsOn() throws -> String { try perform(onCommands) }

/// Runs an action, retrying for a while (USB may still be re-enumerating right after wake).
final class Controller {
    private var generation = 0

    func apply(_ name: String, _ action: @escaping () throws -> String, attempts: Int = 10) {
        generation += 1
        let gen = generation
        func attempt(_ n: Int) {
            guard gen == generation else { return } // superseded by a newer event
            do {
                let path = try action()
                log("\(name): ok (\(path))")
            } catch {
                if n < attempts {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1) { attempt(n + 1) }
                } else {
                    log("\(name): failed after \(attempts) attempts: \(error.localizedDescription)")
                }
            }
        }
        attempt(1)
    }
}

func runDaemon() -> Never {
    if IOHIDCheckAccess(kIOHIDRequestTypeListenEvent) != kIOHIDAccessTypeGranted {
        log("requesting Input Monitoring access")
        _ = IOHIDRequestAccess(kIOHIDRequestTypeListenEvent)
    }
    // A real (UI-less) NSApplication so NSWorkspace screen sleep/wake notifications are delivered.
    let app = NSApplication.shared
    app.setActivationPolicy(.prohibited)

    let controller = Controller()
    var lightsAreOff = false
    func setScreenAsleep(_ asleep: Bool, source: String) {
        guard asleep != lightsAreOff else { return }
        lightsAreOff = asleep
        log("screens \(asleep ? "asleep" : "awake") (\(source))")
        if asleep { controller.apply("lights off", lightsOff, attempts: 3) }
        else { controller.apply("lights on", lightsOn) }
    }

    let nc = NSWorkspace.shared.notificationCenter
    nc.addObserver(forName: NSWorkspace.screensDidSleepNotification, object: nil, queue: .main) { _ in
        setScreenAsleep(true, source: "notification")
    }
    nc.addObserver(forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main) { _ in
        setScreenAsleep(false, source: "notification")
    }
    log("daemon started")
    controller.apply("lights on (startup)", lightsOn, attempts: 3) // undo any stale "off" state
    app.run()
    exit(0)
}

let args = CommandLine.arguments.dropFirst()
switch args.first {
case "off": do { print("off (\(try lightsOff()))") } catch { print("error: \(error.localizedDescription)"); exit(1) }
case "on": do { print("on (\(try lightsOn()))") } catch { print("error: \(error.localizedDescription)"); exit(1) }
case "daemon", nil: runDaemon()
default: print("usage: logi-light [daemon|on|off]"); exit(2)
}
