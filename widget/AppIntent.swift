//
//  AppIntent.swift
//  AirBattery
//
//  Created by apple on 2024/6/6.
//

import WidgetKit
import AppIntents

@available(macOS 14.0, *)
struct ConfigurationAppIntent: WidgetConfigurationIntent {
    nonisolated(unsafe) static var title: LocalizedStringResource = "Configuration"
    nonisolated(unsafe) static var description = IntentDescription("AirBattery Plus battery usage widget")
    
    @Parameter(title: LocalizedStringResource("Enter Device Name"), default: "")
    var deviceName: String
    
    init(deviceName: String) {
        self.deviceName = deviceName
    }
    
    init() {
        self.deviceName = ""
    }
}

// BEGIN WidgetSelection
/// Pure per-instance selection. These values are never written to the app-wide defaults.
struct WidgetSelection {
    enum Group { case all, mobile, accessories, selected }
    enum Order { case recommended, lowest }
    enum ReadingQuality { case fresh, stale, unavailable }

    var group: Group = .all
    var order: Order = .recommended
    var selectedIDs: Set<String> = []
    var hideThisMac = false

    func project(_ devices: [Device], at date: Date) -> [Device] {
        var seen: Set<String> = []
        let filtered = devices.filter { device in
            guard device.deviceType != "blank" else { return false }
            if hideThisMac, device.deviceID == "@MacInternalBattery", device.remoteNodeID == nil { return false }
            switch group {
            case .all: break
            case .mobile: guard Self.isMobile(device) else { return false }
            case .accessories: guard !Self.isMobile(device), !Self.isMac(device) else { return false }
            case .selected: guard selectedIDs.contains(device.stableIdentity) else { return false }
            }
            return seen.insert(device.stableIdentity).inserted
        }
        guard order == .lowest else { return filtered }
        return filtered.enumerated().sorted { a, b in
            let qualityA = Self.readingQuality(a.element, at: date)
            let qualityB = Self.readingQuality(b.element, at: date)
            if qualityA != qualityB {
                if qualityA == .fresh { return true }
                if qualityB == .fresh { return false }
                return qualityA == .stale
            }
            if qualityA != .unavailable, a.element.batteryLevel != b.element.batteryLevel {
                return a.element.batteryLevel < b.element.batteryLevel
            }
            return a.offset < b.offset
        }.map(\.element)
    }

    static func readingQuality(_ device: Device, at date: Date) -> ReadingQuality {
        guard device.hasBattery, (0...100).contains(device.batteryLevel), device.lastUpdate > 0 else {
            return .unavailable
        }
        return date.timeIntervalSince1970 - device.lastUpdate > 10 * 60 ? .stale : .fresh
    }

    private static func isMobile(_ device: Device) -> Bool {
        switch device.deviceType.lowercased() {
        case "iphone", "ipad", "ipod", "watch", "applewatch", "realitydevice", "visionpro": return true
        default: return false
        }
    }

    private static func isMac(_ device: Device) -> Bool {
        let type = device.deviceType.lowercased()
        return device.deviceID == "@MacInternalBattery" || type.hasPrefix("mac")
            || type.hasPrefix("imac") || type == "applevirtualmachine1"
    }
}
// END WidgetSelection

@available(macOS 14.0, *)
enum WidgetDeviceGroup: String, AppEnum {
    case all, mobile, accessories, selected
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Device Group"
    static let caseDisplayRepresentations: [Self: DisplayRepresentation] = [
        .all: "All Devices", .mobile: "Apple Mobile Devices", .accessories: "Accessories",
        .selected: "Selected Devices"
    ]

    var selectionGroup: WidgetSelection.Group {
        switch self {
        case .all: return .all
        case .mobile: return .mobile
        case .accessories: return .accessories
        case .selected: return .selected
        }
    }
}

@available(macOS 14.0, *)
enum WidgetDeviceOrder: String, AppEnum {
    case recommended, lowest
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Device Order"
    static let caseDisplayRepresentations: [Self: DisplayRepresentation] = [
        .recommended: "Recommended", .lowest: "Lowest Battery First"
    ]
}

@available(macOS 14.0, *)
struct WidgetBatteryDevice: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Battery Device"
    static let defaultQuery = WidgetBatteryDeviceQuery()
    let id: String
    let name: String
    let scope: String

    var displayRepresentation: DisplayRepresentation {
        if scope.isEmpty { return DisplayRepresentation(title: "\(name)") }
        return DisplayRepresentation(title: "\(name)", subtitle: "\(scope)")
    }
}

@available(macOS 14.0, *)
struct WidgetBatteryDeviceQuery: EntityQuery {
    func entities(for identifiers: [String]) async throws -> [WidgetBatteryDevice] {
        let lookup = Dictionary(uniqueKeysWithValues: candidates(includeSuspectedDuplicates: true).map { ($0.id, $0) })
        // Preserve a saved selection if its device is temporarily offline; do not select a
        // different device that happens to have the same name or broaden to all devices.
        return identifiers.map { id in
            lookup[id] ?? WidgetBatteryDevice(id: id, name: "Device Unavailable".local, scope: "")
        }
    }

    func suggestedEntities() async throws -> [WidgetBatteryDevice] { candidates() }

    private func candidates(includeSuspectedDuplicates: Bool = false) -> [WidgetBatteryDevice] {
        let date = Date()
        let scoped = WidgetSelection().project(WidgetReadingData.currentDevices(), at: date)
        let devices = includeSuspectedDuplicates ? scoped : AirBatteryModel.displayReadings(scoped, at: date)
        let hosts: [String: String] = devices.reduce(into: [:]) { result, device in
            if let remote = device.remoteNodeID, result[remote] == nil {
                // The Nearcast list uses its first item as the Mac's header, when present.
                if device.deviceID == "@MacInternalBattery" || device.deviceType.lowercased().hasPrefix("mac")
                    || device.deviceType.lowercased().hasPrefix("imac") {
                    result[remote] = device.deviceName
                }
            }
        }
        func scope(_ device: Device) -> String {
            guard let node = device.remoteNodeID else { return "Local Device".local }
            return hosts[node] ?? "Nearcast".local
        }
        let byNameAndScope = Dictionary(grouping: devices) { [$0.deviceName, scope($0)] }
        return devices.map { device in
            let source = scope(device)
            let siblings = byNameAndScope[[device.deviceName, source], default: []]
            let suffix: String
            if siblings.count > 1,
               let index = siblings.map(\.stableIdentity).sorted().firstIndex(of: device.stableIdentity) {
                suffix = " · \(index + 1)"
            } else {
                suffix = ""
            }
            return WidgetBatteryDevice(id: device.stableIdentity, name: device.deviceName, scope: source + suffix)
        }
    }
}

@available(macOS 14.0, *)
struct CustomBatteriesIntent: WidgetConfigurationIntent {
    static let title: LocalizedStringResource = "Custom Batteries"
    static let description = IntentDescription("Choose which devices this widget shows and how it sorts them.")

    @Parameter(title: "Device Group", default: .all)
    var deviceGroup: WidgetDeviceGroup

    @Parameter(title: "Device Order", default: .recommended)
    var deviceOrder: WidgetDeviceOrder

    @Parameter(title: "Hide This Mac", default: false)
    var hideThisMac: Bool

    @Parameter(title: "Devices for Selected Group")
    var devices: [WidgetBatteryDevice]?

    static var parameterSummary: some ParameterSummary {
        When(\.$deviceGroup, .equalTo, .selected) {
            Summary {
                \.$deviceGroup
                \.$devices
                \.$deviceOrder
                \.$hideThisMac
            }
        } otherwise: {
            Summary {
                \.$deviceGroup
                \.$deviceOrder
                \.$hideThisMac
            }
        }
    }

    var selection: WidgetSelection {
        WidgetSelection(group: deviceGroup.selectionGroup,
                        order: deviceOrder == .lowest ? .lowest : .recommended,
                        selectedIDs: Set((devices ?? []).map(\.id)),
                        hideThisMac: hideThisMac)
    }
}
