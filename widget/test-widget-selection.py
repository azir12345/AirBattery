#!/usr/bin/env python3
"""Run the pure widget-selection fixtures; no app, device data, or WidgetKit needed."""
from pathlib import Path
from subprocess import run
from tempfile import TemporaryDirectory

source = Path(__file__).with_name("AppIntent.swift").read_text()
assert "// BEGIN WidgetSelection" in source, "widget-selection implementation missing"
projection = source.split("// BEGIN WidgetSelection\n", 1)[1].split("// END WidgetSelection", 1)[0]
telemetry = Path(__file__).resolve().parents[1].joinpath("Shared/Core/BatteryTelemetry.swift").read_text()
view_source = Path(__file__).with_name("BatteryWidget.swift").read_text()
glyph = "func widgetPowerGlyph(" + view_source.split("func widgetPowerGlyph(", 1)[1].split("struct WidgetPowerGlyph:", 1)[0]

fixtures = r'''
import Foundation

struct Device {
    var stableIdentity: String
    var deviceName = "Same name"
    var deviceType: String
    var deviceID = "local"
    var remoteNodeID: String? = nil
    var batteryLevel: Int
    var hasBattery = true
    var lastUpdate: TimeInterval = 900
    var batterySource: BatterySource? = nil
    var testPowerState: DevicePowerState = .unknown
    func powerState(at now: TimeInterval) -> DevicePowerState { testPowerState }
}

'''
checks = r'''
let local = Device(stableIdentity: "local-key", deviceType: "iPhone", batteryLevel: 71)
let mac = Device(stableIdentity: "this-mac", deviceType: "macbook", deviceID: "@MacInternalBattery", batteryLevel: 22)
let remote = Device(stableIdentity: "peer:key", deviceType: "iPhone", remoteNodeID: "peer", batteryLevel: 18)
let accessory = Device(stableIdentity: "pencil", deviceType: "ApplePencil", batteryLevel: 74)
let stale = Device(stableIdentity: "stale", deviceType: "iPad", batteryLevel: 1, lastUpdate: 100)
let remoteMac = Device(stableIdentity: "peer:mac", deviceType: "macbook", deviceID: "@MacInternalBattery", remoteNodeID: "peer", batteryLevel: 32)
let invalid = Device(stableIdentity: "invalid", deviceType: "Mouse", batteryLevel: -1)
let noBattery = Device(stableIdentity: "wire", deviceType: "Keyboard", batteryLevel: 0, hasBattery: false)
let data = [mac, local, remoteMac, remote, stale, accessory, invalid, noBattery, local]
let now = Date(timeIntervalSince1970: 1000)
func select(_ group: WidgetSelection.Group = .all, _ order: WidgetSelection.Order = .recommended,
            _ ids: Set<String> = [], hideMac: Bool = false) -> [String] {
    WidgetSelection(group: group, order: order, selectedIDs: ids, hideThisMac: hideMac)
        .project(data, at: now).map(\.stableIdentity)
}
precondition(select() == ["this-mac", "local-key", "peer:mac", "peer:key", "stale", "pencil", "invalid", "wire"])
precondition(select(.mobile) == ["local-key", "peer:key", "stale"])
precondition(select(.accessories) == ["pencil", "invalid", "wire"])
precondition(select(.selected, .recommended, ["peer:key"]) == ["peer:key"])
precondition(select(.selected).isEmpty)
precondition(select(.selected, .recommended, ["unknown-id"]).isEmpty)
precondition(select(.all, .lowest) == ["peer:key", "this-mac", "peer:mac", "local-key", "pencil", "stale", "invalid", "wire"])
precondition(select(hideMac: true) == ["local-key", "peer:mac", "peer:key", "stale", "pencil", "invalid", "wire"])
precondition(WidgetSelection.readingQuality(local, at: now) == .fresh)
precondition(WidgetSelection.readingQuality(stale, at: now) == .stale)
precondition(WidgetSelection.readingQuality(invalid, at: now) == .unavailable)
precondition(WidgetSelection.readingQuality(noBattery, at: now) == .unavailable)
var powered = local
precondition(widgetPowerGlyph(powered, at: now) == nil)
powered.testPowerState = .unplugged
precondition(widgetPowerGlyph(powered, at: now) == nil)
powered.testPowerState = .pluggedIn
precondition(widgetPowerGlyph(powered, at: now) == "plug")
powered.batterySource = .kdeConnect
precondition(widgetPowerGlyph(powered, at: now) == "bolt")
powered.testPowerState = .unplugged
precondition(widgetPowerGlyph(powered, at: now) == nil)
powered.batterySource = nil
powered.testPowerState = .charging
precondition(widgetPowerGlyph(powered, at: now) == "bolt")
powered.hasBattery = false
precondition(widgetPowerGlyph(powered, at: now) == nil)
print("Widget selection and power-glyph fixtures passed")
'''

with TemporaryDirectory(prefix="airbattery-widget-fixtures-") as temp:
    path = Path(temp) / "fixtures.swift"
    path.write_text(telemetry + fixtures + projection + glyph + checks)
    run(["swift", str(path)], check=True)
