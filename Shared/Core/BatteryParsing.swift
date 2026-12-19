//
//  BatteryParsing.swift
//  Shared by the app, the widget, the login helper and abt; tested with `swift test`.
//

import Foundation

enum BatteryParsing {
    /// Apple accessory BatteryStatusFlags is not a boolean. On current Magic
    /// Keyboard/Trackpad firmware, 1 and 3 indicate the charging/powered state.
    static func magicAccessoryState(_ flags: Int) -> Int {
        (flags == 1 || flags == 3) ? 1 : 0
    }

    /// Level and charging state from `ideviceinfo -q com.apple.mobile.battery` or `comptest`
    /// output ("BatteryCurrentCapacity: 85", "BatteryIsCharging: true"). Nil if either is
    /// missing or malformed: the tools' output must never crash the app.
    /// `state` is the app's isCharging value: 1 charging, 5 plugged in but not (yet) charging,
    /// 0 neither. An iPhone reports "ExternalConnected: true" as soon as it's plugged in, but
    /// "BatteryIsCharging" only 15 s to over a minute later (measured on an iPhone 17).
    static func ideviceBattery(_ lines: [String]) -> (level: Int, charging: Bool, state: Int)? {
        func value(_ key: String) -> String? {
            return lines.first(where: { $0.contains(key) })?
                .components(separatedBy: ": ").last?
                .trimmingCharacters(in: .whitespaces)
        }
        guard let levelText = value("BatteryCurrentCapacity"), let level = Int(levelText),
              let chargingText = value("BatteryIsCharging"), let charging = Bool(chargingText) else { return nil }
        let pluggedIn = value("ExternalConnected").flatMap { Bool($0) } ?? false
        return (min(100, max(0, level)), charging, charging ? 1 : (pluggedIn ? 5 : 0))
    }
}

extension BatteryParsing {
    /// The fallback tool emits a trailing newline, sometimes duplicate identifiers
    /// or the same phone over both transports. Mirror the live listener's USB preference.
    static func attachedDevices(usb: String, network: String) -> [(id: String, network: Bool)] {
        var seen = Set<String>()
        var results: [(id: String, network: Bool)] = []
        for (output, wireless) in [(usb, false), (network, true)] {
            for line in output.components(separatedBy: .newlines) {
                let id = line.trimmingCharacters(in: .whitespaces)
                if !id.isEmpty && seen.insert(id).inserted { results.append((id, wireless)) }
            }
        }
        return results
    }

    /// 0xff means unknown. Only bit 7 indicates charging (not 101...127).
    static func earbud(_ byte: UInt8) -> (level: UInt8, charging: Int)? {
        guard byte != 0xff else { return nil }
        return (min(100, byte & 0x7f), byte & 0x80 == 0 ? 0 : 1)
    }
}
