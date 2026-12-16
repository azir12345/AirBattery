//
//  Support.swift
//  AirBattery
//
//  Created by apple on 2024/2/9.
//
import SwiftUI
import CryptoKit
import SystemConfiguration
import UserNotifications

let widgetInterval = ud.integer(forKey: "widgetInterval")
let updateInterval = ud.integer(forKey: "updateInterval")

// UI timers. A tolerance lets macOS group their wakeups with other work.
let mainTimer = Timer.publish(every: 1, tolerance: 0.1, on: .main, in: .common).autoconnect()
let dockTimer = Timer.publish(every: 5, tolerance: 0.5, on: .main, in: .common).autoconnect()

let macID = getMacModelIdentifier()
let isoFormatter = ISO8601DateFormatter()
var lowPowerNoteDelay = [String: Double]()

extension String {
    var boolValue: Bool { return (self as NSString).boolValue }
    var local: String { return NSLocalizedString(self, comment: "") }
}

extension NSMenuItem {
    func performAction() {
        guard let menu else {
            return
        }
        menu.performActionForItem(at: menu.index(of: self))
    }
}

extension Data {
    struct HexEncodingOptions: OptionSet {
        let rawValue: Int
        static let upperCase = HexEncodingOptions(rawValue: 1 << 0)
    }

    func hexEncodedString(options: HexEncodingOptions = []) -> String {
        let format = options.contains(.upperCase) ? "%02hhX" : "%02hhx"
        return self.map { String(format: format, $0) }.joined()
    }
    
    func ascii() -> String? {
        var asciiString = ""
        for byte in self {
            asciiString.append(Character(UnicodeScalar(byte)))
        }
        return asciiString.replacingOccurrences(of: "\0", with: "")
    }
}

struct RectCorner: OptionSet {
    
    let rawValue: Int
        
    static let topLeft = RectCorner(rawValue: 1 << 0)
    static let topRight = RectCorner(rawValue: 1 << 1)
    static let bottomRight = RectCorner(rawValue: 1 << 2)
    static let bottomLeft = RectCorner(rawValue: 1 << 3)
    
    static let allCorners: RectCorner = [.topLeft, .topRight, .bottomLeft, .bottomRight]
}


struct RoundedCornersShape: Shape {
    
    var radius: CGFloat = .zero
    var corners: RectCorner = .allCorners

    func path(in rect: CGRect) -> Path {
        var path = Path()

        let p1 = CGPoint(x: rect.minX, y: corners.contains(.topLeft) ? rect.minY + radius  : rect.minY )
        let p2 = CGPoint(x: corners.contains(.topLeft) ? rect.minX + radius : rect.minX, y: rect.minY )

        let p3 = CGPoint(x: corners.contains(.topRight) ? rect.maxX - radius : rect.maxX, y: rect.minY )
        let p4 = CGPoint(x: rect.maxX, y: corners.contains(.topRight) ? rect.minY + radius  : rect.minY )

        let p5 = CGPoint(x: rect.maxX, y: corners.contains(.bottomRight) ? rect.maxY - radius : rect.maxY )
        let p6 = CGPoint(x: corners.contains(.bottomRight) ? rect.maxX - radius : rect.maxX, y: rect.maxY )

        let p7 = CGPoint(x: corners.contains(.bottomLeft) ? rect.minX + radius : rect.minX, y: rect.maxY )
        let p8 = CGPoint(x: rect.minX, y: corners.contains(.bottomLeft) ? rect.maxY - radius : rect.maxY )

        
        path.move(to: p1)
        path.addArc(tangent1End: CGPoint(x: rect.minX, y: rect.minY),
                    tangent2End: p2,
                    radius: radius)
        path.addLine(to: p3)
        path.addArc(tangent1End: CGPoint(x: rect.maxX, y: rect.minY),
                    tangent2End: p4,
                    radius: radius)
        path.addLine(to: p5)
        path.addArc(tangent1End: CGPoint(x: rect.maxX, y: rect.maxY),
                    tangent2End: p6,
                    radius: radius)
        path.addLine(to: p7)
        path.addArc(tangent1End: CGPoint(x: rect.minX, y: rect.maxY),
                    tangent2End: p8,
                    radius: radius)
        path.closeSubpath()

        return path
    }
}

/// Runs a tool and returns its standard output, or nil if it failed or printed nothing.
/// Every call has a timeout (20 s by default): a hung tool used to block its thread forever.
public func process(path: String, arguments: [String], timeout: Int = 20) -> String? {
    let task = Process()
    task.launchPath = path
    task.arguments = arguments
    // A pipe nobody reads blocks the tool once it fills (64 KB): discard error output
    task.standardError = FileHandle.nullDevice

    let outputPipe = Pipe()
    defer { outputPipe.fileHandleForReading.closeFile() }
    task.standardOutput = outputPipe

    if timeout > 0 {
        DispatchQueue.global().asyncAfter(deadline: .now() + .seconds(timeout)) {
            guard task.isRunning else { return }
            // Name the tool, or the script run by bash; never the arguments (device IDs)
            let tool = ((path.hasSuffix("/bash") ? arguments.first ?? path : path) as NSString).lastPathComponent
            Log.process.warning("\(tool, privacy: .public) timed out after \(timeout, privacy: .public) s")
            // Stop the children first: `log show` started by a script kept running, and kept
            // the output pipe open, after its bash was killed.
            terminateTree(task.processIdentifier, signal: SIGTERM)
            DispatchQueue.global().asyncAfter(deadline: .now() + .milliseconds(400)) {
                if task.isRunning { terminateTree(task.processIdentifier, signal: SIGKILL) }
            }
        }
    }

    do {
        try task.run()
    } catch let error {
        Log.process.error("Could not launch \((path as NSString).lastPathComponent, privacy: .public): \(error.localizedDescription, privacy: .public)")
        return nil
    }

    let outputData = outputPipe.fileHandleForReading.readDataToEndOfFile()
    let output = String(decoding: outputData, as: UTF8.self)

    if output.isEmpty { return nil }

    return output.trimmingCharacters(in: .newlines)
}

/// Sends `signal` to a process and all its descendants, children first.
private func terminateTree(_ pid: pid_t, signal: Int32) {
    let pgrep = Process()
    pgrep.launchPath = "/usr/bin/pgrep"
    pgrep.arguments = ["-P", String(pid)]
    pgrep.standardError = FileHandle.nullDevice
    let pipe = Pipe()
    pgrep.standardOutput = pipe
    if (try? pgrep.run()) != nil {
        let children = String(decoding: pipe.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        pgrep.waitUntilExit()
        for child in children.split(separator: "\n").compactMap({ pid_t($0) }) {
            terminateTree(child, signal: signal)
        }
    }
    kill(pid, signal)
}

func getMenuBarHeight() -> CGFloat {
    let mouseLocation = NSEvent.mouseLocation
    let screen = NSScreen.screens.first(where: { NSMouseInRect(mouseLocation, $0.frame, false) })
    if let screen = screen {
        return screen.frame.height - screen.visibleFrame.height - (screen.visibleFrame.origin.y - screen.frame.origin.y) - 1
    }
    return 0.0
}

func createAlert(level: NSAlert.Style = .warning, title: String, message: String, button1: String, button2: String = "") -> NSAlert {
    let alert = NSAlert()
    alert.messageText = title.local
    alert.informativeText = message.local
    alert.addButton(withTitle: button1.local)
    if button2 != "" { alert.addButton(withTitle: button2.local) }
    alert.alertStyle = level
    return alert
}

func registerNotificationCategory() {
    let delayAction = UNNotificationAction(
        identifier: "DELAY_30_MIN",
        title: "Snooze for 30 minutes".local,
        options: []
    )

    let category = UNNotificationCategory(
        identifier: "DELAY_CATEGORY",
        actions: [delayAction],
        intentIdentifiers: [],
        options: []
    )

    UNUserNotificationCenter.current().setNotificationCategories([category])
}

func createNotification(title: String, message: String, alertSound: Bool = true, interval: TimeInterval = 2, delay: Bool = false, info: String = "") {
    let content = UNMutableNotificationContent()
    content.title = title
    content.body = message
    content.sound = alertSound ? UNNotificationSound.default : nil
    if delay { content.categoryIdentifier = "DELAY_CATEGORY" }
    content.userInfo = ["customInfo": info]

    let trigger = UNTimeIntervalNotificationTrigger(timeInterval: interval, repeats: false)
    let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: trigger)

    UNUserNotificationCenter.current().add(request) { error in
        if let error = error {
            Log.app.error("Notification failed to send: \(error.localizedDescription, privacy: .public)")
        }
    }
}


func randomString(length: Int) -> String {
    let characters = Array("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789")
    var randomString = ""

    for _ in 0..<length {
        if let randomCharacter = characters.randomElement() {
            randomString.append(randomCharacter)
        }
    }
    return randomString
}

func getPowerState() -> iBattery {
    @AppStorage("machineType") var machineType = "mac"
    if !machineType.lowercased().contains("book") { return iBattery(hasBattery: false, isCharging: false, isCharged: false, acPowered: false, timeLeft: "", batteryLevel: 0) }
    let internalFinder = InternalFinder()
    if let internalBattery = internalFinder.getInternalBattery() {
        if let level = internalBattery.charge {
            var ib = iBattery(hasBattery: true, isCharging: internalBattery.isCharging ?? false, isCharged :internalBattery.isCharged ?? false, acPowered: internalBattery.acPowered ?? false, timeLeft: internalBattery.timeLeft, batteryLevel: Int(level))
            ib.observedAt = Date().timeIntervalSince1970
            if internalBattery.isCharging == true { ib.observedPower = .charging }
            else if internalBattery.acPowered == true { ib.observedPower = .pluggedIn }
            else if internalBattery.acPowered == false { ib.observedPower = .unplugged }
            if #available(macOS 12.0, *) { ib.lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled }
            return ib
        }
    }
    return iBattery(hasBattery: false, isCharging: false, isCharged: false, acPowered: false, timeLeft: "", batteryLevel: 0)
}

func getPowerColor(_ device: Device) -> String {
    if device.lowPower { return "my_yellow" }
    
    var colorName = "my_green"
    if device.batteryLevel <= 10 {
        colorName = "my_red"
    } else if device.batteryLevel <= 20 {
        colorName = "my_yellow"
    }
    return colorName
}

func getDarkMode() -> Bool {
    @AppStorage("appearance") var appearance = "auto"
    return (appearance == "auto") ? NSApp.effectiveAppearance == NSAppearance(named: .darkAqua) : appearance.boolValue
}

func ib2ab(_ ib: iBattery) -> Device {
    @AppStorage("machineType") var machineType = "mac"
    @AppStorage("deviceName") var deviceName = "Mac"
    var name = deviceName
    #if DEBUG
    if DemoDevices.enabled { name = DemoDevices.macName }
    #endif
    var device = Device(hasBattery: ib.hasBattery, deviceID: "@MacInternalBattery", deviceType: machineType, deviceName: name, deviceModel: macID, batteryLevel: ib.batteryLevel, isCharging: ib.isCharging ? 1 : 0, isCharged: ib.isCharged, acPowered: ib.acPowered, lowPower: ib.lowPower, lastUpdate: ib.observedAt, batterySource: .internalBattery)
    device.recordPower(ib.observedPower, validFor: 330)
    return device
}

func sliceList(data: [Device], length: Int, count: Int) -> [Device] {
    let totalLength = length * count
    if totalLength <= data.count { return Array(data[totalLength-length..<totalLength]) }
    var list: [Device]
    if totalLength - length > data.count {
        list = []
    } else {
        list = Array(data[totalLength-length..<data.count])
    }
    if list != [] { while list.count < length { list.append(Device(hasBattery: false, deviceID: "", deviceType: "blank", deviceName: "", batteryLevel: 0, isCharging: 0, lastUpdate: 0)) } }
    return list
}

func copyToClipboard(_ text: String) {
    let pasteboard = NSPasteboard.general
    pasteboard.clearContents()
    pasteboard.setString(text, forType: .string)
}

func getMacDeviceType() -> String {
    guard let result = process(path: "/usr/sbin/system_profiler", arguments: ["SPHardwareDataType", "-json"]) else { return "Mac" }
    if let json = try? JSONSerialization.jsonObject(with: Data(result.utf8), options: []) as? [String: Any],
       let SPHardwareDataTypeRaw = json["SPHardwareDataType"] as? [Any],
       let SPHardwareDataType = SPHardwareDataTypeRaw.first as? [String: Any],
       let model = SPHardwareDataType["machine_name"] as? String{
        return model.lowercased().replacingOccurrences(of: " ", with: "")
    }
    return "mac"
}

func getMacDeviceUUID() -> String? {
    let dev = IOServiceMatching("IOPlatformExpertDevice")
    let platformExpert: io_service_t = IOServiceGetMatchingService(kIOMasterPortDefault, dev)
    if platformExpert != 0 {
        if let serialNumberAsCFString = IORegistryEntryCreateCFProperty(platformExpert, kIOPlatformUUIDKey as CFString, kCFAllocatorDefault, 0)?.takeUnretainedValue() {
            IOObjectRelease(platformExpert)
            return serialNumberAsCFString as? String
        }
        IOObjectRelease(platformExpert)
    }
    return nil
}

func getMacModelIdentifier() -> String {
    var size = 0
    sysctlbyname("hw.model", nil, &size, nil, 0)
    var model = [CChar](repeating: 0,  count: Int(size))
    sysctlbyname("hw.model", &model, &size, nil, 0)
    if let modelString = String(validatingUTF8: model) {
        return modelString
    } else {
        return "unknow"
    }
}

func getMacDeviceName() -> String {
    @AppStorage("machineType") var machineType = "mac"
    var computerName: CFString?
    if let dynamicStore = SCDynamicStoreCreate(nil, "GetComputerName" as CFString, nil, nil) {
        computerName = SCDynamicStoreCopyComputerName(dynamicStore, nil) as CFString?
    }
    if let name = computerName as String? { return name }
    return machineType
}

func getFiles(withExtension fileExtension: String, in directory: URL) -> [URL] {
    do {
        let filesAndDirectories = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil, options: [])
        let filteredFiles = filesAndDirectories.filter { $0.pathExtension == fileExtension }
        return filteredFiles
    } catch {
        Log.data.error("Failed to list \(directory.path): \(String(describing: error), privacy: .public)")
        return []
    }
}

func getHeadphoneModel(_ model: String) -> String {
    switch model {
    case "2002":
        return "Airpods"
    case "200e":
        return "Airpods Pro"
    case "200a", "201f":
        ///200a: Lightning
        ///201f: USB-C
        return "Airpods Max"
    case "200f":
        return "Airpods 2"
    case "2013":
        return "Airpods 3"
    case "201b", "2019":
        // Model IDs are built with "%02x%02x", i.e. lowercase hex: "201B" never matched and
        // AirPods 4 ANC fell back to the generic icon (upstream #166).
        ///201b: ANC
        ///2019: no ANC
        return "Airpods 4"
    case "2014", "2024":
        ///2014: Lightning Case
        ///2024: USB-C Case
        return "Airpods Pro 2"
    case "2003":
        return "PowerBeats 3"
    case "200d":
        return "PowerBeats 4"
    case "200b":
        return "PowerBeats Pro"
    case "200c":
        return "Beats Solo Pro"
    case "2011":
        return "Beats Studio Buds"
    case "2010":
        return "Beats Flex"
    case "2005":
        return "BeatsX"
    case "2006":
        return "Beats Solo 3"
    case "2009":
        return "Beats Studio 3"
    case "2017":
        return "Beats Studio Pro"
    case "2012":
        return "Beats Fit Pro"
    case "2016":
        return "Beats Studio Buds+"
    default:
        return "Headphones"
    }
}

// NSCache is thread-safe; cache both hits and misses so widgets do not repeat the OS
// symbol lookup for every row. Never treat a bundled asset's name as proof it is a symbol.
private let deviceSymbolAvailability = NSCache<NSString, NSNumber>()

func resolvedDeviceIcon(_ device: Device) -> DeviceIconSource {
    DeviceIconCatalog.source(
        deviceType: device.deviceType, model: device.deviceModel, name: device.deviceName,
        supportsSymbol: { name in
            let key = name as NSString
            if let cached = deviceSymbolAvailability.object(forKey: key) {
                return cached.boolValue
            }
            let symbol = NSImage(systemSymbolName: name, accessibilityDescription: nil)
            deviceSymbolAvailability.setObject(NSNumber(value: symbol != nil), forKey: key)
            return symbol != nil
        },
        hasAsset: { NSImage(named: NSImage.Name($0)) != nil }
    )
}

func deviceIcon(_ device: Device) -> Image {
    resolvedDeviceIcon(device).image
}

extension DeviceIconSource {
    var image: Image {
        switch self {
        case .system(let name): return Image(systemName: name)
        case .asset(let name): return Image(name)
        }
    }

    var nsImage: NSImage? {
        switch self {
        case .system(let name): return NSImage(systemSymbolName: name, accessibilityDescription: nil)
        case .asset(let name): return NSImage(named: NSImage.Name(name))
        }
    }
}

/// Runs `work` on the main thread and returns its result. Never call it while holding a lock
/// the main thread may wait for.
func onMainThread<T>(_ work: () -> T) -> T {
    if Thread.isMainThread { return work() }
    return DispatchQueue.main.sync(execute: work)
}

