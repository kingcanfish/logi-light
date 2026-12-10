import AppKit
import IOKit.hid

// logi-light: turn a Logitech LIGHTSYNC mouse's LEDs off while the displays sleep, and back on when they wake.
//
// Uses HID++ 2.0 feature 0x8071 (RGB Effects):
//   fn 5 ManageSWControl [0x01, 0x01] -> host takes control of the LEDs
//   fn 1 SetRgbClusterEffect [cluster 0, effect 0 (disabled), 10 param bytes, 0x01]
//   fn 5 ManageSWControl [0x01, 0x00] -> give control back; the mouse reloads its onboard-profile lighting

let rgbEffects: UInt16 = 0x8071

func log(_ s: String) {
    let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd HH:mm:ss"
    print("[\(f.string(from: Date()))] \(s)")
    fflush(stdout)
}

func withDevice(_ body: (HIDPPDevice, UInt8) throws -> Void) throws {
    guard let dev = HIDPPDevice.find() else { throw NSError(domain: "logi-light", code: 1, userInfo: [NSLocalizedDescriptionKey: "Logitech HID++ device not found"]) }
    try dev.open()
    defer { dev.close() }
    guard let idx = try dev.featureIndex(rgbEffects) else {
        throw NSError(domain: "logi-light", code: 2, userInfo: [NSLocalizedDescriptionKey: "\(dev.name) has no RGB Effects (0x8071) feature"])
    }
    try body(dev, idx)
}

func lightsOff() throws {
    try withDevice { dev, idx in
        try dev.request(featureIndex: idx, function: 5, params: [0x01, 0x01])
        try dev.request(featureIndex: idx, function: 1, params: [0x00, 0x00] + [UInt8](repeating: 0, count: 10) + [0x01])
    }
}

func lightsOn() throws {
    try withDevice { dev, idx in
        try dev.request(featureIndex: idx, function: 5, params: [0x01, 0x00])
    }
}

/// Runs an action, retrying for a while (USB may still be re-enumerating right after wake).
final class Controller {
    private var generation = 0

    func apply(_ name: String, _ action: @escaping () throws -> Void, attempts: Int = 10) {
        generation += 1
        let gen = generation
        func attempt(_ n: Int) {
            guard gen == generation else { return } // superseded by a newer event
            do {
                try action()
                log("\(name): ok")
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
case "off": do { try lightsOff(); print("off") } catch { print("error: \(error.localizedDescription)"); exit(1) }
case "on": do { try lightsOn(); print("on") } catch { print("error: \(error.localizedDescription)"); exit(1) }
case "daemon", nil: runDaemon()
default: print("usage: logi-light [daemon|on|off]"); exit(2)
}
