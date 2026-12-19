import XCTest
@testable import AirBatteryCore

final class DeviceIconCatalogTests: XCTestCase {
    func testIPhoneSilhouettesUseModelIdentifier() {
        for model in ["iPhone8,1", "iPhone10,1", "iPhone10,2", "iPhone10,4", "iPhone10,5", "iPhone12,8", "iPhone14,6"] {
            XCTAssertEqual(asset("iPhone", model), "iphone.gen1", model)
        }
        for model in ["iPhone10,3", "iPhone10,6", "iPhone14,2", "iPhone14,5", "iPhone14,7", "iPhone14,8", "iPhone17,5", "iPhone18,5"] {
            XCTAssertEqual(asset("iPhone", model), "iphone.gen2", model)
        }
        for model in ["iPhone15,2", "iPhone15,4", "iPhone16,1", "iPhone17,2", "iPhone18,4", "iPhone19,2"] {
            XCTAssertEqual(source("iPhone", model, symbols: ["iphone.gen3"], assets: ["iphone"]), .system("iphone.gen3"), model)
        }
        XCTAssertEqual(source("iPhone", "not a model", symbols: ["iphone", "iphone.gen3"], assets: ["iphone"]), .system("iphone"))
        XCTAssertEqual(source("iPhone", "iPhone19,4", symbols: ["iphone", "iphone.gen3"], assets: ["iphone.duo"]), .asset("iphone.duo"))
    }

    func testMacUsesTheSuppliedModelInsteadOfThisComputer() {
        XCTAssertEqual(asset("macbookpro", "MacBookPro16,1"), "macbook.gen1")
        XCTAssertEqual(asset("macbookpro", "MacBookPro18,2"), "macbook")
        XCTAssertEqual(asset("macbookpro", nil), "macbook")
        XCTAssertEqual(asset("macpro", "MacPro6,1"), "macpro.gen2.fill")
        XCTAssertEqual(asset("macpro", " "), "macpro.gen3.fill")
    }

    func testStudioBudsUseExistingPluralAssetForThePair() {
        for model in ["Beats Studio Buds", "Beats Studio Buds+"] {
            XCTAssertEqual(asset("ap_pod_all", model), "beats.studiobuds")
            XCTAssertEqual(asset("ap_pod_left", model), "beats.studiobud.left")
            XCTAssertEqual(asset("ap_pod_right", model), "beats.studiobud.right")
            XCTAssertEqual(asset("ap_case", model), "beats.studiobuds.case.fill")
        }
    }

    func testMagicTypesRequireAppleVendorAndKnownProduct() {
        for (product, expected) in [(0x0267, "MagicKeyboard"), (0x0321, "MagicKeyboard"), (0x0322, "MagicKeyboard"), (0x0265, "MagicTrackpad"), (0x0269, "MMouse")] {
            XCTAssertEqual(DeviceIconCatalog.magicType(vendorID: 0x004c, productID: product), expected)
            XCTAssertEqual(DeviceIconCatalog.magicType(vendorID: 0x05ac, productID: product), expected)
            XCTAssertNil(DeviceIconCatalog.magicType(vendorID: 0x046d, productID: product))
        }
        XCTAssertNil(DeviceIconCatalog.magicType(vendorID: nil, productID: 0x0269))
        XCTAssertNil(DeviceIconCatalog.magicType(vendorID: 0x004c, productID: 0xffff))
        XCTAssertNil(DeviceIconCatalog.magicType(vendorID: 0x046d, productID: 0x0269, legacyAppleDriverType: "MMouse"))
        XCTAssertNil(DeviceIconCatalog.magicType(vendorID: nil, productID: nil, legacyAppleDriverType: "MagicKeyboard"))
        XCTAssertEqual(DeviceIconCatalog.magicType(vendorID: nil, productID: nil, legacyAppleDriverType: "MagicTrackpad"), "MagicTrackpad")
    }

    func testMagicUsesDistinctPublicSymbolsAndGenericDevicesAreNotMagic() {
        let symbols: Set<String> = ["keyboard.fill", "keyboard", "rectangle.filled.and.hand.point.up.left",
                                    "rectangle.and.hand.point.up.left", "magicmouse.fill", "computermouse.fill"]
        XCTAssertEqual(source("MagicKeyboard", symbols: symbols), .system("keyboard.fill"))
        XCTAssertEqual(source("Keyboard", symbols: symbols), .system("keyboard"))
        XCTAssertEqual(source("MagicTrackpad", symbols: symbols), .system("rectangle.filled.and.hand.point.up.left"))
        XCTAssertEqual(source("Trackpad", symbols: symbols), .system("rectangle.and.hand.point.up.left"))
        XCTAssertEqual(source("MMouse", symbols: symbols), .system("magicmouse.fill"))
        XCTAssertEqual(source("Mouse", symbols: symbols), .system("computermouse.fill"))
    }

    func testGenericReadingsDoNotDowngradeKnownMagicDevices() {
        XCTAssertEqual(DeviceIconCatalog.retainMagicType(previous: "MagicKeyboard", incoming: "Keyboard"), "MagicKeyboard")
        XCTAssertEqual(DeviceIconCatalog.retainMagicType(previous: "MagicTrackpad", incoming: "general_bt"), "MagicTrackpad")
        XCTAssertEqual(DeviceIconCatalog.retainMagicType(previous: "MMouse", incoming: "Mouse"), "MMouse")
        XCTAssertEqual(DeviceIconCatalog.retainMagicType(previous: "Mouse", incoming: "Mouse"), "Mouse")
        XCTAssertEqual(DeviceIconCatalog.retainMagicType(previous: "MagicKeyboard", incoming: "MagicTrackpad"), "MagicTrackpad")
        XCTAssertTrue(DeviceIconCatalog.isInputAccessory("MagicKeyboard"))
        XCTAssertTrue(DeviceIconCatalog.isInputAccessory("MagicTrackpad"))
    }

    func testNativeAvailabilityFallsBackToBundledModelThenKnownGeneric() {
        XCTAssertEqual(source("ap_pod_left", "Airpods 4", symbols: ["airpods.gen4.left"], assets: ["airpod4.left"]), .system("airpods.gen4.left"))
        XCTAssertEqual(source("ap_pod_left", "Airpods 4", symbols: ["airpod.left"], assets: ["airpod4.left"]), .asset("airpod4.left"))
        XCTAssertEqual(source("ap_pod_left", "Airpods 4", symbols: ["questionmark.circle.fill"], assets: []), .system("questionmark.circle.fill"))
        XCTAssertEqual(source("unknown", symbols: [], assets: []), .asset("questionmark.circle.fill"))
        XCTAssertEqual(source("blank", symbols: [], assets: []), .asset("blank"))
        XCTAssertEqual(source("Siri Remote", symbols: [], assets: ["remote.control"]), .asset("remote.control"))
        XCTAssertEqual(source("ap_pod_all", "Beats Studio Buds+", symbols: ["beats.studiobuds.plus", "beats.studiobuds"]), .system("beats.studiobuds.plus"))
        XCTAssertEqual(source("ap_pod_all", "Beats Studio Buds+", symbols: ["beats.studiobuds"]), .system("beats.studiobuds"))
    }

    private func asset(_ type: String, _ model: String? = nil) -> String {
        DeviceIconCatalog.bundledAsset(deviceType: type, model: model)
    }

    private func source(_ type: String, _ model: String? = nil, symbols: Set<String> = [], assets: Set<String> = []) -> DeviceIconSource {
        DeviceIconCatalog.source(deviceType: type, model: model, supportsSymbol: symbols.contains, hasAsset: assets.contains)
    }
}
