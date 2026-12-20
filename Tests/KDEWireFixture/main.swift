import Foundation

let direction = CommandLine.arguments.contains("--android") ? "android" : "plus"
let port = CommandLine.arguments.last.flatMap(Int.init) ?? 1763
let transport = KDEBatteryTransport()
var requested = false
var accepted = false
var localConfirmed = false
var seen = Set<String>()
var saw100 = false
transport.onUpdate = { peers, error in
    if let error { print("SERVICE: \(error)") }
    for peer in peers {
        if peer.paired && !localConfirmed { fputs("paired without local confirmation\n", stderr); exit(5) }
        if !peer.paired && peer.level != nil {
            fputs("unpaired telemetry escaped\n", stderr)
            exit(2)
        }
        if let code = peer.code, seen.insert(code).inserted {
            print("CODE " + code)
        }
        if let code = peer.code, !peer.confirmed, !accepted {
            accepted = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.14) {
                transport.accept(peer.id, code: "invalid-code")
            }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.24) {
                localConfirmed = true
                transport.accept(peer.id, code: code)
            }
        }
        if direction == "plus", peer.connected && !peer.paired && !requested {
            requested = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { transport.requestPair(peer.id) }
        }
        if peer.paired, let level = peer.level {
            guard (0...100).contains(level), level != 99 else { exit(3) }
            if seen.insert("BATTERY-" + String(level)).inserted {
                print("BATTERY \(level) \(String(describing: peer.plugged))")
            }
            if level == 100 && peer.plugged == true && !saw100 {
                saw100 = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                    guard seen.contains("BATTERY-67"), seen.contains(where: { $0.count == 8 }) else { exit(4) }
                    print("PLUS_OK")
                    exit(0)
                }
            }
        }
    }
}
transport.start()
transport.connect(host: "127.0.0.1", port: port)
DispatchQueue.main.asyncAfter(deadline: .now() + 9) {
    fputs("timed out\n", stderr)
    exit(1)
}
RunLoop.main.run()
