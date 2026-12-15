import Foundation

/// State of a generic, app-initiated BLE probe. Not used for iOS authorizations
/// or HID peripherals already connected by macOS. Callbacks run on the main queue.
struct BatteryProbe {
    let token = UUID()
    private var services: Int?
    private var reads = 0
    private var discoveryOK = true
    private var foundBattery = false

    var finished: Bool { services == 0 && reads == 0 }
    var confirmedNoBattery: Bool { finished && discoveryOK && !foundBattery }

    mutating func discoveredServices(_ count: Int, success: Bool) {
        services = count
        discoveryOK = success
    }

    mutating func discoveredCharacteristics(reads count: Int, battery: Bool, success: Bool) {
        guard let pending = services, pending > 0 else { return }
        services = pending - 1
        reads += count
        discoveryOK = discoveryOK && success
        foundBattery = foundBattery || battery
    }

    mutating func completedRead() {
        if reads > 0 { reads -= 1 }
    }
}
