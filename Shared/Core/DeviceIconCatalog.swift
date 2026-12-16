// Shared by the macOS app and the widget. No platform imports so the policy can be tested
// independently of the installed macOS SF Symbols catalog.
enum DeviceIconSource: Equatable {
    case system(String)
    case asset(String)
}

enum DeviceIconCatalog {
    static func source(deviceType: String, model: String?, name: String = "",
                       supportsSymbol: (String) -> Bool, hasAsset: (String) -> Bool) -> DeviceIconSource {
        let asset = bundledAsset(deviceType: deviceType, model: model, name: name)
        // The blank widget slot is an intentionally transparent asset.
        if asset == "blank" { return .asset(asset) }

        if let symbol = systemCandidates(for: asset, deviceType: deviceType, model: model)
            .first(where: supportsSymbol) {
            return .system(symbol)
        }
        if hasAsset(asset) { return .asset(asset) }
        let unknown = "questionmark.circle.fill"
        return supportsSymbol(unknown) ? .system(unknown) : .asset(unknown)
    }

    private static func systemCandidates(for asset: String, deviceType: String, model: String?) -> [String] {
        switch deviceType {
        case "iPhone": return iPhoneAppearance(model).symbols
        case "AndroidPhone": return ["smartphone", "iphone.gen2", "iphone"]
        case "AndroidTablet": return ["ipad", "rectangle.portrait"]
        case "MobilePhone": return ["iphone.gen1", "iphone.homebutton"]
        case "MagicKeyboard": return ["keyboard.fill"]
        case "Keyboard": return ["keyboard", "keyboard.fill"]
        case "MagicTrackpad": return ["rectangle.filled.and.hand.point.up.left"]
        case "Trackpad": return ["rectangle.and.hand.point.up.left", "rectangle.filled.and.hand.point.up.left"]
        default: break
        }

        if model == "Beats Studio Buds+" {
            let suffix: String
            switch deviceType {
            case "ap_pod_left": suffix = ".left"
            case "ap_pod_right": suffix = ".right"
            case "ap_case": suffix = ".chargingcase.fill"
            default: suffix = ""
            }
            return ["beats.studiobuds.plus" + suffix, "beats.studiobudsplus" + suffix]
                + (symbolAliases[asset] ?? [asset])
        }
        if let symbols = symbolAliases[asset] { return symbols }
        // Many of the vendored templates have the same name as a public symbol. The
        // caller checks availability at runtime, including on older macOS versions.
        return [asset]
    }

    private static let symbolAliases: [String: [String]] = [
        "bluetooth.fill": ["logo.bluetooth.capsule.portrait.fill"],
        "square.dashed": ["inset.filled.square.dashed", "square.dashed"],
        "remote.control": ["appletvremote.fill", "appletvremote"],
        "airpod3.left": ["airpod.gen3.left"],
        "airpod3.right": ["airpod.gen3.right"],
        "airpod4.left": ["airpods.gen4.left"],
        "airpod4.right": ["airpods.gen4.right"],
        "airpods3": ["airpods.gen3"],
        "airpods4": ["airpods.gen4"],
        "airpods1.case.fill": ["airpods.chargingcase.fill"],
        "airpods.case.fill": ["airpods.chargingcase.wireless.fill"],
        "airpods3.case.fill": ["airpods.gen3.chargingcase.wireless.fill"],
        "airpods4.case.fill": ["airpods.gen4.chargingcase.wireless.fill"],
        "airpodsmax": ["airpods.max", "airpodsmax"],
        "airpodspro": ["airpods.pro", "airpodspro"],
        "airpodpro.left": ["airpods.pro.left", "airpodpro.left"],
        "airpodpro.right": ["airpods.pro.right", "airpodpro.right"],
        "airpodspro.case.fill": ["airpods.pro.chargingcase.wireless.fill", "airpodspro.chargingcase.wireless.fill"],
        "beats.fitpro": ["beats.fitpro", "beats.fit.pro"],
        "beats.fitpro.left": ["beats.fitpro.left", "beats.fit.pro.left"],
        "beats.fitpro.right": ["beats.fitpro.right", "beats.fit.pro.right"],
        "beats.fitpro.case.fill": ["beats.fitpro.chargingcase.fill", "beats.fit.pro.chargingcase.fill"],
        "beats.powerbeats4": ["beats.powerbeats"],
        "beats.powerbeats4.left": ["beats.powerbeats.left"],
        "beats.powerbeats4.right": ["beats.powerbeats.right"],
        "beats.powerbeatspro": ["beats.powerbeats.pro", "beats.powerbeatspro"],
        "beats.powerbeatspro.left": ["beats.powerbeats.pro.left", "beats.powerbeatspro.left"],
        "beats.powerbeatspro.right": ["beats.powerbeats.pro.right", "beats.powerbeatspro.right"],
        "beats.powerbeatspro.case.fill": ["beats.powerbeats.pro.chargingcase.fill", "beats.powerbeatspro.chargingcase.fill"],
        "beats.studiobud.left": ["beats.studiobuds.left", "beats.studiobud.left"],
        "beats.studiobud.right": ["beats.studiobuds.right", "beats.studiobud.right"],
        "beats.studiobuds.case.fill": ["beats.studiobuds.chargingcase.fill"],
    ]

    private enum IPhoneAppearance {
        case homeButton, notch, dynamicIsland, foldable, generic

        var asset: String {
            switch self {
            case .homeButton: return "iphone.gen1"
            case .notch: return "iphone.gen2"
            case .foldable: return "iphone.duo"
            case .dynamicIsland, .generic: return "iphone"
            }
        }

        var symbols: [String] {
            switch self {
            case .homeButton: return ["iphone.gen1", "iphone.homebutton"]
            case .notch: return ["iphone.gen2"]
            case .dynamicIsland: return ["iphone.gen3"]
            case .foldable: return ["iphone.duo"]
            case .generic: return ["iphone"]
            }
        }
    }

    private static func iPhoneAppearance(_ model: String?) -> IPhoneAppearance {
        guard let model, model.hasPrefix("iPhone") else { return .generic }
        let parts = model.dropFirst("iPhone".count).split(separator: ",", omittingEmptySubsequences: false)
        guard parts.count == 2, let major = Int(parts[0]), major > 0,
              let minor = Int(parts[1]), minor > 0 else { return .generic }
        switch model {
        case "iPhone10,1", "iPhone10,2", "iPhone10,4", "iPhone10,5", "iPhone12,8", "iPhone14,6":
            return .homeButton // iPhone 8/8 Plus, SE 2 and SE 3
        case "iPhone17,5", "iPhone18,5": return .notch // 16e and 17e
        case "iPhone19,4": return .foldable
        default: break
        }
        switch major {
        case 1...9: return .homeButton
        case 10...14: return .notch // X through 14 and 14 Plus; SE excluded above
        case 15...19: return .dynamicIsland // including iPhone 14 Pro/Max
        default: return .generic
        }
    }

    // IOHID reports USB vendor 0x05AC or Bluetooth company 0x004C for these Apple products.
    // A matching product number from another vendor never makes a generic device Magic.
    static func magicType(vendorID: Int?, productID: Int?, legacyAppleDriverType: String? = nil) -> String? {
        if let vendorID {
            guard vendorID == 0x05ac || vendorID == 0x004c else { return nil }
            switch productID {
            case 0x0267, 0x026c, 0x029c, 0x029a, 0x029f, 0x0320, 0x0321, 0x0322: return "MagicKeyboard"
            case 0x030e, 0x0265, 0x0324: return "MagicTrackpad"
            case 0x030d, 0x0269, 0x0323: return "MMouse"
            default: return legacyAppleDriverType
            }
        }
        // Some early mouse/trackpad devices use a dedicated Apple BNB driver and
        // do not report VendorID. A generic keyboard driver alone is not evidence.
        if legacyAppleDriverType == "MMouse" || legacyAppleDriverType == "MagicTrackpad" {
            return legacyAppleDriverType
        }
        return nil
    }

    // Generic HID log refreshes often don't carry hardware identity. Keep a known
    // Magic classification when a later reading for the exact same address is coarser.
    static func retainMagicType(previous: String, incoming: String) -> String {
        switch (previous, incoming) {
        case ("MagicKeyboard", "Keyboard"), ("MagicTrackpad", "Trackpad"), ("MMouse", "Mouse"),
             ("MagicKeyboard", "hid"), ("MagicTrackpad", "hid"), ("MMouse", "hid"),
             ("MagicKeyboard", "general_bt"), ("MagicTrackpad", "general_bt"), ("MMouse", "general_bt"):
            return previous
        default:
            return incoming
        }
    }

    static func isInputAccessory(_ deviceType: String) -> Bool {
        ["Trackpad", "MagicTrackpad", "Keyboard", "MagicKeyboard", "MMouse", "Mouse"].contains(deviceType)
    }

    static func bundledAsset(deviceType: String, model: String?, name: String = "") -> String {
        switch deviceType {
        case "blank":
            return "blank"
        case "virtual":
            return "square.dashed"
        case "general_bt":
            return "bluetooth.fill"
        case "MobilePhone":
            return "iphone.gen1"
        case "iPhone":
            return iPhoneAppearance(model).asset
        case "iPad":
            if let model, model.hasPrefix("iPad"),
               let id = model.dropFirst("iPad".count).split(separator: ",").first,
               let major = Int(id), (1..<13).contains(major), major != 8 {
                return "ipad.gen1"
            }
            return "ipad"
        case "iPod":
            return "ipodtouch"
        case "Watch":
            return "applewatch"
        case "RealityDevice":
            return "visionpro"
        case "Trackpad", "MagicTrackpad":
            return "trackpad.fill"
        case "Keyboard", "MagicKeyboard":
            return "keyboard.fill"
        case "MMouse":
            return "magicmouse.fill"
        case "Mouse":
            return "computermouse.fill"
        case "Remote", "Siri Remote":
            return "remote.control"
        case "Gamepad":
            return "gamecontroller.fill"
        case "Headphones", "Headset":
            return "headphones"
        case "Speaker":
            return "hifispeaker.fill"
        case "ApplePencil":
            ///Model list: https://theapplewiki.com/wiki/List_of_Apple_Pencils
            if let model = model {
                if model == "222" { return "applepencil.gen1" }
            }
            return "applepencil.gen2"
        case "Pencil":
            return "pencil"
        case "ap_pod_right":
            // AirPods Max models missing from the table below still have "AirPods Max" in their
            // default name: show the over-ear icon instead of an earbud (upstream #204, #205).
            // Matching only "max" would also catch someone named Max or Maxime.
            if name.lowercased().contains("airpods max") { return "airpodsmax" }
            if let model = model {
                switch model {
                case "Airpods":
                    return "airpod.right"
                case "Airpods Pro":
                    return "airpodpro.right"
                case "Airpods Max":
                    return "airpodsmax"
                case "Airpods 2":
                    return "airpod.right"
                case "Airpods 3":
                    return "airpod3.right"
                case "Airpods 4":
                    return "airpod4.right"
                case "Airpods Pro 2":
                    return "airpodpro.right"
                case "PowerBeats 3":
                    return "beats.powerbeats3.right"
                case "PowerBeats 4":
                    return "beats.powerbeats4.right"
                case "PowerBeats Pro":
                    return "beats.powerbeatspro.right"
                case "Beats Solo Pro":
                    return "beats.headphones"
                case "Beats Studio Buds":
                    return "beats.studiobud.right"
                case "Beats Flex":
                    return "beats.earphones"
                case "BeatsX":
                    return "beats.earphones"
                case "Beats Solo 3":
                    return "beats.headphones"
                case "Beats Studio 3":
                    return "beats.headphones"
                case "Beats Studio Pro":
                    return "beats.headphones"
                case "Beats Fit Pro":
                    return "beats.fitpro.right"
                case "Beats Studio Buds+":
                    return "beats.studiobud.right"
                default:
                    return "airpod.right"
                }
            }
            return "airpod.right"
        case "ap_pod_left":
            if name.lowercased().contains("airpods max") { return "airpodsmax" }
            if let model = model {
                switch model {
                case "Airpods":
                    return "airpod.left"
                case "Airpods Pro":
                    return "airpodpro.left"
                case "Airpods Max":
                    return "airpodsmax"
                case "Airpods 2":
                    return "airpod.left"
                case "Airpods 3":
                    return "airpod3.left"
                case "Airpods 4":
                    return "airpod4.left"
                case "Airpods Pro 2":
                    return "airpodpro.left"
                case "PowerBeats 3":
                    return "beats.powerbeats3.left"
                case "PowerBeats 4":
                    return "beats.powerbeats4.left"
                case "PowerBeats Pro":
                    return "beats.powerbeatspro.left"
                case "Beats Solo Pro":
                    return "beats.headphones"
                case "Beats Studio Buds":
                    return "beats.studiobud.left"
                case "Beats Flex":
                    return "beats.earphones"
                case "BeatsX":
                    return "beats.earphones"
                case "Beats Solo 3":
                    return "beats.headphones"
                case "Beats Studio 3":
                    return "beats.headphones"
                case "Beats Studio Pro":
                    return "beats.headphones"
                case "Beats Fit Pro":
                    return "beats.fitpro.left"
                case "Beats Studio Buds+":
                    return "beats.studiobud.left"
                default:
                    return "airpod.left"
                }
            }
            return "airpod.left"
        case "ap_pod_all":
            if name.lowercased().contains("airpods max") { return "airpodsmax" }
            if let model = model {
                switch model {
                case "Airpods":
                    return "airpods"
                case "Airpods Pro":
                    return "airpodspro"
                case "Airpods Max":
                    return "airpodsmax"
                case "Airpods 2":
                    return "airpods"
                case "Airpods 3":
                    return "airpods3"
                case "Airpods 4":
                    return "airpods4"
                case "Airpods Pro 2":
                    return "airpodspro"
                case "PowerBeats 3":
                    return "beats.powerbeats3"
                case "PowerBeats 4":
                    return "beats.powerbeats4"
                case "PowerBeats Pro":
                    return "beats.powerbeatspro"
                case "Beats Solo Pro":
                    return "beats.headphones"
                case "Beats Studio Buds":
                    return "beats.studiobuds"
                case "Beats Flex":
                    return "beats.earphones"
                case "BeatsX":
                    return "beats.earphones"
                case "Beats Solo 3":
                    return "beats.headphones"
                case "Beats Studio 3":
                    return "beats.headphones"
                case "Beats Studio Pro":
                    return "beats.headphones"
                case "Beats Fit Pro":
                    return "beats.fitpro"
                case "Beats Studio Buds+":
                    return "beats.studiobuds"
                default:
                    return "airpodspro"
                }
            }
            return "airpodspro"
        case "ap_case":
            if name.lowercased().contains("airpods max") { return "airpodsmax" }
            if let model = model {
                switch model {
                case "Airpods":
                    return "airpods1.case.fill"
                case "Airpods Pro":
                    return "airpodspro.case.fill"
                case "Airpods Max":
                    return "airpodsmax"
                case "Airpods 2":
                    return "airpods.case.fill"
                case "Airpods 3":
                    return "airpods3.case.fill"
                case "Airpods 4":
                    return "airpods4.case.fill"
                case "Airpods Pro 2":
                    return "airpodspro.case.fill"
                case "PowerBeats 3":
                    return "beats.powerbeatspro.case.fill"
                case "PowerBeats 4":
                    return "beats.powerbeatspro.case.fill"
                case "PowerBeats Pro":
                    return "beats.powerbeatspro.case.fill"
                case "Beats Solo Pro":
                    return "beats.headphones"
                case "Beats Studio Buds":
                    return "beats.studiobuds.case.fill"
                case "Beats Flex":
                    return "beats.earphones"
                case "BeatsX":
                    return "beats.earphones"
                case "Beats Solo 3":
                    return "beats.headphones"
                case "Beats Studio 3":
                    return "beats.studiobuds.case.fill"
                case "Beats Studio Pro":
                    return "beats.headphones"
                case "Beats Fit Pro":
                    return "beats.fitpro.case.fill"
                case "Beats Studio Buds+":
                    return "beats.studiobuds.case.fill"
                default:
                    return "airpodspro.case.fill"
                }
            }
            return "airpodspro.case.fill"
        case "mac", "applevirtualmachine1":
            return "display"
        case "macbook", "macbookpro", "macbookair", "macbookneo":
            return model.flatMap { macBookList[$0] } ?? "macbook"
        case "macmini":
            return "macmini.fill"
        case "macstudio":
            return "macstudio.fill"
        case "macpro":
            return model.flatMap { macProList[$0] } ?? "macpro.gen3.fill"
        case "imac", "imacpro":
            return "desktopcomputer"
        default:
            return "questionmark.circle.fill"
        }
    }

    private static let macBookList = ["MacBookPro1,1": "macbook.gen1", "MacBookPro1,2": "macbook.gen1", "MacBookPro2,1": "macbook.gen1", "MacBookPro2,2": "macbook.gen1", "MacBookPro3,1": "macbook.gen1", "MacBookPro4,1": "macbook.gen1", "MacBookPro5,1": "macbook.gen1", "MacBookPro5,2": "macbook.gen1", "MacBookPro5,3": "macbook.gen1", "MacBookPro5,4": "macbook.gen1", "MacBookPro5,5": "macbook.gen1", "MacBookPro6,1": "macbook.gen1", "MacBookPro6,2": "macbook.gen1", "MacBookPro7,1": "macbook.gen1", "MacBookPro8,1": "macbook.gen1", "MacBookPro8,2": "macbook.gen1", "MacBookPro8,3": "macbook.gen1", "MacBookPro9,1": "macbook.gen1", "MacBookPro9,2": "macbook.gen1", "MacBookPro10,1": "macbook.gen1", "MacBookPro10,2": "macbook.gen1", "MacBookPro11,1": "macbook.gen1", "MacBookPro11,2": "macbook.gen1", "MacBookPro11,3": "macbook.gen1", "MacBookPro11,4": "macbook.gen1", "MacBookPro11,5": "macbook.gen1", "MacBookPro12,1": "macbook.gen1", "MacBookPro13,1": "macbook.gen1", "MacBookPro13,2": "macbook.gen1", "MacBookPro13,3": "macbook.gen1", "MacBookPro14,1": "macbook.gen1", "MacBookPro14,2": "macbook.gen1", "MacBookPro14,3": "macbook.gen1", "MacBookPro15,1": "macbook.gen1", "MacBookPro15,2": "macbook.gen1", "MacBookPro15,3": "macbook.gen1", "MacBookPro15,4": "macbook.gen1", "MacBookPro16,1": "macbook.gen1", "MacBookPro16,2": "macbook.gen1", "MacBookPro16,3": "macbook.gen1", "MacBookPro16,4": "macbook.gen1", "MacBookPro17,1": "macbook.gen1", "MacBookPro18,1": "macbook", "MacBookPro18,2": "macbook", "MacBookPro18,3": "macbook", "MacBookPro18,4": "macbook", "Mac14,5": "macbook", "Mac14,6": "macbook", "Mac14,7": "macbook.gen1", "Mac14,9": "macbook", "Mac14,10": "macbook", "Mac15,3": "macbook", "Mac15,6": "macbook", "Mac15,7": "macbook", "Mac15,8": "macbook", "Mac15,9": "macbook", "Mac15,10": "macbook", "Mac15,11": "macbook", "MacBookAir1,1": "macbook.gen1", "MacBookAir2,1": "macbook.gen1", "MacBookAir3,1": "macbook.gen1", "MacBookAir3,2": "macbook.gen1", "MacBookAir4,1": "macbook.gen1", "MacBookAir4,2": "macbook.gen1", "MacBookAir5,1": "macbook.gen1", "MacBookAir5,2": "macbook.gen1", "MacBookAir6,1": "macbook.gen1", "MacBookAir6,2": "macbook.gen1", "MacBookAir7,1": "macbook.gen1", "MacBookAir7,2": "macbook.gen1", "MacBookAir8,1": "macbook.gen1", "MacBookAir8,2": "macbook.gen1", "MacBookAir9,1": "macbook.gen1", "MacBookAir10,1": "macbook.gen1", "Mac14,2": "macbook", "Mac14,15": "macbook", "Mac15,12": "macbook", "Mac15,13": "macbook", "MacBook1,1": "macbook.gen1", "MacBook2,1": "macbook.gen1", "MacBook3,1": "macbook.gen1", "MacBook4,1": "macbook.gen1", "MacBook5,1": "macbook.gen1", "MacBook5,2": "macbook.gen1", "MacBook6,1": "macbook.gen1", "MacBook7,1": "macbook.gen1", "MacBook8,1": "macbook.gen1", "MacBook9,1": "macbook.gen1", "MacBook10,1": "macbook.gen1", "Mac17,5": "macbook"]

    private static let macProList = ["MacPro1,1": "macpro.gen1.fill", "MacPro2,1": "macpro.gen1.fill", "MacPro3,1": "macpro.gen1.fill", "MacPro4,1": "macpro.gen1.fill", "MacPro5,1": "macpro.gen1.fill", "MacPro6,1": "macpro.gen2.fill", "MacPro7,1": "macpro.gen3.fill", "Mac14,8": "macpro.gen3.fill"]
}
