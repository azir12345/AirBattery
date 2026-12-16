/// Android KDE Connect maps EXTRA_PLUGGED to isCharging, not active current flow.
struct KDEReading {
    let deviceID: String
    let level: Int
    let power: DevicePowerState

    init?(id: String, paired: Bool, connected: Bool, level: Int?, plugged: Bool?) {
        guard paired, connected, !id.isEmpty, let level, (0...100).contains(level) else { return nil }
        self.deviceID = "kde:" + id
        self.level = level
        power = plugged.map { $0 ? .pluggedIn : .unplugged } ?? .unknown
    }
}
