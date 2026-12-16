//
//  DeviceOrder.swift
//  Shared by the app, the widget, the login helper and abt; tested with `swift test`.
//
//  Order of the device list in the menu, the Dock and the widget: each device right after
//  its parent (an iPhone's Watch, an iPad's Pencil, AirPods after their case), then the sort
//  setting. Used by AirBatteryModel.getAll() and AirBatteryModel.sortForDisplay().
//

import Foundation

/// What the order needs to know about a device (Device conforms in AirBatteryModel.swift).
protocol ListedDevice {
    var hasBattery: Bool { get }
    var deviceID: String { get }
    var deviceName: String { get }
    var batteryLevel: Int { get }
    var parentName: String { get }
    var parentDeviceID: String? { get }
    var remoteNodeID: String? { get }
}

extension ListedDevice {
    var parentDeviceID: String? { nil }
    var remoteNodeID: String? { nil }
}

enum DeviceOrder {
    /// ID of the Mac's own battery in the lists (`ib2ab`), also for the other Macs over Nearcast.
    static let macID = "@MacInternalBattery"

    /// An explicit parent ID wins, and only on the same Nearcast node. Legacy
    /// name-only records remain groupable if there is exactly one possible
    /// parent; a child is never attached to an arbitrary same-named device.
    private static func parent<D: ListedDevice>(of index: Int, in list: [D], thisMac: String?) -> Int? {
        let child = list[index]
        let candidates = list.indices.filter { list[$0].remoteNodeID == child.remoteNodeID && $0 != index }
        let matches: [Int]
        if let parentID = child.parentDeviceID, !parentID.isEmpty {
            matches = candidates.filter { DeviceIdentity.normalizedID(list[$0].deviceID) == DeviceIdentity.normalizedID(parentID) }
        } else {
            guard !child.parentName.isEmpty, child.remoteNodeID != nil || child.parentName != thisMac else { return nil }
            matches = candidates.filter { list[$0].deviceName == child.parentName }
        }
        return matches.count == 1 ? matches[0] : nil
    }

    private static func groups<D: ListedDevice>(_ list: [D], thisMac: String?, sorted: Bool) -> [[D]] {
        let parents = list.indices.map { parent(of: $0, in: list, thisMac: thisMac) }
        var visited = Set<Int>()
        var groups = [[D]]()
        func append(_ index: Int, to group: inout [D]) {
            guard visited.insert(index).inserted else { return }
            group.append(list[index])
            for child in list.indices where parents[child] == index { append(child, to: &group) }
        }
        func start(_ index: Int) {
            guard !visited.contains(index) else { return }
            var group = [D]()
            append(index, to: &group)
            groups.append(group)
        }
        if !sorted, let thisMac {
            for i in list.indices where list[i].parentName == thisMac && list[i].remoteNodeID == nil { start(i) }
        }
        for index in list.indices where parents[index] == nil && (sorted || list[index].parentName.isEmpty) {
            start(index)
        }
        // Legacy orphans and malformed cycles must not make any device vanish.
        for index in list.indices { start(index) }
        return groups
    }

    static func nested<D: ListedDevice>(_ list: [D], thisMac: String?) -> [D] {
        groups(list, thisMac: thisMac, sorted: false).flatMap { $0 }
    }

    /// Sort groups with their children; every distinct device remains present.
    static func sorted<D: ListedDevice>(_ list: [D], order: String, thisMac: String?, reversed: Bool = false) -> [D] {
        if order == "default" { return list }
        var groups = groups(list, thisMac: thisMac, sorted: true)
        func lowestLevel(_ group: [D]) -> Int? {
            return group.filter { $0.hasBattery }.map { $0.batteryLevel }.min()
        }
        func byName(_ a: [D], _ b: [D]) -> Bool {
            return a[0].deviceName.localizedStandardCompare(b[0].deviceName) == .orderedAscending
        }
        groups.sort { a, b in
            if order == "name" { return byName(a, b) }
            guard let levelA = lowestLevel(a) else { return false }
            guard let levelB = lowestLevel(b) else { return true }
            if levelA != levelB { return order == "levelAsc" ? levelA < levelB : levelA > levelB }
            return byName(a, b)
        }
        if reversed { groups.reverse() }
        if let mac = groups.firstIndex(where: { $0[0].deviceID == macID && $0[0].remoteNodeID == nil && $0[0].deviceName == thisMac }) {
            groups.insert(groups.remove(at: mac), at: 0)
        }
        return groups.flatMap { $0 }
    }
}
