import Foundation

/// One logReader.sh JSON line. Never turn a parse failure into a 0% reading.
/// Both bootstrap and later incremental scans take the same connected-device snapshot.
struct HIDReading {
    let id: String
    let name: String
    let type: String
    let level: Int
    let charging: Bool
    let timestamp: String

    private struct Record: Decodable {
        let level: Int
        let time, name, mac, type, status: String?
    }

    static func parse(_ line: String, connected: [(id: String, name: String)]) -> HIDReading? {
        guard let record = try? JSONDecoder().decode(Record.self, from: Data(line.utf8)),
              (0...100).contains(record.level) else { return nil }
        let mac = DeviceIdentity.normalizedID(record.mac ?? "")
        let name = record.name ?? ""
        // A reported BDA is authoritative. Without it, only accept an exact,
        // unambiguous match, never a similarly named paired but disconnected device.
        guard !mac.isEmpty || (!name.isEmpty && name != "<private>") else { return nil }
        let matches = connected.filter {
            !$0.id.isEmpty && (mac.isEmpty ? $0.name == name : DeviceIdentity.normalizedID($0.id) == mac)
        }
        guard let device = matches.first, matches.count == 1 else { return nil }
        let id = DeviceIdentity.normalizedID(device.id)
        let type = record.type.flatMap { $0.isEmpty ? nil : $0 } ?? "hid"
        let label = name.isEmpty || name == "<private>" ? device.name : name
        return HIDReading(id: id, name: label.isEmpty ? "\(type) (\(id))" : label, type: type,
                          level: record.level, charging: record.status == "+", timestamp: record.time ?? "")
    }
}
