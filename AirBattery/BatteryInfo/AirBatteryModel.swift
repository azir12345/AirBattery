//
//  AirBatteryModel.swift
//  AirBattery
//
//  Created by apple on 2024/2/9.
//

import Foundation

struct btdDevice: Codable, Equatable {
    let time: Date
    let vid: String
    let pid: String
    let type: String
    let mac: String
    let name: String
    let level: Int
}

struct Device: Hashable, Codable, ListedDevice {
    var hasBattery: Bool = true
    var deviceID: String
    var deviceType: String
    var deviceName: String
    var deviceModel: String?
    var batteryLevel: Int
    var isCharging: Int
    var isCharged: Bool = false
    var isPaused: Bool = false
    var acPowered: Bool = false
    var isHidden: Bool = false
    var lowPower: Bool = false
    var parentName: String = ""
    var lastUpdate: Double
    var realUpdate: Double = 0.0
    
    // Optional for compatibility with the existing widget export and Nearcast v2 data.
    var batterySource: BatterySource?
    var powerReading: DevicePowerReading?
    var lastSeenAt: Double?
    var remoteNodeID: String?
    var parentDeviceID: String?
    var upstreamBatterySource: BatterySource?

    var stableIdentity: String {
        DeviceIdentity.stableKey(id: deviceID, name: deviceName, node: remoteNodeID)
    }

    var minutesSinceBatteryReading: Int {
        let elapsed = (Date().timeIntervalSince1970 - lastUpdate) / 60
        guard lastUpdate > 0, elapsed.isFinite else { return 0 }
        return Int(min(525_600, max(0, elapsed)))
    }

    var powerReadingExpiresAt: TimeInterval? {
        if let powerReading { return powerReading.expiresAt }
        return batterySource == nil || batterySource == .nearcast ? legacyPower?.expiresAt : nil
    }

    private var legacyPower: DevicePowerReading? {
        // Old BLE records used 0/1 as an inference. Only state 5 explicitly
        // represented a detected supply, or the built-in IOKit sample had AC.
        let state: DevicePowerState
        if deviceID == "@MacInternalBattery" {
            state = isCharging != 0 ? .charging : (acPowered ? .pluggedIn : .unplugged)
        } else if isCharging == 5 {
            state = .pluggedIn
        } else {
            return nil
        }
        return DevicePowerReading(state: state, observedAt: lastUpdate, validFor: 120)
    }

    func powerState(at now: TimeInterval = Date().timeIntervalSince1970) -> DevicePowerState {
        if let powerReading { return powerReading.state(at: now) }
        // A new source explicitly absent of power evidence must not fall back
        // to old guesses in the integer flags.
        return batterySource == nil || batterySource == .nearcast
            ? (legacyPower?.state(at: now) ?? .unknown) : .unknown
    }

    mutating func recordPower(_ state: DevicePowerState, validFor: TimeInterval = 120,
                              reportsNotCharging: Bool? = nil) {
        powerReading = DevicePowerReading(state: state, observedAt: lastUpdate, validFor: validFor,
                                         reportsNotCharging: reportsNotCharging)
    }
}

class AirBatteryModel {
    // Devices is updated from several threads (Bluetooth callbacks, background scans),
    // so every access goes through a real lock. Unsynchronized access corrupted memory.
    private static let devicesLock = NSLock()
    private static var _devices: [Device] = []
    static var Devices: [Device] {
        get { devicesLock.lock(); defer { devicesLock.unlock() }; return _devices }
        set { devicesLock.lock(); defer { devicesLock.unlock() }; _devices = newValue }
    }
    static let machineType = ud.string(forKey: "machineType") ?? "Mac"
    static let key = AppIdentifiers.widget

    static let widgetReadingChanged = Notification.Name("\(AppIdentifiers.app).widgetReadingChanged")

    static func updateDevice(_ device: Device) {
        guard !device.deviceID.isEmpty else { return }
        var changed = false
        devicesLock.lock()
        defer {
            devicesLock.unlock()
            if changed {
                NotificationCenter.default.post(name: widgetReadingChanged, object: nil)
            }
        }
        if let index = DeviceIdentity.matchIndex(id: device.deviceID, name: device.deviceName,
                                                 in: _devices.map { ($0.deviceID, $0.deviceName) }) {
            let older = _devices[index]
            if device.lastUpdate < older.lastUpdate { return }
            if device.realUpdate > 0 && older.realUpdate > device.realUpdate { return }
            var updated = device
            updated.powerReading = DevicePowerReading.merge(previous: older.powerReading, incoming: device.powerReading,
                                                            at: device.lastUpdate)
            updated.deviceType = DeviceIconCatalog.retainMagicType(previous: older.deviceType,
                                                                    incoming: device.deviceType)
            if updated.deviceModel == nil { updated.deviceModel = older.deviceModel }
            changed = updated.batteryLevel != older.batteryLevel || updated.isHidden != older.isHidden
                || updated.powerState(at: device.lastUpdate) != older.powerState(at: device.lastUpdate)
                || updated.deviceName != older.deviceName || updated.deviceType != older.deviceType
                || updated.deviceModel != older.deviceModel || updated.batterySource != older.batterySource
                || updated.parentDeviceID != older.parentDeviceID || updated.parentName != older.parentName
                || updated.lowPower != older.lowPower || updated.hasBattery != older.hasBattery
                || updated.isPaused != older.isPaused
            _devices[index] = updated
        } else {
            changed = !device.isHidden
            _devices.append(device)
        }
    }
    /// Keep a connected HID reading alive without copying an outdated value back
    /// over a new one. Only log-derived devices have a nonzero realUpdate.
    static func touchConnectedHID(_ addresses: Set<String>) {
        devicesLock.lock(); defer { devicesLock.unlock() }
        let now = Date().timeIntervalSince1970
        for i in _devices.indices where _devices[i].realUpdate > 0 && addresses.contains(DeviceIdentity.normalizedID(_devices[i].deviceID)) {
            _devices[i].lastSeenAt = now
        }
    }

    /// Never leave a disconnected Android device showing live external power.
    static func pruneAndroid(except live: Set<String>) {
        devicesLock.lock()
        let count = _devices.count
        _devices.removeAll { $0.batterySource == .kdeConnect && !live.contains($0.deviceID) }
        let changed = count != _devices.count
        devicesLock.unlock()
        if changed { NotificationCenter.default.post(name: widgetReadingChanged, object: nil) }
    }

    static func hideDevice(id: String) {
        devicesLock.lock(); defer { devicesLock.unlock() }
        for index in _devices.indices {
            if _devices[index].deviceID == id {
                _devices[index].isHidden = true
            }
        }
    }

    static func getBlackList() -> [Device] {
        let blackList = (ud.stringArray(forKey: "blackList") ?? [])
        let devices = getAll(noFilter: true)
        return devices.filter({ blackList.containsDeviceName($0.deviceName) })
    }
    
    static func getAll(reverse: Bool = false, noFilter: Bool = false) -> [Device] {
        let thisMac = ud.string(forKey: "deviceName")
        let disappearTime = (ud.object(forKey: "disappearTime") as? Int ?? 20)
        let blackList = (ud.stringArray(forKey: "blackList") ?? [])
        let now = Double(Date().timeIntervalSince1970)
        var list = (reverse ? Array(Devices.reversed()) : Devices).filter { (now - max($0.lastSeenAt ?? $0.lastUpdate, $0.lastUpdate) < Double(disappearTime * 60)) }
        if !noFilter { list = list.filter { !blackList.containsDeviceName($0.deviceName) && !$0.isHidden } }
        return DeviceOrder.nested(list, thisMac: thisMac).filter({ !checkIfBlocked(name: $0.deviceName) })
    }
    
    static let hideSuspectedDuplicateReadingsKey = "hideSuspectedDuplicateReadings"

    private static func duplicateDisplayPreferenceURL() -> URL {
        getJsonURL().deletingLastPathComponent().appendingPathComponent("hideSuspectedDuplicateReadings.json")
    }

    private static func hideSuspectedDuplicateReadings() -> Bool {
        if Bundle.main.bundleIdentifier == key {
            // WidgetKit uses a separate sandbox. Keep its local display setting
            // alongside the existing unmodified widget data, not in Nearcast.
            guard let data = try? Data(contentsOf: duplicateDisplayPreferenceURL()) else { return true }
            return (try? JSONDecoder().decode(Bool.self, from: data)) ?? true
        }
        return (ud.object(forKey: hideSuspectedDuplicateReadingsKey) as? Bool) ?? true
    }

    static func syncDuplicateDisplayPreferenceToWidget() {
        guard Bundle.main.bundleIdentifier == AppIdentifiers.app else { return }
        do {
            let data = try JSONEncoder().encode(hideSuspectedDuplicateReadings())
            try data.write(to: duplicateDisplayPreferenceURL(), options: .atomic)
        } catch {
            Log.data.error("Write widget display setting error: \(String(describing: error), privacy: .public)")
        }
    }

    /// Suppress likely duplicate rows for display only. The unsuppressed data
    /// remains available for IDs, alerts, CLI exports, and explicitly selected widgets.
    static func displayReadings(_ devices: [Device], at date: Date = Date()) -> [Device] {
        guard hideSuspectedDuplicateReadings() else { return devices }
        let readings = devices.map { device in
            DeviceIdentity.DisplayReading(id: device.deviceID, name: device.deviceName,
                type: device.deviceType, model: device.deviceModel, source: device.batterySource,
                level: device.batteryLevel, observedAt: device.lastUpdate,
                node: device.remoteNodeID, parentID: device.parentDeviceID)
        }
        let visible = DeviceIdentity.visibleReadingIndices(readings, at: date.timeIntervalSince1970)
        return devices.enumerated().compactMap { visible.contains($0.offset) ? $0.element : nil }
    }

    static func getVisibleDevices() -> [Device] {
        displayReadings(getAll())
    }

    /// Order of the device list in the menu, the Dock and the widget (setting "sortDevices"):
    /// see DeviceOrder.sorted. This Mac stays first.
    static func sortForDisplay(_ list: [Device], reversed: Bool = false) -> [Device] {
        var thisMac = ud.string(forKey: "deviceName") ?? "Mac" // ib2ab's default
        #if DEBUG
        if DemoDevices.enabled { thisMac = DemoDevices.macName }
        #endif
        return DeviceOrder.sorted(list, order: ud.string(forKey: "sortDevices") ?? "default", thisMac: thisMac, reversed: reversed)
    }

    static func getByID(_ id: String) -> Device? {
        let key = DeviceIdentity.normalizedID(id)
        guard !key.isEmpty else { return nil }
        return Devices.first { DeviceIdentity.normalizedID($0.deviceID) == key }
    }

    static func singleDeviceName() -> String {
        var url: URL
        let bundleIdentifier = Bundle.main.bundleIdentifier
        if bundleIdentifier == key {
            url = fd.urls(for: .documentDirectory, in: .userDomainMask).first!.appendingPathComponent("singleDeviceName")
            let devicename = try? String(contentsOf: url, encoding: .utf8)
            return devicename ?? ""
        } else {
            url = fd.urls(for: .libraryDirectory, in: .userDomainMask).first!.appendingPathComponent("Containers/\(key)/Data/Documents/singleDeviceName")
            try? ud.string(forKey: "deviceOnWidget")?.write(to: url, atomically: true, encoding: .utf8)
        }
        return ""
    }
    
    static func getJsonURL() -> URL {
        var url: URL
        let bundleIdentifier = Bundle.main.bundleIdentifier
        if bundleIdentifier == key {
            url = fd.urls(for: .documentDirectory, in: .userDomainMask).first!.appendingPathComponent("data.json")
        } else {
            url = fd.urls(for: .libraryDirectory, in: .userDomainMask).first!.appendingPathComponent("Containers/\(key)/Data/Documents/data.json")
        }
        return url
    }
    
    private static let writeLock = NSLock()
    private static var lastSignature = ""
    private static var lastWrite = 0.0
    private static var widgetReloadNeeded = true

    /// Writes the widgets' data. Periodic calls only write when something the widgets show has
    /// changed, or every 5 minutes so the "⚠︎" offline marker stays right: the file was
    /// replaced every 24 s and the widgets reloaded every minute even when nothing changed.
    /// `force` (user action, `abtp`, AppleScript, launch) always writes, and exports for `abtp`.
    static func writeData(force: Bool = false) {
        // A delayed periodic write must never overwrite a newer event snapshot.
        writeLock.lock(); defer { writeLock.unlock() }
        //let showMac = ud.object(forKey: "showMacOnWidget") as? Bool ?? true
        let revList = ud.object(forKey: "revListOnWidget") as? Bool ?? false
        
        let sorted = (ud.string(forKey: "sortDevices") ?? "default") != "default"
        var devices = getAll(reverse: revList && !sorted)
        let ibStatus = InternalBattery.status
        if ibStatus.hasBattery { devices.insert(ib2ab(ibStatus), at: 0) }
        devices = sortForDisplay(devices, reversed: revList)

        let now = Date().timeIntervalSince1970
        // Include both freshness and the evaluated power state so a timeline
        // refresh removes an expired badge even when the percentage is unchanged.
        let signature = devices.map { device in
            "\(device.stableIdentity)|\(device.deviceName)|\(device.deviceType)|\(device.deviceModel ?? "")|\(device.batteryLevel)|\(device.batterySource?.rawValue ?? "")|\(device.batterySource == .internalBattery ? 0 : device.lastUpdate)|\(device.realUpdate)|\(device.batterySource == .internalBattery ? 0 : (device.powerReading?.observedAt ?? 0))|\(device.powerState(at: now).rawValue)|\(device.isPaused)|\(device.lowPower)|\(device.parentName)|\(device.parentDeviceID ?? "")|\(device.hasBattery)"
        }.joined(separator: "\n")
        guard force || signature != lastSignature || now - lastWrite >= 300 else { return }

        do {
            let jsonData = try JSONEncoder().encode(devices)
            try jsonData.write(to: getJsonURL(), options: .atomic)
            lastSignature = signature
            lastWrite = now
            widgetReloadNeeded = true
            if Bundle.main.bundleIdentifier == AppIdentifiers.app {
                try JSONEncoder().encode(nearcastFilter()).write(to: nearcastFilterURL(), options: .atomic)
            }
        } catch {
            Log.data.error("Write JSON error: \(String(describing: error), privacy: .public)")
        }
        if force && Bundle.main.bundleIdentifier == AppIdentifiers.app { exportForTools(devices) }
    }

    /// Whether the widgets' data changed since the last call (then they need a reload).
    static func takeWidgetReloadNeeded() -> Bool {
        writeLock.lock(); defer { writeLock.unlock() }
        let needed = widgetReloadNeeded
        widgetReloadNeeded = false
        return needed
    }

    /// Folder read by abt and other local tools. Since macOS 14, a process launched
    /// from a terminal may not read another app's sandbox container, so the widget's
    /// Documents folder is off limits for abt. Application Support is not protected.
    static func exportFolder() -> URL {
        return fd.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!.appendingPathComponent(AppIdentifiers.app)
    }

    /// Writes data.json (local devices) and nearcast.json (Nearcast devices, already
    /// filtered like in the app) to `exportFolder()`.
    static func exportForTools(_ devices: [Device]) {
        let folder = exportFolder()
        do {
            try fd.createDirectory(at: folder, withIntermediateDirectories: true)
            try JSONEncoder().encode(devices).write(to: folder.appendingPathComponent("data.json"), options: .atomic)
            var nearcastDevices: [Device] = []
            for url in getFiles(withExtension: "json", in: ncFolder) { nearcastDevices += ncGetAll(url: url) }
            try JSONEncoder().encode(nearcastDevices).write(to: folder.appendingPathComponent("nearcast.json"), options: .atomic)
        } catch {
            Log.data.error("Export JSON error: \(String(describing: error), privacy: .public)")
        }
    }
    
    static func readData(url: URL = getJsonURL()) -> [Device]{
        do {
            let jsonData = try Data(contentsOf: url)
            let list = try JSONDecoder().decode([Device].self, from: jsonData)
            return list
        } catch {
            Log.data.error("Read JSON error: \(String(describing: error), privacy: .public)")
        }
        return []
    }
    
    /// Settings that filter Nearcast devices, also needed by the widget: sandboxed, it can't read
    /// the app's settings, and kept a fixed 20 min and no blocklist. The app writes them next to
    /// the widgets' data.
    struct NearcastFilter: Codable {
        var disappearTime = 20
        var blocked: [String] = []
        var whitelistMode = false
    }

    static func nearcastFilterURL() -> URL {
        return getJsonURL().deletingLastPathComponent().appendingPathComponent("nearcastFilter.json")
    }

    static func nearcastFilter() -> NearcastFilter {
        if Bundle.main.bundleIdentifier == key {
            guard let data = try? Data(contentsOf: nearcastFilterURL()) else { return NearcastFilter() }
            return (try? JSONDecoder().decode(NearcastFilter.self, from: data)) ?? NearcastFilter()
        }
        return NearcastFilter(disappearTime: ud.object(forKey: "disappearTime") as? Int ?? 20,
                              blocked: ud.object(forKey: "blockedDevices") as? [String] ?? [],
                              whitelistMode: ud.bool(forKey: "whitelistMode"))
    }

    static func isBlocked(_ name: String, by filter: NearcastFilter) -> Bool {
        return filter.blocked.matchesDeviceFilter(name) != filter.whitelistMode
    }

    static func ncGetAll(url: URL, fromWidget: Bool = false) -> [Device] {
        let filter = nearcastFilter()
        let devices = readData(url: url)
        let now = Double(Date().timeIntervalSince1970)
        // The authenticated sender's cache filename is stable and hashed. Not
        // even identically named/numbered records from two Macs are aliases.
        let node = url.deletingPathExtension().lastPathComponent
        let scoped = devices.map { original -> Device in
            var device = original
            device.remoteNodeID = node
            device.upstreamBatterySource = original.batterySource
            device.batterySource = .nearcast
            return device
        }
        var list = scoped.filter {
            let visibleAt = max($0.lastSeenAt ?? $0.lastUpdate, $0.lastUpdate)
            return $0.lastUpdate <= now + 30 && visibleAt <= now + 30 && now - visibleAt < Double(filter.disappearTime) * 60
        }.filter { !isBlocked($0.deviceName, by: filter) }
        if let first = scoped.first, !list.contains(first), !list.isEmpty { list.insert(first, at: 0) }
        if let first = list.first, list.count == 1 && !first.hasBattery { return [] }
        return list
    }
    
    static func checkIfBlocked(name: String) -> Bool {
        #if DEBUG
        if DemoDevices.enabled { return !DemoDevices.names.contains(name) }
        #endif
        let whitelistMode = ud.bool(forKey: "whitelistMode")
        let blockedItems = (ud.object(forKey: "blockedDevices") as? [String]) ?? [String]()
        return blockedItems.matchesDeviceFilter(name) != whitelistMode
    }
}

#if DEBUG
/// Neutral devices for documentation screenshots, in Debug builds only (D-023).
/// Launch with `-demoDevices YES`: real devices are hidden, the Mac shows as "MacBook Pro",
/// and these devices are refreshed every minute so they never look offline. Their names must
/// differ from the real devices': the app indexes devices by name, so a real "iPhone" would
/// overwrite a demo "iPhone".
enum DemoDevices {
    static var enabled: Bool { UserDefaults.standard.bool(forKey: "demoDevices") }
    static let macName = "MacBook Pro"

    private static func devices() -> [Device] {
        let now = Date().timeIntervalSince1970
        let airPods = "AirPods Pro"
        return [
            Device(deviceID: "demo-iphone", deviceType: "iPhone", deviceName: "iPhone 16 Pro", deviceModel: "iPhone17,1", batteryLevel: 82, isCharging: 0, lastUpdate: now),
            Device(deviceID: "demo-watch", deviceType: "Watch", deviceName: "Apple Watch", deviceModel: "Watch7,1", batteryLevel: 64, isCharging: 0, parentName: "iPhone 16 Pro", lastUpdate: now),
            Device(deviceID: "demo-ipad", deviceType: "iPad", deviceName: "iPad Pro", deviceModel: "iPad16,3", batteryLevel: 57, isCharging: 1, lastUpdate: now),
            Device(deviceID: "demo-pencil", deviceType: "ApplePencil", deviceName: "Apple Pencil", deviceModel: "333", batteryLevel: 91, isCharging: 0, parentName: "iPad Pro", lastUpdate: now),
            Device(deviceID: "demo-airpods", deviceType: "ap_case", deviceName: airPods + " (Case)".local, deviceModel: "Airpods Pro 2", batteryLevel: 73, isCharging: 0, lastUpdate: now),
            Device(deviceID: "demo-airpods_All", deviceType: "ap_pod_all", deviceName: airPods + " 🄻🅁", deviceModel: "Airpods Pro 2", batteryLevel: 48, isCharging: 0, parentName: airPods + " (Case)".local, lastUpdate: now),
            Device(deviceID: "demo-keyboard", deviceType: "Keyboard", deviceName: "Magic Keyboard", batteryLevel: 36, isCharging: 0, lastUpdate: now),
            Device(deviceID: "demo-mouse", deviceType: "MMouse", deviceName: "Magic Mouse", batteryLevel: 18, isCharging: 0, lastUpdate: now),
        ]
    }

    static var names: [String] { devices().map { $0.deviceName } + [macName] }

    private static var timer: Timer?

    static func start() {
        guard enabled else { return }
        let refresh = { devices().forEach { AirBatteryModel.updateDevice($0) } }
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { _ in refresh() }
        Log.app.notice("Demo devices enabled")
    }
}
#endif

