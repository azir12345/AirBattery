import XCTest
@testable import AirBatteryCore

final class MagicAccessoryParsingTests: XCTestCase {
    func testMagicAccessoryFlagsOnlyOneMeansCharging() {
        XCTAssertEqual(BatteryParsing.magicAccessoryState(1), 1)
        XCTAssertEqual(BatteryParsing.magicAccessoryState(3), 1)
        XCTAssertEqual(BatteryParsing.magicAccessoryState(4), 0)
        XCTAssertEqual(BatteryParsing.magicAccessoryState(0), 0)
    }
}
