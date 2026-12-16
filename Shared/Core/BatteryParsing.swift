//
//  BatteryParsing.swift
//  Shared by the app, the widget, the login helper and abt; tested with `swift test`.
//

import Foundation

enum BatteryParsing {
    struct IDeviceReading {
        let level: Int
        let power: DevicePowerState
        let chargingFlag: Bool?
        var charging: Bool { power == .charging }
        var state: Int { charging ? 1 : (power == .pluggedIn ? 5 : 0) }
    }

    /// A valid level survives missing optional power fields. ExternalChargeCapable
    /// describes capability, not a connected cable.
    static func ideviceBattery(_ lines: [String]) -> IDeviceReading? {
        func value(_ key: String) -> String? {
            for line in lines {
                guard let split = line.firstIndex(of: ":"),
                      line[..<split].trimmingCharacters(in: .whitespaces) == key else { continue }
                return line[line.index(after: split)...].trimmingCharacters(in: .whitespaces)
            }
            return nil
        }
        guard let levelText = value("BatteryCurrentCapacity"), let level = Int(levelText) else { return nil }
        let charging = value("BatteryIsCharging").flatMap { Bool($0) }
        let external = value("ExternalConnected").flatMap { Bool($0) }
        let power: DevicePowerState
        if charging == true { power = .charging }
        else if external == true { power = .pluggedIn }
        else if external == false { power = .unplugged }
        else { power = .unknown }
        return IDeviceReading(level: min(100, max(0, level)), power: power, chargingFlag: charging)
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
