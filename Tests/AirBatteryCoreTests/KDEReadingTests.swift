import XCTest
@testable import AirBatteryCore

final class KDEReadingTests: XCTestCase {
    func testOnlyCurrentTrustedReadings() {
        for (paired, connected, level) in [(false,true,70),(true,false,70),(true,true,-1),(true,true,101)] {
            XCTAssertNil(KDEReading(id:"id", paired: paired, connected: connected, level:level, plugged:true))
        }
        XCTAssertNil(KDEReading(id:"id", paired:true, connected:true, level:nil, plugged:false))
        XCTAssertNil(KDEReading(id:"", paired:true, connected:true, level:20, plugged:false))
    }
    func testPowerAndIdentity() throws {
        let a = try XCTUnwrap(KDEReading(id:"id", paired:true, connected:true, level:100, plugged:true))
        let b = try XCTUnwrap(KDEReading(id:"id", paired:true, connected:true, level:0, plugged:false))
        XCTAssertEqual(a.power, .pluggedIn)
        XCTAssertEqual(b.power, .unplugged)
        XCTAssertEqual(a.deviceID, b.deviceID)
        XCTAssertNotEqual(a.deviceID,"id")
        XCTAssertEqual(KDEReading(id:"id", paired:true, connected:true, level:40, plugged:nil)?.power, .unknown)
    }
}
