/// Android KDE Connect maps EXTRA_PLUGGED to isCharging, not active current flow.
struct KDEReading: Equatable {
    enum Power { case unknown, unplugged, pluggedIn }
    let deviceID: String
    let level: Int
    let power: Power

    init?(id: String, paired: Bool, connected: Bool, level: Int?, plugged: Bool?) {
        guard paired, connected, !id.isEmpty, let level, (0...100).contains(level) else { return nil }
        self.deviceID = "kde:" + id
        self.level = level
        power = plugged.map { $0 ? .pluggedIn : .unplugged } ?? .unknown
    }
}
