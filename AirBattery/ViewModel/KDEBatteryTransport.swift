import CryptoKit
import Darwin
import OSLog
import SystemConfiguration
import Foundation
import Security

// Battery-only KDE Connect v8 peer. The TCP initiator is the TLS *server*.
// Identity and pair transcripts: KDE Android LanLinkProvider / PairingHandler.
// Discovery is mDNS plus explicit private IPv4; no listener or external daemon.
private let kDiscoveryLog = Logger(subsystem: Bundle.main.bundleIdentifier ?? "AirBattery", category: "AndroidBattery")

private enum KFault: Error { case bad, io, vault }
private typealias KBody = [String: Any]
private func kRequire(_ ok: Bool) throws { if !ok { throw KFault.bad } }
private func kPacket(_ type: String, _ body: KBody) throws -> Data {
  try JSONSerialization.data(withJSONObject: [
    "id": Int(Date().timeIntervalSince1970 * 1000), "type": "kdeconnect." + type, "body": body,
  ]) + Data([10])
}
private func kHash(_ d: Data) -> String {
  SHA256.hash(data: d).map { String(format: "%02X", $0) }.joined()
}
private func kInt(_ v: Any?) -> Int? {
  guard let n = v as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID(),
    n.doubleValue == Double(n.intValue)
  else { return nil }
  return n.intValue
}
private func kBool(_ v: Any?) -> Bool? {
  guard let n = v as? NSNumber, CFGetTypeID(n) == CFBooleanGetTypeID() else { return nil }
  return n.boolValue
}
private func kValidID(_ s: String) -> Bool {
  s.utf8.count <= 64 && s.range(of: "^[a-zA-Z0-9_-]{4,64}\\z", options: .regularExpression) != nil
}
private struct KEndpoint: Codable, Hashable {
  let host: String
  let port: Int
  var addr: sockaddr_in? {
    var a = sockaddr_in()
    guard (1714...1764).contains(port), host.utf8.count <= 15, !host.utf8.contains(0),
      inet_pton(AF_INET, host, &a.sin_addr) == 1
    else { return nil }
    let ip = a.sin_addr.s_addr.bigEndian
    #if KDE_FIXTURE
      guard ip == 0x7f00_0001 else { return nil }
    #else
      guard ip >> 24 == 10 || ip >> 20 == 0xac1 || ip >> 16 == 0xc0a8 else { return nil }
      var list: UnsafeMutablePointer<ifaddrs>?
      guard getifaddrs(&list) == 0, let first = list else { return nil }
      defer { freeifaddrs(first) }
      var local = false
      for p in sequence(first: first, next: { $0.pointee.ifa_next }) {
        guard let address = p.pointee.ifa_addr, address.pointee.sa_family == AF_INET,
          let netmask = p.pointee.ifa_netmask
        else { continue }
        let own = UnsafeRawPointer(address).load(as: sockaddr_in.self).sin_addr.s_addr.bigEndian
        let mask = UnsafeRawPointer(netmask).load(as: sockaddr_in.self).sin_addr.s_addr.bigEndian
        if ip == own { return nil }
        if mask != 0, ip & mask == own & mask, ip & ~mask != 0, ip & ~mask != ~mask { local = true }
      }
      guard local else { return nil }
    #endif
    a.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
    a.sin_family = sa_family_t(AF_INET)
    a.sin_port = UInt16(port).bigEndian
    return a
  }
}

private struct KKeys {
  let id: String
  let local: SecIdentity
  let spki: Data

  // One self-signed P-256 identity for this installation. No shell/openssl.
  private static func der(_ tag: UInt8, _ d: Data) -> Data {
    let n = d.count
    let len: [UInt8] =
      n < 128 ? [UInt8(n)] : (n < 256 ? [129, UInt8(n)] : [130, UInt8(n >> 8), UInt8(n & 255)])
    return Data([tag] + len) + d
  }
  private static func mint(_ key: P256.Signing.PrivateKey, id: String) throws -> Data {
    let name = der(48, der(49, der(48, Data([6, 3, 85, 4, 3]) + der(12, Data(id.utf8)))))
    let alg = Data([48, 10, 6, 8, 42, 134, 72, 206, 61, 4, 3, 2])
    let dates = der(48, der(23, Data("240101000000Z".utf8)) + der(23, Data("490101000000Z".utf8)))
    let serial = der(
      2, Data([1]) + Data(SHA256.hash(data: key.publicKey.derRepresentation).prefix(15)))
    let tbs = der(
      48,
      Data([160, 3, 2, 1, 2]) + serial + alg + name + dates + name + key.publicKey.derRepresentation
    )
    let sig = try key.signature(for: tbs).derRepresentation
    return der(48, tbs + alg + der(3, Data([0]) + sig))
  }
  private struct Stored: Codable {
    let id: String
    let key, cert: Data
  }
  init() throws {
    var vault: Stored?
    #if !KDE_FIXTURE
      let store = try KStore.url("identity")
      if FileManager.default.fileExists(atPath: store.path) {
        vault = try JSONDecoder().decode(Stored.self, from: KStore.read(store))
      }
    #endif
    if vault == nil {
      let k = P256.Signing.PrivateKey()
      let device = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
      let new = Stored(id: device, key: k.rawRepresentation, cert: try Self.mint(k, id: device))
      #if !KDE_FIXTURE
        try KStore.save(try JSONEncoder().encode(new), to: store)
      #endif
      vault = new
    }
    guard let saved = vault else { throw KFault.vault }
    id = saved.id
    let k = try P256.Signing.PrivateKey(rawRepresentation: saved.key)
    spki = k.publicKey.derRepresentation
    let attrs: KBody = [
      kSecAttrKeyType as String: kSecAttrKeyTypeECSECPrimeRandom,
      kSecAttrKeyClass as String: kSecAttrKeyClassPrivate,
    ]
    guard let sk = SecKeyCreateWithData(k.x963Representation as CFData, attrs as CFDictionary, nil),
      let cert = SecCertificateCreateWithData(nil, saved.cert as CFData),
      let identity = SecIdentityCreate(nil, cert, sk)
    else { throw KFault.vault }
    local = identity
  }
  // Read the original DER SubjectPublicKeyInfo, including Android RSA keys.
  static func publicInfo(_ data: Data) throws -> Data {
    var pos = 0
    func byte() throws -> Int {
      guard pos < data.count else { throw KFault.bad }
      defer { pos += 1 }
      return Int(data[pos])
    }
    func tlv(_ tag: Int? = nil, enter: Bool = false) throws {
      let t = try byte()
      if let tag = tag { try kRequire(t == tag) }
      var n = try byte()
      if n >= 128 {
        let count = n - 128
        try kRequire((1...3).contains(count))
        n = 0
        for _ in 0..<count { n = n * 256 + (try byte()) }
      }
      try kRequire(pos + n <= data.count)
      if !enter { pos += n }
    }
    try tlv(48, enter: true)
    try tlv(48, enter: true)
    if pos < data.count && data[pos] == 160 { try tlv(160) }
    try tlv(2)
    for _ in 0..<4 { try tlv(48) }
    let start = pos
    try tlv(48)
    return data.subdata(in: start..<pos)
  }
  static func displayName(_ computerName: String?) -> String {
    let clean = (computerName ?? "").components(separatedBy: .controlCharacters).joined()
      .trimmingCharacters(in: .whitespacesAndNewlines)
    let name = "AirBattery Plus · " + (clean.isEmpty ? "Mac" : clean)
    var bounded = ""
    for character in name {
      let next = bounded + String(character)
      guard next.utf8.count <= 96 else { break }
      bounded = next
    }
    return bounded
  }
  func identityPacket() throws -> Data {
    try kPacket(
      "identity",
      [
        "deviceId": id, "deviceName": Self.displayName(SCDynamicStoreCopyComputerName(nil, nil) as String?), "deviceType": "desktop",
        "protocolVersion": 8, "incomingCapabilities": ["kdeconnect.battery"],
        "outgoingCapabilities": [String](),
      ])
  }
}

private func kRead(
  _ ref: SSLConnectionRef, _ ptr: UnsafeMutableRawPointer, _ size: UnsafeMutablePointer<Int>
) -> OSStatus {
  let want = size.pointee
  let n = recv(Int32(Int(bitPattern: ref)), ptr, want, 0)
  size.pointee = max(0, n)
  if n == 0 { return errSSLClosedGraceful }
  if n < 0 && errno != EAGAIN && errno != EINTR { return errSSLClosedAbort }
  return n == want ? noErr : errSSLWouldBlock
}
private func kWrite(
  _ ref: SSLConnectionRef, _ ptr: UnsafeRawPointer, _ size: UnsafeMutablePointer<Int>
) -> OSStatus {
  let want = size.pointee
  let n = send(Int32(Int(bitPattern: ref)), ptr, want, 0)
  size.pointee = max(0, n)
  if n <= 0 && errno != EAGAIN && errno != EINTR { return errSSLClosedAbort }
  return n == want ? noErr : errSSLWouldBlock
}

// All TLS calls for one connection run on one worker, never on the UI queue.
// SecureTransport supports switching the already-connected plaintext stream to server TLS.
private final class KLink {
  let endpoint: KEndpoint
  let expected: String?
  private let keys: KKeys
  private let lock = NSLock()
  private var stopped = false, pending = [Data]()
  private var waiting = 0
  private var fd: Int32 = -1
  private weak var owner: KDEBatteryTransport?
  private var expired: Bool {
    lock.lock()
    defer { lock.unlock() }
    return stopped
  }
  init(_ endpoint: KEndpoint, _ keys: KKeys, _ expected: String?, _ owner: KDEBatteryTransport) {
    self.endpoint = endpoint
    self.keys = keys
    self.expected = expected
    self.owner = owner
  }
  func start() {
    DispatchQueue.global(qos: .utility).async { [self] in
      do { try run() } catch {
        #if KDE_FIXTURE
          print("transport ended:", error)
        #endif
      }
      lock.lock()
      if fd >= 0 {
        close(fd)
        fd = -1
      }
      lock.unlock()
      DispatchQueue.main.async { self.owner?.closed(self) }
    }
  }
  func stop() {
    lock.lock()
    stopped = true
    if fd >= 0 { shutdown(fd, SHUT_RDWR) }
    lock.unlock()
  }
  func pair(_ value: Bool, time: Int? = nil) {
    var b: KBody = ["pair": value]
    if let t = time { b["timestamp"] = t }
    guard let d = try? kPacket("pair", b) else { return }
    lock.lock()
    defer { lock.unlock() }
    if pending.count < 8 { pending.append(d) } else { stopped = true }
  }
  private func enqueue(_ type: String, _ b: KBody, _ cert: Data) throws {
    lock.lock()
    waiting += 1
    let count = waiting
    lock.unlock()
    try kRequire(count < 32)
    DispatchQueue.main.async { [self] in
      lock.lock()
      waiting -= 1
      lock.unlock()
      if !expired { owner?.received(self, type, b, cert) }
    }
  }
  private func run() throws {
    guard var a = endpoint.addr else { throw KFault.bad }
    let s = socket(AF_INET, SOCK_STREAM, 0)
    guard s > 0 else {
      if s == 0 { close(s) }
      throw KFault.io
    }
    lock.lock()
    fd = s
    lock.unlock()
    var yes: Int32 = 1
    var idle: Int32 = 25
    var interval: Int32 = 6
    var probes: Int32 = 3
    setsockopt(s, SOL_SOCKET, SO_NOSIGPIPE, &yes, 4)
    setsockopt(s, SOL_SOCKET, SO_KEEPALIVE, &yes, 4)
    setsockopt(s, IPPROTO_TCP, TCP_KEEPALIVE, &idle, 4)
    setsockopt(s, IPPROTO_TCP, TCP_KEEPINTVL, &interval, 4)
    setsockopt(s, IPPROTO_TCP, TCP_KEEPCNT, &probes, 4)
    try kRequire(fcntl(s, F_SETFL, O_NONBLOCK) == 0)
    let c = withUnsafePointer(to: &a) {
      $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
        Darwin.connect(s, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
      }
    }
    guard c == 0 || errno == EINPROGRESS else { throw KFault.io }
    var p = pollfd(fd: s, events: Int16(POLLOUT), revents: 0)
    var err: Int32 = 0
    var len: socklen_t = 4
    try kRequire(
      poll(&p, 1, 3500) > 0 && getsockopt(s, SOL_SOCKET, SO_ERROR, &err, &len) == 0 && err == 0
        && !expired)
    let hello = try keys.identityPacket()
    try kRequire(hello.withUnsafeBytes { send(s, $0.baseAddress, hello.count, 0) } == hello.count)
    guard let ctx = SSLCreateContext(nil, .serverSide, .streamType) else { throw KFault.io }
    func ok(_ val: OSStatus) throws {
      if val != noErr {
        #if KDE_FIXTURE
          print("TLS status", val)
        #endif
        throw KFault.io
      }
    }
    try ok(SSLSetProtocolVersionMin(ctx, .tlsProtocol12))
    try ok(SSLSetProtocolVersionMax(ctx, .tlsProtocol12))
    try ok(SSLSetIOFuncs(ctx, kRead, kWrite))
    try ok(SSLSetConnection(ctx, UnsafeRawPointer(bitPattern: Int(s))))
    try ok(SSLSetCertificate(ctx, [keys.local] as CFArray))
    try ok(SSLSetClientSideAuthenticate(ctx, .alwaysAuthenticate))
    try ok(SSLSetSessionOption(ctx, .breakOnClientAuth, true))
    let deadline = ProcessInfo.processInfo.systemUptime + 9
    p.events = Int16(POLLIN)
    while true {
      try kRequire(!expired && ProcessInfo.processInfo.systemUptime < deadline)
      let rc = SSLHandshake(ctx)
      if rc == errSSLWouldBlock {
        _ = poll(&p, 1, 80)
        continue
      }
      if rc == errSSLPeerAuthCompleted { continue }
      try ok(rc)
      break
    }
    var trust: SecTrust?
    try ok(SSLCopyPeerTrust(ctx, &trust))
    guard let chain = trust, let cert = SecTrustGetCertificateAtIndex(chain, 0) else {
      throw KFault.bad
    }
    let der = SecCertificateCopyData(cert) as Data
    try kRequire(der.count < 16384)
    func write(_ data: Data) throws {
      var sent = 0
      let rc = data.withUnsafeBytes { SSLWrite(ctx, $0.baseAddress!, data.count, &sent) }
      try ok(rc)
      try kRequire(sent == data.count)
    }
    try write(hello)
    var buffer = Data()
    var bytes = [UInt8](repeating: 0, count: 4096)
    var identified = false
    var packets = 0
    var window = ProcessInfo.processInfo.systemUptime
    while !expired {
      let now = ProcessInfo.processInfo.systemUptime
      if !identified && now > deadline { throw KFault.io }
      if now - window >= 1 {
        window = now
        packets = 0
      }
      lock.lock()
      let batch = pending
      pending.removeAll()
      lock.unlock()
      for d in batch { try write(d) }
      var count = 0
      let rc = SSLRead(ctx, &bytes, bytes.count, &count)
      if rc != noErr && rc != errSSLWouldBlock { try ok(rc) }
      if count == 0 {
        _ = poll(&p, 1, 250)
        continue
      }
      buffer.append(contentsOf: bytes.prefix(count))
      while let idx = buffer.firstIndex(of: 10) {
        let line = buffer.prefix(upTo: idx)
        packets += 1
        try kRequire(line.count <= 16384 && packets <= 40)
        guard let obj = try JSONSerialization.jsonObject(with: line) as? KBody,
          let type = obj["type"] as? String, let body = obj["body"] as? KBody
        else { throw KFault.bad }
        buffer.removeSubrange(...idx)
        if !identified {
          try kRequire(type == "kdeconnect.identity")
          identified = true
        } else if type != "kdeconnect.pair" && type != "kdeconnect.battery" {
          continue
        }
        try enqueue(type, body, der)
      }
      try kRequire(buffer.count <= 16384)
    }
  }
}

private enum KStore {
  static func url(_ name: String) throws -> URL {
    let fm = FileManager.default
    var path = try fm.url(
      for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
    for part in [Bundle.main.bundleIdentifier ?? "AirBattery", "KDEBattery"] {
      path = path.appendingPathComponent(part, isDirectory: true)
      if mkdir(path.path, 0o700) != 0 && errno != EEXIST { throw KFault.vault }
      var st = stat()
      guard lstat(path.path, &st) == 0, st.st_uid == geteuid(), st.st_mode & S_IFMT == S_IFDIR else {
        throw KFault.vault
      }
      // 1166 passed a decimal creation mode to mkdir. Recover only its known
      // owner-owned empty directory; rmdir refuses to remove any saved data.
      if part == "KDEBattery", st.st_mode & 0o777 == 0o254,
        rmdir(path.path) == 0 {
        guard mkdir(path.path, 0o700) == 0 else { throw KFault.vault }
      }
      guard lstat(path.path, &st) == 0, st.st_uid == geteuid(), st.st_mode & S_IFMT == S_IFDIR,
        st.st_mode & (part == "KDEBattery" ? 0o077 : 0o022) == 0
      else { throw KFault.vault }
    }
    return path.appendingPathComponent(name)
  }
  static func read(_ url: URL) throws -> Data {
    let fd = open(url.path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK)
    guard fd >= 0 else { throw KFault.vault }
    let f = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
    defer { try? f.close() }
    var st = stat()
    guard fstat(fd, &st) == 0, st.st_uid == geteuid(), st.st_mode & S_IFMT == S_IFREG,
      st.st_mode & 0o077 == 0, st.st_size < 262144, let bytes = try f.read(upToCount: 262144)
    else { throw KFault.vault }
    return bytes
  }
  static func save(_ data: Data, to url: URL) throws {
    let tmp = url.deletingLastPathComponent().appendingPathComponent(UUID().uuidString)
    let fd = open(tmp.path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, 0o600)
    guard fd >= 0 else { throw KFault.vault }
    let f = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
    defer {
      try? f.close()
      unlink(tmp.path)
    }
    try f.write(contentsOf: data)
    try f.synchronize()
    guard rename(tmp.path, url.path) == 0 else { throw KFault.vault }
  }
}

final class KDEBatteryTransport: NSObject, NetServiceBrowserDelegate, NetServiceDelegate {
  struct Peer {
    let id: String
    var name: String, type: String
    var paired = false, connected = false, incoming = false
    var confirmed = false
    var code: String?
    var level: Int?
    var plugged: Bool?
    var updated: Date?
  }
  private struct Pin: Codable {
    let name, type, digest: String
    let endpoint: KEndpoint
  }
  var onUpdate: (([Peer], String?) -> Void)?
  private var peers = [String: Peer](), pins = [String: Pin](), links = [KEndpoint: KLink](),
    sessions = [String: KLink]()
  private var acknowledged = Set<String>()
  private var held = [String: (Int, Bool, Date)]()
  private var certs = [String: Data](), timeouts = [String: Date]()
  private var keys: KKeys?
  private var browser: NetServiceBrowser?, services = [NetService]()
  private var timer: Timer?
  private var manual = Set<KEndpoint>()
  private func publish(_ error: String? = nil) {
    onUpdate?(peers.values.sorted { $0.id < $1.id }, error)
  }
  func start() {
    guard keys == nil else { return }
    do {
      #if !KDE_FIXTURE
        let file = try KStore.url("peers")
        if FileManager.default.fileExists(atPath: file.path) {
          pins = try JSONDecoder().decode([String: Pin].self, from: KStore.read(file))
        }
      #endif
      keys = try KKeys()
      kDiscoveryLog.notice("Android battery storage initialized")
    } catch {
      kDiscoveryLog.error("Android battery storage unavailable")
      publish("无法读取或保存本机配对身份。")
      return
    }
    for (id, pin) in pins { peers[id] = Peer(id: id, name: pin.name, type: pin.type, paired: true) }
    timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in self?.tick()
    }
    refresh()
  }
  func stop() {
    timer?.invalidate()
    timer = nil
    keys = nil
    endBrowse()
    for link in links.values { link.stop() }
    links.removeAll()
    sessions.removeAll()
    peers.removeAll()
    certs.removeAll()
    timeouts.removeAll()
    manual.removeAll()
    acknowledged.removeAll()
    held.removeAll()
    publish()
  }
  deinit {
    timer?.invalidate()
    for link in links.values { link.stop() }
  }
  private func endBrowse() {
    browser?.delegate = nil
    browser?.stop()
    browser = nil
    for s in services {
      s.delegate = nil
      s.stop()
    }
    services.removeAll()
  }
  private var nextRetry = Date.distantPast
  private func tick() {
    for (id, until) in timeouts where Date() >= until { reject(id) }
    if Date() >= nextRetry {
      if pins.keys.contains(where: { sessions[$0] == nil }) { refresh() } else { retry() }
    }
  }
  private func retry() {
    nextRetry = Date().addingTimeInterval(30)
    for (id, pin) in pins where sessions[id] == nil { dial(pin.endpoint, id) }
  }
  func refresh() {
    guard keys != nil else { return }
    retry()
    endBrowse()
    #if !KDE_FIXTURE
      let b = NetServiceBrowser()
      browser = b
      b.delegate = self
      b.searchForServices(ofType: "_kdeconnect._udp.", inDomain: "local.")
    #endif
    publish()
  }
  func connect(host: String, port: Int = 1716) {
    let ep = KEndpoint(host: host.trimmingCharacters(in: .whitespacesAndNewlines), port: port)
    guard ep.addr != nil else {
      publish("请输入同一局域网内安卓设备的 IPv4 地址。")
      return
    }
    guard links[ep] == nil, links.count < 12, keys != nil else { return }
    manual.insert(ep)
    dial(ep, nil)
  }
  func netServiceBrowser(
    _ browser: NetServiceBrowser, didFind service: NetService, moreComing: Bool
  ) {
    guard browser === self.browser, services.count < 48, service.name.utf8.count <= 63,
      service.name != keys?.id
    else { return }
    services.append(service)
    service.delegate = self
    service.resolve(withTimeout: 6)
  }
  func netServiceBrowser(
    _ browser: NetServiceBrowser, didRemove service: NetService, moreComing: Bool
  ) {
    services.removeAll { $0.name == service.name }
  }
  func netServiceBrowser(_ browser: NetServiceBrowser, didNotSearch errorDict: [String: NSNumber]) {
    if browser === self.browser { publish("无法浏览局域网，请检查本地网络权限或输入手机 IP。") }
  }
  func netServiceDidResolveAddress(_ sender: NetService) {
    guard services.contains(where: { $0 === sender }), let data = sender.txtRecordData() else {
      return
    }
    let fields = NetService.dictionary(fromTXTRecord: data)
    func field(_ name: String) -> String { String(decoding: fields[name] ?? Data(), as: UTF8.self) }
    let id = field("id")
    guard kValidID(id), id != keys?.id, ["phone", "tablet"].contains(field("type")),
      field("protocol") == "8"
    else { return }
    for bytes in sender.addresses ?? [] where bytes.count == MemoryLayout<sockaddr_in>.size {
      var a = sockaddr_in()
      _ = withUnsafeMutableBytes(of: &a) { bytes.copyBytes(to: $0) }
      guard a.sin_family == AF_INET else { continue }
      var out = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
      guard inet_ntop(AF_INET, &a.sin_addr, &out, socklen_t(out.count)) != nil else { continue }
      let ep = KEndpoint(host: String(cString: out), port: sender.port)
      if ep.addr != nil {
        dial(ep, id)
        break
      }
    }
  }
  private func dial(_ ep: KEndpoint, _ expected: String?) {
    guard let keys = keys, ep.addr != nil, links[ep] == nil, links.count < 12 else { return }
    if let id = expected, sessions[id] != nil { return }
    let l = KLink(ep, keys, expected, self)
    links[ep] = l
    l.start()
  }
  fileprivate func closed(_ l: KLink) {
    guard links[l.endpoint] === l else { return }
    links.removeValue(forKey: l.endpoint)
    let attempted = manual.remove(l.endpoint) != nil
    guard let id = sessions.first(where: { $0.value === l })?.key else {
      if attempted { publish("无法建立加密连接，请检查地址、手机端 KDE Connect 和配对身份。") }
      return
    }
    sessions[id] = nil
    certs[id] = nil
    clear(id)
    if let pin = pins[id] {
      peers[id] = Peer(id: id, name: pin.name, type: pin.type, paired: true)
    } else {
      peers[id] = nil
    }
    publish()
  }
  private func save(_ new: [String: Pin]) -> Bool {
    do {
      #if !KDE_FIXTURE
        try KStore.save(try JSONEncoder().encode(new), to: KStore.url("peers"))
      #endif
      pins = new
      return true
    } catch {
      publish("无法保存配对信息。")
      return false
    }
  }
  private func startCode(_ id: String, time: Int, incoming: Bool) -> Bool {
    guard let c = certs[id], let remote = try? KKeys.publicInfo(c), let local = keys?.spki,
      local != remote
    else { return false }
    let seed = local.lexicographicallyPrecedes(remote) ? remote + local : local + remote
    peers[id]?.code = String(kHash(seed + Data(String(time).utf8)).prefix(8))
    peers[id]?.incoming = incoming
    timeouts[id] = Date().addingTimeInterval(30)
    return true
  }
  func requestPair(_ id: String) {
    let now = Int(Date().timeIntervalSince1970)
    guard let l = sessions[id], pins[id] == nil, timeouts[id] == nil,
      startCode(id, time: now, incoming: false)
    else { return }
    l.pair(true, time: now)
    publish()
  }
  func accept(_ id: String, code: String) {
    guard peers[id]?.code == code else { return }
    guard let l = sessions[id], let until = timeouts[id], until > Date() else { return }
    if peers[id]?.incoming == true {
      guard finish(id) else { return }
      l.pair(true)
    } else {
      peers[id]?.confirmed = true
      if acknowledged.contains(id), !finish(id) {
        reject(id)
        return
      }
    }
    publish()
  }
  private func finish(_ id: String) -> Bool {
    guard let p = peers[id], p.code != nil, let c = certs[id], let l = sessions[id],
      let until = timeouts[id], until > Date(), pins.count < 32
    else { return false }
    var new = pins
    new[id] = Pin(name: p.name, type: p.type, digest: kHash(c), endpoint: l.endpoint)
    guard save(new) else { return false }
    peers[id]?.paired = true
    if let (level, plugged, date) = held[id] {
      peers[id]?.level = level
      peers[id]?.plugged = plugged
      peers[id]?.updated = date
    }
    clear(id)
    return true
  }
  private func clear(_ id: String) {
    acknowledged.remove(id)
    held[id] = nil
    peers[id]?.confirmed = false
    timeouts[id] = nil
    peers[id]?.incoming = false
    peers[id]?.code = nil
  }
  func reject(_ id: String) {
    guard timeouts[id] != nil else { return }
    sessions[id]?.pair(false)
    clear(id)
    publish()
  }
  func forget(_ id: String) { unpin(id, notify: true) }
  private func unpin(_ id: String, notify: Bool) {
    guard pins[id] != nil else { return }
    var new = pins
    new[id] = nil
    guard save(new) else { return }
    if let l = sessions[id], let p = peers[id] {
      peers[id] = Peer(id: id, name: p.name, type: p.type, connected: true)
      if notify { l.pair(false) }
    } else {
      peers[id] = nil
    }
    clear(id)
    publish()
  }
  fileprivate func received(_ l: KLink, _ t: String, _ b: KBody, _ cert: Data) {
    guard links[l.endpoint] === l else { return }
    if t == "kdeconnect.identity" {
      var cn: CFString?
      guard let id = b["deviceId"] as? String, kValidID(id), id != keys?.id,
        l.expected == nil || l.expected == id, sessions[id] == nil,
        let c = SecCertificateCreateWithData(nil, cert as CFData),
        SecCertificateCopyCommonName(c, &cn) == errSecSuccess, cn as String? == id,
        kInt(b["protocolVersion"]) == 8, let type = b["deviceType"] as? String,
        ["phone", "tablet"].contains(type),
        let caps = b["outgoingCapabilities"] as? [String], caps.contains("kdeconnect.battery"),
        let name = b["deviceName"] as? String, !name.isEmpty, name.utf8.count < 128,
        name.rangeOfCharacter(from: .controlCharacters) == nil
      else {
        l.stop()
        return
      }
      if let pin = pins[id] {
        guard pin.digest == kHash(cert) else {
          l.stop()
          publish("设备证书与配对记录不一致，已拒绝连接。")
          return
        }
        if pin.endpoint != l.endpoint {
          var new = pins
          new[id] = Pin(name: name, type: type, digest: pin.digest, endpoint: l.endpoint)
          _ = save(new)
        }
      }
      kDiscoveryLog.notice("Android battery peer ready for pairing")
      sessions[id] = l
      certs[id] = cert
      manual.remove(l.endpoint)
      peers[id] = Peer(id: id, name: name, type: type, paired: pins[id] != nil, connected: true)
      publish()
      return
    }
    guard let id = sessions.first(where: { $0.value === l })?.key else { return }
    if t == "kdeconnect.pair", let yes = kBool(b["pair"]) {
      if !yes {
        if pins[id] != nil {
          unpin(id, notify: false)
        } else {
          clear(id)
          publish()
        }
      } else if pins[id] != nil {
        l.pair(false)
        unpin(id, notify: false)
      } else if timeouts[id] != nil {
        guard peers[id]?.incoming == false, b["timestamp"] == nil else {
          reject(id)
          return
        }
        acknowledged.insert(id)
        if peers[id]?.confirmed == true, !finish(id) {
          reject(id)
          return
        }
        publish()
      } else if let time = kInt(b["timestamp"]),
        abs(Double(time) - Date().timeIntervalSince1970) <= 1800,
        startCode(id, time: time, incoming: true)
      {
        publish()
      } else {
        l.pair(false)
      }
    } else if t == "kdeconnect.battery", pins[id] != nil || acknowledged.contains(id),
      let level = kInt(b["currentCharge"]), (0...100).contains(level),
      let plugged = kBool(b["isCharging"])
    {
      // Android may send its only current snapshot before local confirmation.
      // Do not publish this snapshot unless this TLS session is verified.
      if pins[id] == nil {
        held[id] = (level, plugged, Date())
        return
      }
      peers[id]?.level = level
      peers[id]?.plugged = plugged
      peers[id]?.updated = Date()
      publish()
    }
  }
}
