import XCTest
@testable import AirBatteryCore

final class CommunityPortTests: XCTestCase {
    private let mouse = (id: "aa-bb-cc-dd-ee-01", name: "Mouse")
    private let key = (id: "AA:BB:CC:DD:EE:02", name: "Bob's Keyboard")
    private func parse(_ line: String, connected: [(id: String, name: String)]? = nil) -> HIDReading? {
        HIDReading.parse(line, connected: connected ?? [mouse, key])
    }

    func testMissingAddressRequiresUniqueConnectedName() {
        let report = #"{"name":"Mouse","level":43,"mac":""}"#
        XCTAssertEqual(parse(report)?.id, "AA:BB:CC:DD:EE:01")
        XCTAssertNil(parse(report, connected: [key]))
        XCTAssertNil(parse(report, connected: [mouse, (key.id, mouse.name)]))
        XCTAssertNil(parse(#"{"name":"Mouse","level":12,"mac":"AA:BB:CC:DD:EE:03"}"#))
        XCTAssertNil(parse(#"{"name":"Mouse","level":12,"mac":"<private>"}"#))
    }

    func testHIDZeroIsAReadingMissingIsNot() {
        let result = parse(#"{"mac":"AA:BB:CC:DD:EE:01","level":0,"status":"+","type":""}"#)
        XCTAssertEqual(result?.level, 0)
        XCTAssertEqual(result?.charging, true)
        XCTAssertEqual(result?.name, "Mouse")
        XCTAssertEqual(result?.type, "hid")
        for report in [#"{"name":"Mouse"}"#, #"{"name":"Mouse","level":false}"#,
                       #"{"name":"Mouse","level":101}"#, #"{"name":"Mouse","level":-1}"#,
                       #"{"name":"Mouse","level":null}"#, ""] {
            XCTAssertNil(parse(report))
        }
    }

    func testAllowOrBlockParentWithoutConflatingPins() {
        for suffix in DeviceIdentity.caseSuffixes + [" 🄻", " 🅁", " 🄻🅁"] {
            XCTAssertTrue(["My Pods"].matchesDeviceFilter("My Pods" + suffix))
            XCTAssertFalse(["My Pods"].containsDeviceName("My Pods" + suffix))
        }
        XCTAssertFalse(["My Pods 🄻"].matchesDeviceFilter("My Pods 🅁"))
        XCTAssertFalse(["My Pods"].matchesDeviceFilter("My Pods (Case) Plus"))
        XCTAssertTrue(["My Pods (Case)"].matchesDeviceFilter("My Pods (充电盒)"))
    }

    func testFallbackIDsIgnoreEmptyLinesAndChooseUSB() {
        let attached = BatteryParsing.attachedDevices(usb: "\n A\r\nA \n  ", network: "A\nB\nB\n ")
        XCTAssertEqual(attached.map(\.id), ["A", "B"])
        XCTAssertEqual(attached.map(\.network), [false, true])
    }

    func testAirPodsFlagsAndUnavailableByte() {
        XCTAssertEqual(BatteryParsing.earbud(125)?.level, 100)
        XCTAssertEqual(BatteryParsing.earbud(125)?.charging, 0)
        XCTAssertEqual(BatteryParsing.earbud(128 + 72)?.level, 72)
        XCTAssertEqual(BatteryParsing.earbud(128 + 72)?.charging, 1)
        XCTAssertNil(BatteryParsing.earbud(255))
    }
}

extension CommunityPortTests {
    func testLowAlertHysteresisChargingAndEligibility() {
        var policy = LowBatteryPolicy()
        func notify(_ value: Int, charging: Bool = false, allowed: Bool = true) -> Bool {
            policy.shouldAlert(id: "A", level: value, threshold: 20, charging: charging, eligible: allowed)
        }
        XCTAssertFalse(notify(0))
        XCTAssertFalse(notify(17, allowed: false))
        XCTAssertTrue(notify(20))
        XCTAssertFalse(notify(20))
        XCTAssertFalse(notify(25))
        XCTAssertFalse(notify(18))
        XCTAssertFalse(notify(26))
        XCTAssertTrue(notify(19))
        XCTAssertFalse(notify(19, charging: true))
        XCTAssertTrue(notify(19))
        XCTAssertTrue(policy.shouldAlert(id: "B", level: 10, threshold: 20, charging: false, eligible: true))
    }

    func testProbeWaitsForEveryServiceAndRead() {
        var probe = BatteryProbe()
        probe.discoveredServices(2, success: true)
        probe.discoveredCharacteristics(reads: 1, battery: false, success: true)
        probe.completedRead()
        XCTAssertFalse(probe.finished)
        probe.discoveredCharacteristics(reads: 1, battery: true, success: true)
        XCTAssertFalse(probe.finished)
        probe.completedRead()
        XCTAssertTrue(probe.finished)
        XCTAssertFalse(probe.confirmedNoBattery)
    }

    func testProbeNeverBlacklistsTimeoutOrDiscoveryError() {
        var probe = BatteryProbe()
        XCTAssertFalse(probe.confirmedNoBattery)
        probe.discoveredServices(1, success: true)
        XCTAssertFalse(probe.confirmedNoBattery)
        probe.discoveredCharacteristics(reads: 0, battery: false, success: false)
        XCTAssertTrue(probe.finished)
        XCTAssertFalse(probe.confirmedNoBattery)
        var empty = BatteryProbe()
        empty.discoveredServices(0, success: true)
        XCTAssertTrue(empty.confirmedNoBattery)
        var infoOnly = BatteryProbe()
        infoOnly.discoveredServices(1, success: true)
        infoOnly.discoveredCharacteristics(reads: 1, battery: false, success: true)
        infoOnly.completedRead()
        XCTAssertTrue(infoOnly.confirmedNoBattery)
    }
}
