/// The opt-in default alert is one per discharge, not once per scan. The
/// scheduler owns this state on the main run loop; scanners never mutate it.
struct LowBatteryPolicy {
    private var notified = Set<String>()

    mutating func shouldAlert(id: String, level: Int, threshold: Int, charging: Bool, eligible: Bool) -> Bool {
        if charging || level > threshold + 5 {
            notified.remove(id)
            return false
        }
        guard eligible, level > 0, level <= threshold else { return false }
        return notified.insert(id).inserted
    }
}
