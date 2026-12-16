//
//  BTDBattery.swift
//  AirBattery
//
//  Created by apple on 2024/6/23.
//

import SwiftUI
import Foundation
import IOBluetooth

class BTDBattery {
    var scanTimer: Timer?
    @AppStorage("readBTHID") var readBTHID = true
    
    func startScan() {
        let interval = TimeInterval(59 * updateInterval)
        scanTimer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in self?.scanDevices() }
        Log.bluetooth.notice("Start scanning Bluetooth HID devices")
        scanDevices(longScan: true)
    }
    
    @objc func scanDevices(longScan: Bool = false) {
        guard readBTHID else { return }
        Thread.detachNewThread {
            if longScan {
                let script = Bundle.main.resourcePath! + "/logReader.sh"
                BTDBattery.applyLog(process(path: "/bin/bash", arguments: [script, "mac", "2h"], timeout: 25))
            }
            AirBatteryModel.touchConnectedHID(Set(BTDBattery.connectedDevices().map(\.id)))
        }
    }

    private static func connectedDevices() -> [(id: String, name: String)] {
        onMainThread {
            guard let devices = IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice] else { return [] }
            return devices.compactMap {
                guard $0.isConnected(), let address = $0.addressString, !address.isEmpty else { return nil }
                return (DeviceIdentity.normalizedID(address), $0.name ?? "")
            }
        }
    }

    /// Snapshot once per batch, not once per line. Use the last event for
    /// each address, even if its advertised name changed during this scan.
    static func applyLog(_ output: String?) {
        guard let output, !output.isEmpty else { return }
        let connected = connectedDevices()
        let parent = ud.string(forKey: "deviceName") ?? "Mac"
        let local = DateFormatter()
        local.locale = Locale(identifier: "en_US_POSIX")
        local.dateFormat = "yyyy-MM-dd'T'HH:mm:ss.SSS"
        var seen = Set<String>()
        var readings: [HIDReading] = []
        for line in output.split(separator: "\n").reversed() {
            guard let row = HIDReading.parse(String(line), connected: connected),
                  seen.insert(row.id).inserted else { continue }
            readings.append(row)
        }
        for row in readings.reversed() {
            guard let stamp = isoFormatter.date(from: row.timestamp) ?? local.date(from: row.timestamp) else { continue }
            let now = Date().timeIntervalSince1970
            let observedAt = stamp.timeIntervalSince1970
            var device = Device(deviceID: row.id, deviceType: row.type, deviceName: row.name,
                batteryLevel: row.level, isCharging: row.charging ? 1 : 0, parentName: parent,
                lastUpdate: observedAt, realUpdate: observedAt, batterySource: .bluetoothHID, lastSeenAt: now)
            if row.charging { device.recordPower(.charging) }
            AirBatteryModel.updateDevice(device)
        }
    }
}

// Serialized incremental log reader for Enhanced HID scans
class LogReader {
    static let shared = LogReader()

    @AppStorage("readBTHID") var readBTHID = true
    @AppStorage("logReaderLastTS") var lastTS: String = ""   // e.g. "2025-07-01 12:34:56+0000"

    private var isRunning = false
    private var queued = false
    private let lock = NSLock()
    private let fmt: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        // The format `log show --start` accepts: no space before the time zone. With one, every
        // incremental read failed ("Failed conversion … using format '%Y-%m-%d %H:%M:%S%z'").
        // A value saved in the old format no longer parses, and the next run uses a window.
        f.dateFormat = "yyyy-MM-dd HH:mm:ssZ"
        return f
    }()

    enum Trigger { case bootstrap, wake, connect }

    func run(_ trigger: Trigger) {
        guard readBTHID else { return }
        lock.lock()
        if isRunning { queued = true; lock.unlock(); return }
        isRunning = true
        lock.unlock()

        // The start time is an argument: an environment variable (setenv) was process-wide,
        // raced with other threads launching tools, and leaked into BTDBattery's own runs.
        let args: [String]
        if let start = computeStart(trigger) {
            args = ["\(Bundle.main.resourcePath!)/logReader.sh", "mac", "10m", start]
        } else {
            let win = (trigger == .bootstrap) ? "20m" : (trigger == .wake ? "3m" : "2m")
            args = ["\(Bundle.main.resourcePath!)/logReader.sh", "mac", win]
        }

        let out = process(path: "/bin/bash", arguments: args, timeout: 5)
        BTDBattery.applyLog(out)
        advanceLastTS()

        lock.lock()
        isRunning = false
        let again = queued
        queued = false
        lock.unlock()

        if again {
            DispatchQueue.global().asyncAfter(deadline: .now() + 0.8) { self.run(.wake) }
        }
    }

    private func computeStart(_ trigger: Trigger) -> String? {
        if lastTS.isEmpty {
            let t = Date(timeIntervalSinceNow: -20*60)
            return fmt.string(from: t)
        }
        if let prev = fmt.date(from: lastTS) {
            // After a long sleep, the previous run can be hours old: reading all those logs
            // took seconds of CPU and the 5 s timeout cut it short anyway. 10 minutes at most.
            let oldest = Date(timeIntervalSinceNow: -10 * 60)
            return fmt.string(from: max(prev.addingTimeInterval(-2), oldest))
        }
        return nil
    }

    private func advanceLastTS() {
        lastTS = fmt.string(from: Date().addingTimeInterval(-2))
    }
}
