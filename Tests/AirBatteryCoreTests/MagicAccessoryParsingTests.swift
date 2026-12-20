import XCTest
@testable import AirBatteryCore

final class MagicAccessoryParsingTests: XCTestCase {
    func testCurrentMagicAccessoryFlagsMapToCharging() {
        XCTAssertEqual(BatteryParsing.magicAccessoryState(1), 1)
        XCTAssertEqual(BatteryParsing.magicAccessoryState(3), 1)
    }

    func testNonChargingMagicAccessoryFlagsMapToNotCharging() {
        XCTAssertEqual(BatteryParsing.magicAccessoryState(0), 0)
        XCTAssertEqual(BatteryParsing.magicAccessoryState(4), 0)
    }
}
