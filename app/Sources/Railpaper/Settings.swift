import Foundation
import IOKit.ps

/// Choices remembered between launches.
final class Settings {
    let d = UserDefaults.standard
    init() {
        d.register(defaults: ["pace": 1.0, "carriage": true, "cold": false, "lockScreen": true, "batterySaver": true, "startAtLogin": true])
    }
    var pace: Double { get { d.double(forKey: "pace") } set { d.set(newValue, forKey: "pace") } }
    var carriage: Bool { get { d.bool(forKey: "carriage") } set { d.set(newValue, forKey: "carriage") } }
    var cold: Bool { get { d.bool(forKey: "cold") } set { d.set(newValue, forKey: "cold") } }
    var lockScreen: Bool { get { d.bool(forKey: "lockScreen") } set { d.set(newValue, forKey: "lockScreen") } }
    var batterySaver: Bool { get { d.bool(forKey: "batterySaver") } set { d.set(newValue, forKey: "batterySaver") } }
    var startAtLogin: Bool { get { d.bool(forKey: "startAtLogin") } set { d.set(newValue, forKey: "startAtLogin") } }
    var onboarded: Bool { get { d.bool(forKey: "onboarded") } set { d.set(newValue, forKey: "onboarded") } }
    var paused = false
}

/// Battery state, and a callback when it changes.
enum Power {
    static var onBattery: Bool {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let type = IOPSGetProvidingPowerSourceType(info)?.takeUnretainedValue() as String? else { return false }
        return type == kIOPMBatteryPowerKey
    }
    static var batteryLevel: Double {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return 1 }
        for ps in list {
            if let d = IOPSGetPowerSourceDescription(info, ps)?.takeUnretainedValue() as? [String: Any],
               let cur = d[kIOPSCurrentCapacityKey] as? Double, let max = d[kIOPSMaxCapacityKey] as? Double, max > 0 { return cur / max }
        }
        return 1
    }
    nonisolated(unsafe) private static var onChange: (() -> Void)?
    static func watch(_ f: @escaping () -> Void) {
        onChange = f
        let src = IOPSNotificationCreateRunLoopSource({ _ in Power.onChange?() }, nil).takeRetainedValue()
        CFRunLoopAddSource(CFRunLoopGetMain(), src, .defaultMode)
    }
}
