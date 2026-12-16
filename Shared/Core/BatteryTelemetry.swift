import Foundation

enum BatterySource: String, Codable, Equatable {
    case usb, wifi, bluetooth, bluetoothHID, systemBluetooth, watchRelay, kdeConnect, nearcast, internalBattery, manual, unknown

    init(from decoder: Decoder) throws {
        let value = try decoder.singleValueContainer().decode(String.self)
        self = Self(rawValue: value) ?? .unknown
    }
}

/// An unavailable observation is not a negative observation. A plug requires a
/// reported external connection; charging requires an actual charging flag.
enum DevicePowerState: String, Codable, Equatable {
    case unknown, unplugged, pluggedIn, charging

    init(from decoder: Decoder) throws {
        let value = try decoder.singleValueContainer().decode(String.self)
        self = Self(rawValue: value) ?? .unknown
    }

    var asset: String? {
        switch self {
        case .pluggedIn: return "plug"
        case .charging: return "bolt"
        case .unknown, .unplugged: return nil
        }
    }

    /// The stock KDE Android peer reports external power, not actual charging.
    /// A temporary UI convention only; never upgrade the recorded power state.
    func presentationAsset(source: BatterySource?) -> String? {
        self == .pluggedIn && source == .kdeConnect ? "bolt" : asset
    }

    var usingExternalPower: Bool { self == .pluggedIn || self == .charging }
}

struct DevicePowerReading: Codable, Equatable, Hashable {
    let state: DevicePowerState
    let observedAt: TimeInterval
    let validFor: TimeInterval
    var reportsNotCharging: Bool? = nil

    var expiresAt: TimeInterval? {
        guard state != .unknown, observedAt.isFinite, observedAt > 0, validFor.isFinite,
              validFor > 0, validFor <= 600 else { return nil }
        return observedAt + validFor
    }

    func state(at now: TimeInterval) -> DevicePowerState {
        guard let expiresAt, now >= observedAt - 30, now < expiresAt else { return .unknown }
        return state
    }

    /// Fresh percentage-only updates can't turn an existing observation of
    /// power into "unplugged" or refresh its clock. Reject delayed observations.
    static func merge(previous: Self?, incoming: Self?, at now: TimeInterval) -> Self? {
        guard let incoming else { return previous }
        if incoming.state(at: now) == .unknown {
            // A reported false charge flag negates an older bolt but doesn't
            // tell us whether a cable is attached. A percentage has no flag.
            if incoming.reportsNotCharging == true, let previous,
               previous.state(at: now) == .charging, incoming.observedAt >= previous.observedAt,
               incoming.observedAt <= now + 30, now < incoming.observedAt + incoming.validFor {
                return incoming
            }
            return previous
        }
        if let previous, previous.state(at: now) != .unknown, incoming.observedAt < previous.observedAt {
            return previous
        }
        return incoming
    }
}

struct WidgetChangeGate {
    // Called on one serial queue with monotonic time. Never postpone a pending
    // read indefinitely when a peripheral sends a stream of notifications.
    private var pending = false
    private var lastDelivery: TimeInterval?
    mutating func delayForChange(at now: TimeInterval) -> TimeInterval? {
        guard !pending else { return nil }
        pending = true
        return max(0.75, (lastDelivery ?? now - 15) + 15 - now)
    }
    mutating func didDeliver(at now: TimeInterval) {
        pending = false
        lastDelivery = now
    }
}
