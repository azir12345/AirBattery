//
//  DeviceIdentity.swift
//  Shared by the app, the widget, the login helper and abt; tested with `swift test`.
//
//  How two device records are recognized as the same device (D-025).
//

import Foundation
import CryptoKit

enum DeviceIdentity {
    /// The AirPods case suffix in every language the app has had. Lists (alerts, pins, hidden
    /// and blocked devices) store names: a name saved in one language must still match after
    /// the app's language changes (" (Case)" became " (boîtier)" in French in 1.9.0).
    static let caseSuffixes = [" (Case)", " (boîtier)", " (充电盒)", " (充電盒)"]

    /// The name used to compare devices: the case suffix, in any language, becomes " (Case)".
    static func canonicalName(_ name: String) -> String {
        for suffix in caseSuffixes.dropFirst() where name.hasSuffix(suffix) {
            return String(name.dropLast(suffix.count)) + caseSuffixes[0]
        }
        return name
    }

    static func sameName(_ a: String, _ b: String) -> Bool {
        return a == b || canonicalName(a) == canonicalName(b)
    }

    /// Bluetooth addresses come as "aa-bb-cc-dd-ee-ff" from IOBluetooth and as
    /// "AA:BB:CC:DD:EE:FF" from system_profiler or the logs: one form for comparisons.
    static func normalizedID(_ id: String) -> String {
        if id.range(of: "^[0-9A-Fa-f]{2}([-:][0-9A-Fa-f]{2}){5}$", options: .regularExpression) != nil {
            return id.uppercased().replacingOccurrences(of: "-", with: ":")
        }
        if isUDID(id) || UUID(uuidString: id) != nil { return id.uppercased() }
        return id
    }

    /// UDID of an iPhone, iPad or Apple Watch ("00008160-0004683222A00036", or 40 hex digits on
    /// older devices). A UDID never changes: two different UDIDs are two devices.
    static func isUDID(_ id: String) -> Bool {
        return id.range(of: "^([0-9A-Fa-f]{8}-[0-9A-Fa-f]{16}|[0-9A-Fa-f]{40})$", options: .regularExpression) != nil
    }

    /// A label is never transport identity. Formats of the same MAC/UDID/UUID
    /// are aliases; a lockdown UDID and a CoreBluetooth UUID don't imply a match.
    static func matchIndex(id: String, name _: String, in records: [(id: String, name: String)]) -> Int? {
        let key = normalizedID(id)
        guard !key.isEmpty else { return nil }
        return records.firstIndex { normalizedID($0.id) == key }
    }

    struct DisplayReading {
        let id: String
        let name: String
        let type: String
        let model: String?
        let source: BatterySource?
        let level: Int
        let observedAt: TimeInterval
        let node: String?
        let parentID: String?
    }

    /// An optional presentation-only preference, not a durable identity match.
    /// Never discard acquisition state or infer a connection between transports.
    static func visibleReadingIndices(_ readings: [DisplayReading], at now: TimeInterval) -> Set<Int> {
        var visible = Set(readings.indices)
        struct Key: Hashable {
            let name: String
            let type: String
            let model: String
        }

        func valid(_ reading: DisplayReading) -> Bool {
            (0...100).contains(reading.level) && reading.observedAt > 0 && reading.observedAt <= now
        }

        func fresh(_ reading: DisplayReading, within seconds: TimeInterval) -> Bool {
            now - reading.observedAt <= seconds // callers check valid(_:)
        }

        func staleShadow(_ a: Int, _ b: Int) -> Int? {
            let left = readings[a], right = readings[b]
            guard valid(left), valid(right), left.level == right.level,
                  abs(left.observedAt - right.observedAt) > 120 else { return nil }
            return left.observedAt < right.observedAt ? a : b
        }

        func deviceKey(_ reading: DisplayReading) -> Key? {
            let type = reading.type.lowercased()
            guard reading.node == nil else { return nil }
            if type == "keyboard" {
                // Generic HID names cannot distinguish two accessories. For a
                // BLE address rotation, require a distinctive model-like label
                // as well as an unchanged level and non-overlapping epochs.
                guard reading.name.range(of: #"[[:alpha:]]{2,}[^0-9]*[0-9]"#,
                                         options: .regularExpression) != nil,
                      reading.name.range(of: #"^\s*(?:(?:apple|magic|bluetooth|wireless|usb)[ _-]+)*keyboard[ _-]*[0-9.]*\s*$"#,
                                         options: [.regularExpression, .caseInsensitive]) == nil else { return nil }
                return Key(name: reading.name, type: type, model: reading.model ?? "")
            }
            guard let model = reading.model,
                  !model.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
            if type == "iphone" || type == "ipad" {
                guard model.lowercased().hasPrefix(type),
                      reading.name.range(of: #"^\s*(?:apple[ _-]*)?(?:iphone|ipad)(?:[ _-]*(?:[0-9]+(?:,[0-9]+)?|pro|max|mini|air|plus|se))*\s*$"#,
                                         options: [.regularExpression, .caseInsensitive]) == nil,
                      !reading.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
                return Key(name: reading.name, type: type, model: model)
            }
            if type == "ap_case" {
                let name = canonicalName(reading.name)
                guard name.hasSuffix(caseSuffixes[0]), model.lowercased().hasPrefix("airpods"),
                      name.range(of: #"^\s*(?:apple[ _-]*)?airpods(?:[ _-]*(?:pro|max|[0-9]+))* \(Case\)$"#,
                                 options: [.regularExpression, .caseInsensitive]) == nil else { return nil }
                return Key(name: name, type: type, model: model)
            }
            return nil
        }

        var groups: [Key: [Int]] = [:]
        var childrenByParentID: [String: [Int]] = [:]
        let earbudRoles: Set<String> = ["ap_pod_all", "ap_pod_left", "ap_pod_right"]
        for (index, reading) in readings.enumerated() {
            if let key = deviceKey(reading) {
                groups[key, default: []].append(index)
            }
            if reading.node == nil, earbudRoles.contains(reading.type), let parent = reading.parentID {
                childrenByParentID[normalizedID(parent), default: []].append(index)
            }
        }

        struct EarbudGroup {
            let indices: [Int]
            let levels: [String: Int]
            let oldest: TimeInterval
            let latest: TimeInterval
        }
        func earbudGroup(for index: Int) -> EarbudGroup? {
            let tip = readings[index]
            let children = childrenByParentID[normalizedID(tip.id)] ?? []
            guard UUID(uuidString: tip.id) != nil, !children.isEmpty else { return nil }
            let indices = [index] + children
            var levels: [String: Int] = [:]
            var ids = Set<String>()
            var oldest = tip.observedAt
            var latest = tip.observedAt
            for i in indices {
                let reading = readings[i]
                guard levels[reading.type] == nil, ids.insert(normalizedID(reading.id)).inserted,
                      reading.source == .bluetooth, reading.model == tip.model,
                      (0...100).contains(reading.level), reading.observedAt > 0,
                      reading.observedAt <= now else { return nil }
                levels[reading.type] = reading.level
                oldest = min(oldest, reading.observedAt)
                latest = max(latest, reading.observedAt)
            }
            // Real reports contain either the combined entry or the separate
            // earbud entries, never both. Compare coherent observation groups.
            guard latest - oldest <= 90,
                  levels["ap_pod_all"] == nil || children.count == 1 else { return nil }
            return EarbudGroup(indices: indices, levels: levels, oldest: oldest, latest: latest)
        }

        for (key, indices) in groups where indices.count == 2 {
            if key.type == "ap_case" {
                guard let a = earbudGroup(for: indices[0]), let b = earbudGroup(for: indices[1]),
                      a.levels == b.levels else { continue }
                let (older, newer) = a.latest < b.latest ? (a, b) : (b, a)
                if newer.oldest - older.latest > 120 {
                    visible.subtract(older.indices)
                }
            } else if key.type == "keyboard" {
                let a = readings[indices[0]], b = readings[indices[1]]
                guard a.source == .bluetooth, b.source == .bluetooth,
                      let aUUID = UUID(uuidString: a.id), let bUUID = UUID(uuidString: b.id),
                      aUUID != bUUID, let shadow = staleShadow(indices[0], indices[1]) else { continue }
                visible.remove(shadow)
            } else {
                guard let directIndex = indices.first(where: {
                    let reading = readings[$0]
                    return (reading.source == .usb || reading.source == .wifi) && isUDID(reading.id)
                }), let bluetoothIndex = indices.first(where: { $0 != directIndex }) else { continue }
                let direct = readings[directIndex]
                let bluetooth = readings[bluetoothIndex]
                guard bluetooth.source == .bluetooth, UUID(uuidString: bluetooth.id) != nil,
                      valid(direct), valid(bluetooth) else { continue }
                if let shadow = staleShadow(directIndex, bluetoothIndex) {
                    visible.remove(shadow)
                    continue
                }
                guard fresh(bluetooth, within: 180), abs(direct.observedAt - bluetooth.observedAt) <= 90,
                      abs(direct.level - bluetooth.level) <= 1 else { continue }
                if fresh(direct, within: 120) {
                    visible.remove(bluetoothIndex)
                } else if fresh(bluetooth, within: 120), bluetooth.observedAt > direct.observedAt {
                    visible.remove(directIndex)
                }
            }
        }
        return visible
    }

    static func stableKey(id: String, name: String, node: String?) -> String {
        let scope = node.map { "remote:" + $0 } ?? "local"
        let normalized = normalizedID(id)
        let leaf = normalized.isEmpty ? "legacy-name:" + canonicalName(name) : "id:" + normalized
        // The stable key is also an AppEntity identifier. Keep hardware IDs
        // and peer identifiers out of system-facing widget intent values.
        let material = "\(scope.utf8.count):\(scope)|\(leaf)"
        return SHA256.hash(data: Data(material.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}

extension Array where Element == String {
    /// Whether a list of device names (alerts, pins, hidden or blocked devices) holds this device.
    func containsDeviceName(_ name: String) -> Bool {
        return contains { DeviceIdentity.sameName($0, name) }
    }
}

extension Array where Element == String {
    /// Only allow/block lists inherit a whole headset's name. Individual pins,
    /// alert rules and explicit left/right entries must keep their own identity.
    func matchesDeviceFilter(_ name: String) -> Bool {
        if containsDeviceName(name) { return true }
        let suffixes = DeviceIdentity.caseSuffixes + [" 🄻", " 🅁", " 🄻🅁"]
        guard let suffix = suffixes.first(where: { name.hasSuffix($0) }) else { return false }
        let base = String(name.dropLast(suffix.count))
        return !base.isEmpty && containsDeviceName(base)
    }
}
