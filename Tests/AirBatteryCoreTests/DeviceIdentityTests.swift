import XCTest
@testable import AirBatteryCore

final class DeviceIdentityTests: XCTestCase {
    func testCaseSuffixMatchesInEveryLanguage() {
        XCTAssertEqual(DeviceIdentity.canonicalName("AirPods Pro (boîtier)"), "AirPods Pro (Case)")
        XCTAssertEqual(DeviceIdentity.canonicalName("AirPods Pro (充电盒)"), "AirPods Pro (Case)")
        XCTAssertEqual(DeviceIdentity.canonicalName("AirPods Pro (充電盒)"), "AirPods Pro (Case)")
        XCTAssertEqual(DeviceIdentity.canonicalName("AirPods Pro (Case)"), "AirPods Pro (Case)")
        XCTAssertTrue(DeviceIdentity.sameName("AirPods Pro de Côme (Case)", "AirPods Pro de Côme (boîtier)"))
        XCTAssertFalse(DeviceIdentity.sameName("AirPods Pro (Case)", "AirPods Pro"))
        // A name merely containing the word is left alone
        XCTAssertEqual(DeviceIdentity.canonicalName("Case (boîtier) speaker"), "Case (boîtier) speaker")
    }

    func testListsMatchAcrossLanguages() {
        let pinned = ["AirPods Pro (Case)", "MX Anywhere 3"]
        XCTAssertTrue(pinned.containsDeviceName("AirPods Pro (boîtier)"))
        XCTAssertTrue(pinned.containsDeviceName("MX Anywhere 3"))
        XCTAssertFalse(pinned.containsDeviceName("MX Master 3"))
    }

    func testBluetoothAddressesAreNormalized() {
        XCTAssertEqual(DeviceIdentity.normalizedID("cb-ba-78-2d-7a-5d"), "CB:BA:78:2D:7A:5D")
        XCTAssertEqual(DeviceIdentity.normalizedID("CB:BA:78:2D:7A:5D"), "CB:BA:78:2D:7A:5D")
        XCTAssertEqual(DeviceIdentity.normalizedID("254BF778-E969-8280-12A7-A11CA9D11204"), "254BF778-E969-8280-12A7-A11CA9D11204")
        XCTAssertEqual(DeviceIdentity.normalizedID("@MacInternalBattery"), "@MacInternalBattery")
    }

    func testUDIDs() {
        XCTAssertTrue(DeviceIdentity.isUDID("00008160-0004683222A00036"))
        XCTAssertTrue(DeviceIdentity.isUDID(String(repeating: "a1", count: 20)))
        XCTAssertFalse(DeviceIdentity.isUDID("254BF778-E969-8280-12A7-A11CA9D11204"))
        XCTAssertFalse(DeviceIdentity.isUDID("CB:BA:78:2D:7A:5D"))
    }

    func testSameIDWinsEvenIfRenamed() {
        let records = [(id: "00008160-0004683222A00036", name: "iPhone")]
        XCTAssertEqual(DeviceIdentity.matchIndex(id: "00008160-0004683222A00036", name: "iPhone de Côme", in: records), 0)
    }

    func testAddressFormatsAreOneDevice() {
        let records = [(id: "cb-ba-78-2d-7a-5d", name: "MX Anywhere 3")]
        XCTAssertEqual(DeviceIdentity.matchIndex(id: "CB:BA:78:2D:7A:5D", name: "MX", in: records), 0)
    }

    func testUnverifiedAliasesDoNotMergeEvenIfNamesMatch() {
        let records = [(id: "00008160-0004683222A00036", name: "iPhone")]
        XCTAssertNil(DeviceIdentity.matchIndex(id: "C0FFEE00-0000-0000-0000-000000000001", name: "iPhone", in: records))
        XCTAssertNil(DeviceIdentity.matchIndex(id: "", name: "iPhone", in: records))
        let airPods = [(id: "9D7BF48C-5B6C-F788-4E71-D5A37654BDB4", name: "AirPods Pro (Case)")]
        XCTAssertNil(DeviceIdentity.matchIndex(id: "OTHER", name: "AirPods Pro (boîtier)", in: airPods))
    }

    func testTrustedSameUDIDOrUUIDWinsAcrossCaseAndTransport() {
        let id = "00008160-0004683222a00036"
        XCTAssertEqual(DeviceIdentity.matchIndex(id: id.uppercased(), name: "renamed", in: [(id, "original")]), 0)
        let uuid = "254bf778-e969-8280-12a7-a11ca9d11204"
        XCTAssertEqual(DeviceIdentity.matchIndex(id: uuid.uppercased(), name: "renamed", in: [(uuid, "original")]), 0)
    }

    func testStableKeysNamespaceRemoteNodesAndKeepLocalDistinct() {
        let id = "@MacInternalBattery"
        let key = DeviceIdentity.stableKey(id: id, name: "Mac", node: "node-a")
        XCTAssertEqual(key.count, 64)
        XCTAssertFalse(key.contains(id))
        XCTAssertNotEqual(DeviceIdentity.stableKey(id: id, name: "Mac", node: "node-a"),
                          DeviceIdentity.stableKey(id: id, name: "Mac", node: "node-b"))
        XCTAssertNotEqual(DeviceIdentity.stableKey(id: id, name: "Mac", node: nil),
                          DeviceIdentity.stableKey(id: id, name: "Mac", node: "node-a"))
    }

    func testTwoIPhonesWithTheSameNameStayTwoDevices() {
        let records = [(id: "00008160-0004683222A00036", name: "iPhone")]
        XCTAssertNil(DeviceIdentity.matchIndex(id: "00008150-000A1B2C3D4E5F60", name: "iPhone", in: records))
    }

    func testNewDevice() {
        let records = [(id: "@MacInternalBattery", name: "MacBook Pro")]
        XCTAssertNil(DeviceIdentity.matchIndex(id: "254BF778-E969-8280-12A7-A11CA9D11204", name: "MX Anywhere 3", in: records))
        XCTAssertNil(DeviceIdentity.matchIndex(id: "x", name: "y", in: []))
    }
}

final class BatteryParsingTests: XCTestCase {
    func testIdeviceinfoOutput() {
        let output = ["BatteryCurrentCapacity: 85", "BatteryIsCharging: true", "ExternalChargeCapable: true"]
        let result = BatteryParsing.ideviceBattery(output)
        XCTAssertEqual(result?.level, 85)
        XCTAssertEqual(result?.charging, true)
        XCTAssertEqual(result?.state, 1)
    }

    func testPluggedInBeforeCharging() {
        let pluggedIn = ["BatteryCurrentCapacity: 85", "BatteryIsCharging: false", "ExternalConnected: true"]
        XCTAssertEqual(BatteryParsing.ideviceBattery(pluggedIn)?.state, 5)
        let unplugged = ["BatteryCurrentCapacity: 85", "BatteryIsCharging: false", "ExternalConnected: false"]
        XCTAssertEqual(BatteryParsing.ideviceBattery(unplugged)?.state, 0)
        // comptest (Watch) may not report ExternalConnected
        XCTAssertEqual(BatteryParsing.ideviceBattery(["BatteryCurrentCapacity: 50", "BatteryIsCharging: false"])?.power, .unknown)
    }

    func testLevelIsClamped() {
        XCTAssertEqual(BatteryParsing.ideviceBattery(["BatteryCurrentCapacity: 125", "BatteryIsCharging: false"])?.level, 100)
        XCTAssertEqual(BatteryParsing.ideviceBattery(["BatteryCurrentCapacity: -3", "BatteryIsCharging: false"])?.level, 0)
    }

    func testMalformedOutputGivesNil() {
        XCTAssertNil(BatteryParsing.ideviceBattery([]))
        XCTAssertEqual(BatteryParsing.ideviceBattery(["BatteryCurrentCapacity: 85"])?.power, .unknown)
        XCTAssertEqual(BatteryParsing.ideviceBattery(["BatteryCurrentCapacity: 85", "ExternalChargeCapable: true"])?.power, .unknown)
        XCTAssertEqual(BatteryParsing.ideviceBattery(["BatteryCurrentCapacity: 85", "ExternalConnected: true"])?.power, .pluggedIn)
        XCTAssertNil(BatteryParsing.ideviceBattery(["BatteryCurrentCapacity: lots", "BatteryIsCharging: true"]))
        XCTAssertNil(BatteryParsing.ideviceBattery(["ERROR: Could not connect to lockdownd, error code -17"]))
    }
}

final class DeviceReadingVisibilityTests: XCTestCase {
    private let now: TimeInterval = 1_000
    private let direct = "00008160-0004683222A00036"
    private let otherDirect = "00008150-000A1B2C3D4E5F60"
    private let old = "C0FFEE00-0000-0000-0000-000000000001"
    private let new = "C0FFEE00-0000-0000-0000-000000000002"

    private func phone(_ id: String, _ source: BatterySource, name: String = "Sample’s phone",
                       type: String = "iPhone", model: String? = "iPhone16,2", level: Int = 73,
                       age: Double = 40, node: String? = nil) -> DeviceIdentity.DisplayReading {
        .init(id: id, name: name, type: type, model: model, source: source, level: level,
              observedAt: now - age, node: node, parentID: nil)
    }

    private func pods(_ id: String, age: Double, name: String = "Sample’s AirPods Pro",
                      roles: [String] = ["ap_pod_all"], hasParents: Bool = true,
                      level: Int = 100, node: String? = nil) -> [DeviceIdentity.DisplayReading] {
        [.init(id: id, name: name + " (充電盒)", type: "ap_case", model: "Airpods Pro 2",
               source: .bluetooth, level: 100, observedAt: now - age, node: node, parentID: nil)]
        + roles.enumerated().map { index, role in
            .init(id: id + "_\(index)", name: name, type: role, model: "Airpods Pro 2",
                  source: .bluetooth, level: level, observedAt: now - age, node: node,
                  parentID: hasParents ? id : nil)
        }
    }

    func testOneCorroboratedLocalPhonePrefersDirectReadingIndependentlyOfOrder() {
        let viaWiFi = phone(direct, .wifi)
        let overBluetooth = phone(old, .bluetooth, level: 72, age: 10)
        XCTAssertEqual(DeviceIdentity.visibleReadingIndices([viaWiFi, overBluetooth], at: now), [0])
        XCTAssertEqual(DeviceIdentity.visibleReadingIndices([overBluetooth, viaWiFi], at: now), [1])
    }

    func testIPadCanAlsoPreferUSB() {
        let usb = phone(direct, .usb, name: "Sample iPad", type: "iPad", model: "iPad13,8")
        let ble = phone(old, .bluetooth, name: "Sample iPad", type: "iPad", model: "iPad13,8")
        XCTAssertEqual(DeviceIdentity.visibleReadingIndices([usb, ble], at: now), [0])
    }

    func testFreshNewerBLEWinsWhenCorroboratedDirectReadingAgesOut() {
        let stale = phone(direct, .wifi, age: 121)
        let fresh = phone(old, .bluetooth, age: 45)
        XCTAssertEqual(DeviceIdentity.visibleReadingIndices([stale, fresh], at: now), [1])
        XCTAssertEqual(DeviceIdentity.visibleReadingIndices([fresh, stale], at: now), [0])
        let olderBLE = phone(old, .bluetooth, age: 140)
        XCTAssertEqual(DeviceIdentity.visibleReadingIndices([stale, olderBLE], at: now), [0, 1])
    }

    func testPhoneDoesNotFoldUncorroboratedOrAmbiguousReadings() {
        let viaWiFi = phone(direct, .wifi)
        let ble = phone(old, .bluetooth)
        let others = [
            phone(old, .bluetooth, model: "iPhone15,2"),
            phone(old, .bluetooth, model: nil),
            phone(old, .bluetooth, level: 75),
            phone(old, .bluetooth, age: 131),
            phone(old, .bluetooth, node: "another-Mac"),
            phone(old, .bluetooth, name: "Other phone"),
            phone(otherDirect, .usb)
        ]
        for other in others {
            XCTAssertEqual(DeviceIdentity.visibleReadingIndices([viaWiFi, other], at: now), [0, 1])
        }
        XCTAssertEqual(DeviceIdentity.visibleReadingIndices([viaWiFi, ble, phone(otherDirect, .usb)], at: now), [0, 1, 2])
        XCTAssertEqual(DeviceIdentity.visibleReadingIndices([viaWiFi, ble, phone(new, .bluetooth)], at: now), [0, 1, 2])
        XCTAssertEqual(DeviceIdentity.visibleReadingIndices([phone(direct, .wifi, name: "iPhone"),
                                                           phone(old, .bluetooth, name: "iPhone")], at: now), [0, 1])
    }

    func testIPadShowsOnlyNewerSourceWhenAnEqualOldReadingLingers() {
        let wifi = phone(direct, .wifi, name: "Sample’s_iPad_13,8", type: "iPad", model: "iPad13,8",
                         level: 80, age: 58)
        let staleBLE = phone(old, .bluetooth, name: "Sample’s_iPad_13,8", type: "iPad", model: "iPad13,8",
                             level: 80, age: 433)
        XCTAssertEqual(DeviceIdentity.visibleReadingIndices([wifi, staleBLE], at: now), [0])
        let ble = phone(old, .bluetooth, level: 76, age: 140)
        let staleWiFi = phone(direct, .wifi, level: 76, age: 433)
        XCTAssertEqual(DeviceIdentity.visibleReadingIndices([staleWiFi, ble], at: now), [1])
        let otherUDID = phone(otherDirect, .wifi, level: 76, age: 400)
        XCTAssertEqual(DeviceIdentity.visibleReadingIndices([staleWiFi, ble, otherUDID], at: now), [0, 1, 2])
        let differentLevel = phone(direct, .wifi, level: 75, age: 433)
        XCTAssertEqual(DeviceIdentity.visibleReadingIndices([differentLevel, ble], at: now), [0, 1])
    }

    func testSpecificKeyboardUsesRecentBLEObservationWhenOldUUIDLingers() {
        func keyboard(_ id: String, _ age: Double, name: String = "Example 100 LP-1",
                      model: String? = nil, level: Int = 69, node: String? = nil) -> DeviceIdentity.DisplayReading {
            phone(id, .bluetooth, name: name, type: "Keyboard", model: model, level: level, age: age, node: node)
        }
        let current = keyboard(new, 73)
        let previous = keyboard(old, 313)
        XCTAssertEqual(DeviceIdentity.visibleReadingIndices([previous, current], at: now), [1])
        XCTAssertEqual(DeviceIdentity.visibleReadingIndices([current, previous], at: now), [0])
        for other in [keyboard(old, 175), keyboard(old, 313, level: 68), keyboard(old, 313, model: "Another"),
                      keyboard(old, 313, node: "another-Mac"), keyboard(old, 313, name: "Example 200 LP-1")] {
            XCTAssertEqual(DeviceIdentity.visibleReadingIndices([current, other], at: now), [0, 1])
        }
        XCTAssertEqual(DeviceIdentity.visibleReadingIndices([keyboard(new, 73, name: "Keyboard"),
                                                           keyboard(old, 313, name: "Keyboard")], at: now), [0, 1])
        let third = keyboard("C0FFEE00-0000-0000-0000-000000000003", 520)
        XCTAssertEqual(DeviceIdentity.visibleReadingIndices([current, previous, third], at: now), [0, 1, 2])
    }

    func testIdleAirPodsGroupIsFoldedOnlyAsAWhole() {
        let newer = pods(new, age: 43)
        let older = pods(old, age: 283)
        XCTAssertEqual(DeviceIdentity.visibleReadingIndices(older + newer, at: now), [2, 3])
        XCTAssertEqual(DeviceIdentity.visibleReadingIndices(newer + older, at: now), [0, 1])
    }

    func testOlderAirPodsGroupStaysHiddenForTheActiveSnapshot() {
        let newer = pods(new, age: 301)
        let older = pods(old, age: 550)
        XCTAssertEqual(DeviceIdentity.visibleReadingIndices(older + newer, at: now), [2, 3])
    }

    func testIndependentOrIncomparableAirPodsGroupsRemainVisible() {
        let newer = pods(new, age: 43)
        let alternatives = [
            pods(old, age: 125), // Two recently updating groups
            pods(old, age: 283, hasParents: false),
            pods(old, age: 283, level: 99), // Distinct battery evidence
            pods(old, age: 283, name: "Another pair"),
            pods(old, age: 283, node: "another-Mac"),
            pods(old, age: 283, roles: ["ap_pod_left", "ap_pod_right"]),
            pods(old, age: 283, roles: ["ap_pod_all", "ap_pod_all"]),
            pods(old, age: 283, roles: []) // No corroborating linked earbuds
        ]
        for other in alternatives {
            let readings = newer + other
            XCTAssertEqual(DeviceIdentity.visibleReadingIndices(readings, at: now), Set(readings.indices))
        }
        let ambiguous = newer + pods(old, age: 283) + pods(otherDirect, age: 600)
        XCTAssertEqual(DeviceIdentity.visibleReadingIndices(ambiguous, at: now), Set(ambiguous.indices))
        let generic = pods(new, age: 43, name: "AirPods Pro") + pods(old, age: 283, name: "AirPods Pro")
        XCTAssertEqual(DeviceIdentity.visibleReadingIndices(generic, at: now), Set(generic.indices))
    }
}
