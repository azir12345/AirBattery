import SwiftUI

/// The transport delivers full snapshots on the main thread. Never use the
/// desktop KDE daemon, import its identity or auto-accept a pairing request.
final class KDEBatteryBridge: ObservableObject {
    static let shared = KDEBatteryBridge()
    private static let preference = "androidBatteryDirectEnabled"
    @Published private(set) var enabled = false
    @Published private(set) var peers: [KDEBatteryTransport.Peer] = []
    @Published private(set) var error: String?
    private(set) var transport: KDEBatteryTransport?
    private var heartbeat: Timer?

    func resumeIfEnabled() {
        if ud.bool(forKey: Self.preference) { setEnabled(true) }
    }

    func setEnabled(_ value: Bool) {
        guard value != enabled else { return }
        enabled = value
        ud.set(value, forKey: Self.preference)
        if !value {
            heartbeat?.invalidate()
            heartbeat = nil
            transport?.onUpdate = nil
            transport?.stop()
            transport = nil
            peers = []
            error = nil
            AirBatteryModel.pruneAndroid(except: [])
            return
        }
        let service = KDEBatteryTransport()
        transport = service
        service.onUpdate = { [weak self, weak service] peers, error in
            guard let self, let service, self.transport === service, self.enabled else { return }
            self.error = error
            self.peers = peers
            self.publish()
        }
        service.start()
        // Android reports changes, not periodic samples. Reassert the current
        // state only for the lifetime of the authenticated, connected session.
        heartbeat = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in
            self?.publish()
        }
    }

    private func publish() {
        guard enabled else { return }
        var live = Set<String>()
        let now = Date().timeIntervalSince1970
        for peer in peers {
            guard peer.updated != nil, let reading = KDEReading(id: peer.id, paired: peer.paired,
                connected: peer.connected, level: peer.level, plugged: peer.plugged) else { continue }
            let tablet = peer.type == "tablet"
            var device = Device(deviceID: reading.deviceID, deviceType: tablet ? "AndroidTablet" : "AndroidPhone",
                deviceName: peer.name, batteryLevel: reading.level,
                isCharging: reading.power == .pluggedIn ? 5 : 0, acPowered: reading.power == .pluggedIn,
                lastUpdate: now, batterySource: .kdeConnect)
            device.recordPower(reading.power, validFor: 150)
            live.insert(reading.deviceID)
            AirBatteryModel.updateDevice(device)
        }
        AirBatteryModel.pruneAndroid(except: live)
    }
}

struct KDEBatterySettings: View {
    @ObservedObject private var bridge = KDEBatteryBridge.shared
    @State private var host = ""
    @State private var forgetting: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Toggle("Android battery via KDE Connect", isOn: Binding(
                    get: { bridge.enabled }, set: { bridge.setEnabled($0) }
                )).toggleStyle(.switch)
                Text("Open KDE Connect on Android on the same network. Pair here, then verify the code on both devices. No KDE app is needed on this Mac.")
                    .font(.callout).foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true)
                if bridge.enabled {
                    HStack {
                        Text("Devices").font(.headline)
                        Spacer()
                        Button("Refresh") { bridge.transport?.refresh() }
                    }
                    if let error = bridge.error {
                        Text(verbatim: error).foregroundColor(.orange).fixedSize(horizontal: false, vertical: true)
                    }
                    if bridge.peers.isEmpty { Text("Looking for devices…").foregroundColor(.secondary) }
                    ForEach(bridge.peers, id: \.id) { peer in
                        GroupBox { row(peer).padding(5) }
                    }
                    HStack {
                        TextField("Android LAN IPv4 address", text: $host)
                        Button("Connect") { bridge.transport?.connect(host: host.trimmingCharacters(in: .whitespacesAndNewlines)) }
                            .disabled(host.isEmpty)
                    }
                    Text("For KDE Connect, the lightning icon means external power, not necessarily active charging.")
                        .font(.caption).foregroundColor(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }.padding(20).frame(maxWidth: .infinity, alignment: .leading)
        }
        .alert("Forget this device?", isPresented: Binding(get: { forgetting != nil }, set: { if !$0 { forgetting = nil } })) {
            Button("Forget", role: .destructive) {
                if let id = forgetting { bridge.transport?.forget(id) }
                forgetting = nil
            }
            Button("Cancel", role: .cancel) { forgetting = nil }
        }
    }

    private func row(_ peer: KDEBatteryTransport.Peer) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: peer.type == "tablet" ? "ipad" : "smartphone")
                Text(verbatim: peer.name).lineLimit(1).truncationMode(.middle)
                Spacer()
                if peer.paired {
                    if !peer.connected { Text("Offline").foregroundColor(.secondary) }
                    else if let level = peer.level, (0...100).contains(level) {
                        Text(verbatim: "\(level)%").monospacedDigit()
                        if peer.plugged == true { Image(systemName: "bolt.fill")
                            .accessibilityLabel(Text("Power: External power connected")) }
                    } else { Text("Connected") }
                    Button("Forget") { forgetting = peer.id }
                } else if peer.code == nil {
                    Button("Pair") { bridge.transport?.requestPair(peer.id) }.disabled(!peer.connected)
                }
            }
            if let code = peer.code {
                Text(verbatim: code).font(.system(.title2, design: .monospaced)).bold().textSelection(.enabled)
                HStack {
                    if !peer.confirmed {
                        Button("Codes match") {
                            guard bridge.peers.contains(where: { $0.id == peer.id && $0.code == code }) else { return }
                            bridge.transport?.accept(peer.id, code: code)
                        }
                    } else { Text("Confirm on Android").font(.callout) }
                    Spacer()
                    Button("Cancel") { bridge.transport?.reject(peer.id) }
                }
            }
        }
    }
}
