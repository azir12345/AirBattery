import Foundation
import XCTest
@testable import AirBatteryCore

final class BatteryTelemetryTests: XCTestCase {
    func testPercentageOnlyDoesNotRenewEarlierAuthoritativePower() {
        let older = DevicePowerReading(state: .pluggedIn, observedAt: 100, validFor: 120)
        let unknown = DevicePowerReading(state: .unknown, observedAt: 200, validFor: 0)
        let merged = DevicePowerReading.merge(previous: older, incoming: unknown, at: 200)
        XCTAssertEqual(merged, older)
        XCTAssertEqual(merged?.state(at: 219), .pluggedIn)
        XCTAssertEqual(merged?.state(at: 220), .unknown)
    }

    func testNewAuthoritativeUnpluggedReplacesPlugAndOldEventsCannotRevertIt() {
        let older = DevicePowerReading(state: .pluggedIn, observedAt: 100, validFor: 120)
        let unplugged = DevicePowerReading(state: .unplugged, observedAt: 130, validFor: 120)
        XCTAssertEqual(DevicePowerReading.merge(previous: older, incoming: unplugged, at: 130), unplugged)
        XCTAssertEqual(DevicePowerReading.merge(previous: unplugged, incoming: older, at: 135), unplugged)
    }

    func testUnobservedOrFarFutureStateIsNeverTakenAsFact() {
        let future = DevicePowerReading(state: .charging, observedAt: 900, validFor: 120)
        XCTAssertEqual(future.state(at: 100), .unknown)
        XCTAssertNil(DevicePowerReading.merge(previous: nil, incoming: nil, at: 100))
    }

    func testExplicitNotChargingClearsBoltButDoesNotClaimUnplugged() {
        let charging = DevicePowerReading(state: .charging, observedAt: 100, validFor: 120)
        let plugged = DevicePowerReading(state: .pluggedIn, observedAt: 100, validFor: 120)
        let activeFlagOnly = DevicePowerReading(state: .unknown, observedAt: 130, validFor: 120, reportsNotCharging: true)
        XCTAssertEqual(DevicePowerReading.merge(previous: charging, incoming: activeFlagOnly, at: 130), activeFlagOnly)
        XCTAssertEqual(DevicePowerReading.merge(previous: plugged, incoming: activeFlagOnly, at: 130), plugged)
        XCTAssertEqual(activeFlagOnly.state(at: 131), .unknown)
    }

    func testOptionalFieldsDecodeOldCacheAndNewSampleRoundTrips() throws {
        struct CacheRecord: Codable {
            let batteryLevel: Int
            let batterySource: BatterySource?
            let powerReading: DevicePowerReading?
        }
        let legacy = try JSONDecoder().decode(CacheRecord.self, from: Data(#"{"batteryLevel":80}"#.utf8))
        XCTAssertEqual(legacy.batteryLevel, 80)
        XCTAssertNil(legacy.batterySource)
        XCTAssertNil(legacy.powerReading)
        let sample = CacheRecord(batteryLevel: 75, batterySource: .wifi,
                                 powerReading: .init(state: .pluggedIn, observedAt: 123, validFor: 120))
        let actual = try JSONDecoder().decode(CacheRecord.self, from: JSONEncoder().encode(sample))
        XCTAssertEqual(actual.batterySource, .wifi)
        XCTAssertEqual(actual.powerReading, sample.powerReading)
    }
}

extension BatteryTelemetryTests {
    func testWidgetChangeRequestsAreCoalescedAndTrailingEdgeIsDelivered() {
        var gate = WidgetChangeGate()
        XCTAssertEqual(gate.delayForChange(at: 100), 0.75)
        XCTAssertNil(gate.delayForChange(at: 100.2))
        gate.didDeliver(at: 101)
        XCTAssertEqual(gate.delayForChange(at: 102), 14)
        XCTAssertNil(gate.delayForChange(at: 110))
        gate.didDeliver(at: 116)
        XCTAssertEqual(gate.delayForChange(at: 160), 0.75)
    }
}
