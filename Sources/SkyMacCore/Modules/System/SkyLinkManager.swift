import Foundation
import AppKit
import Network
import CryptoKit
import Combine

public struct SkyLinkPeer: Identifiable, Equatable, Sendable {
    public let id: String
    public var name: String
    public var platform: String
    public var host: String
    public var port: UInt16
    public var lastSeen: Date
}

public struct SkyLinkEnvelope: Codable, Sendable {
    public let v: Int
    public let from: String
    public let name: String
    public let nonce: String
    public let ct: String
    public let tag: String
}

public struct SkyLinkPayload: Codable, Sendable {
    public let kind: String // "ping", "text", "image", "url", "file"
    public let text: String?
    public let dataB64: String?
    public let hash: String
}

private struct SkyLinkDiscoveryBeacon: Codable, Sendable {
    let magic: String
    let id: String
    let name: String
    let platform: String
    let port: UInt16
}

/// Encrypted LAN Universal Clipboard (Text + Full HD Images), Web Handoff, and File Drop bridge between macOS (and relayed iPhone Universal Clipboard) & Windows.
@MainActor
public final class SkyLinkManager: ObservableObject, SkyModule {
    public static let shared = SkyLinkManager()
    public let moduleID = "skylink"

    public nonisolated static let discoveryPort: UInt16 = 49588
    public nonisolated static let syncPort: UInt16 = 49589
    public nonisolated static let maxSyncBytes: Int = 15 * 1024 * 1024 // 15 MB

    @Published public var isEnabled: Bool {
        didSet {
            UserDefaults.standard.set(isEnabled, forKey: "skymymac_skylink_enabled")
            if isEnabled {
                startNetworking()
            } else {
                stopNetworking()
            }
        }
    }

    @Published public var pairingPIN: String {
        didSet {
            let digits = pairingPIN.filter(\.isNumber)
            let normalized = String(digits.prefix(6))
            if pairingPIN != normalized {
                pairingPIN = normalized
                return
            }
            if normalized.count == 6 {
                UserDefaults.standard.set(normalized, forKey: "skymymac_skylink_pin")
            }
        }
    }

    @Published public var autoOpenHandoffLinks: Bool {
        didSet {
            UserDefaults.standard.set(autoOpenHandoffLinks, forKey: "skymymac_skylink_auto_url")
        }
    }

    @Published public private(set) var peers: [SkyLinkPeer] = []
    @Published public private(set) var lastStatus: String?
    @Published public private(set) var lastReceivedHandoffURL: URL?

    public var localLANIP: String {
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let firstAddr = ifaddr else { return "127.0.0.1" }
        defer { freeifaddrs(ifaddr) }
        var fallback = "127.0.0.1"
        var ptr: UnsafeMutablePointer<ifaddrs>? = firstAddr
        while let cur = ptr {
            let flags = Int32(cur.pointee.ifa_flags)
            let addr = cur.pointee.ifa_addr
            if (flags & (IFF_UP | IFF_RUNNING | IFF_LOOPBACK)) == (IFF_UP | IFF_RUNNING),
               let addr, addr.pointee.sa_family == UInt8(AF_INET) {
                var hostname = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                if getnameinfo(addr, socklen_t(addr.pointee.sa_len), &hostname, socklen_t(hostname.count), nil, 0, NI_NUMERICHOST) == 0 {
                    let ip = String(cString: hostname)
                    let name = String(cString: cur.pointee.ifa_name)
                    if name == "en0" || name == "en1" { return ip }
                    fallback = ip
                }
            }
            ptr = cur.pointee.ifa_next
        }
        return fallback
    }

    public let deviceID: String
    public let deviceName: String

    private var tcpListener: NWListener?
    private var udpFD: Int32 = -1
    private var udpReadSource: DispatchSourceRead?
    private var beaconTimer: Timer?
    private var clipboardTimer: Timer?
    private var lastChangeCount: Int = NSPasteboard.general.changeCount
    private var lastAppliedRemoteHash: String = ""
    private var lastSentHash: String = ""
    private var verifiedPeerIDs: Set<String> = []
    private var seenNonces: Set<String> = []
    private var failedTCPAuthByIP: [String: (count: Int, lockedUntil: Date)] = [:]

    private init() {
        if let savedID = UserDefaults.standard.string(forKey: "skymymac_skylink_device_id") {
            self.deviceID = savedID
        } else {
            let newID = UUID().uuidString
            UserDefaults.standard.set(newID, forKey: "skymymac_skylink_device_id")
            self.deviceID = newID
        }
        self.deviceName = Host.current().localizedName ?? "Mac"
        self.isEnabled = UserDefaults.standard.bool(forKey: "skymymac_skylink_enabled")
        if let savedPIN = UserDefaults.standard.string(forKey: "skymymac_skylink_pin"), savedPIN.count == 6 {
            self.pairingPIN = savedPIN
        } else {
            let randomPIN = String(format: "%06d", Int.random(in: 100000...999999))
            UserDefaults.standard.set(randomPIN, forKey: "skymymac_skylink_pin")
            self.pairingPIN = randomPIN
        }
        if UserDefaults.standard.object(forKey: "skymymac_skylink_auto_url") != nil {
            self.autoOpenHandoffLinks = UserDefaults.standard.bool(forKey: "skymymac_skylink_auto_url")
        } else {
            self.autoOpenHandoffLinks = false
        }
    }

    public func start() {
        if isEnabled {
            startNetworking()
        }
    }

    public func stop() {
        stopNetworking()
    }

    public func setPopoverVisible(_ visible: Bool) {
        if visible && isEnabled {
            pruneStalePeers()
            broadcastDiscoveryBeacon()
        }
    }

    public func regeneratePIN() {
        pairingPIN = String(format: "%06d", Int.random(in: 100000...999999))
        lastStatus = tr("Đã tạo mã PIN ghép đôi mới.", "Generated new pairing PIN.")
    }

    public func addManualPeer(ip: String) {
        let trimmed = ip.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let peerID = "manual-\(trimmed)"
        let peer = SkyLinkPeer(
            id: peerID,
            name: "Windows (\(trimmed))",
            platform: "windows",
            host: trimmed,
            port: Self.syncPort,
            lastSeen: Date()
        )
        upsertPeer(peer)
        sendPayload(SkyLinkPayload(kind: "ping", text: deviceName, dataB64: nil, hash: UUID().uuidString), to: [peer])
        lastStatus = tr("Đã thêm máy \(trimmed) & gửi tín hiệu kết nối.", "Added \(trimmed) & sent ping.")
    }

    public func sendHandoffURL(_ rawURL: String) {
        var s = rawURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return }
        if !s.hasPrefix("http://") && !s.hasPrefix("https://") {
            s = "https://" + s
        }
        guard URL(string: s) != nil else { return }
        guard !peers.isEmpty else {
            lastStatus = tr("Chưa tìm thấy máy Windows nào cùng mạng Wi-Fi.", "No Windows peer discovered on Wi-Fi yet.")
            return
        }
        let payload = SkyLinkPayload(kind: "url", text: s, dataB64: nil, hash: Self.sha256Hex(Data(s.utf8)))
        sendPayload(payload, to: peers)
        lastStatus = tr("Đã gửi link Handoff sang \(peers.count) thiết bị!", "Sent Handoff link to \(peers.count) device(s)!")
    }

    public func pickAndSendFile(modalHook: ((Bool) -> Void)? = nil) {
        guard !peers.isEmpty else {
            lastStatus = tr("Chưa có máy Windows kết nối để gửi tệp.", "No connected Windows peer to send file.")
            return
        }
        modalHook?(true)
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.prompt = tr("Gửi sang Windows", "Send to Windows")
        let resp = panel.runModal()
        modalHook?(false)
        guard resp == .OK, let url = panel.url else { return }

        guard let data = try? Data(contentsOf: url), data.count <= Self.maxSyncBytes else {
            lastStatus = tr("Tệp vượt quá giới hạn gửi nhanh 15 MB.", "File exceeds 15 MB quick-transfer limit.")
            return
        }
        let payload = SkyLinkPayload(
            kind: "file",
            text: url.lastPathComponent,
            dataB64: data.base64EncodedString(),
            hash: Self.sha256Hex(data)
        )
        sendPayload(payload, to: peers)
        lastStatus = tr("Đã gửi tệp '\(url.lastPathComponent)' sang Windows!", "Sent '\(url.lastPathComponent)' to Windows!")
    }

    // MARK: - Crypto Helpers (Unit-testable & Cross-Platform AES-256-GCM)

    public nonisolated static func isSafeHandoffURL(_ raw: String) -> URL? {
        guard let url = URL(string: raw.trimmingCharacters(in: .whitespacesAndNewlines)),
              let scheme = url.scheme?.lowercased(),
              (scheme == "http" || scheme == "https"),
              let host = url.host, !host.isEmpty,
              url.user == nil, url.password == nil else {
            return nil
        }
        return url
    }

    public nonisolated static func isSensitivePasteboard(_ pb: NSPasteboard) -> Bool {
        let concealedTypes = [
            NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType"),
            NSPasteboard.PasteboardType("org.nspasteboard.AutoGeneratedType"),
            NSPasteboard.PasteboardType("org.nspasteboard.TransientType"),
            NSPasteboard.PasteboardType("com.agilebits.onepassword"),
            NSPasteboard.PasteboardType("de.petermaurer.TransientPasteboardType")
        ]
        if let types = pb.types, types.contains(where: { concealedTypes.contains($0) }) {
            return true
        }
        return false
    }

    public nonisolated static func deriveKey(fromPIN pin: String) -> SymmetricKey {
        let material = Data(("SkyMyMac-SkyLink-v1:" + pin).utf8)
        let digest = SHA256.hash(data: material)
        return SymmetricKey(data: digest)
    }

    public nonisolated static func envelopeAAD(v: Int, from: String, name: String) -> Data {
        Data("\(v)|\(from)|\(name)".utf8)
    }

    public nonisolated static func sha256Hex(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    public nonisolated static func encryptPayload(
        _ payload: SkyLinkPayload,
        pin: String,
        fromID: String,
        fromName: String
    ) throws -> Data {
        let key = deriveKey(fromPIN: pin)
        let plain = try JSONEncoder().encode(payload)
        let nonce = AES.GCM.Nonce()
        let aad = envelopeAAD(v: 1, from: fromID, name: fromName)
        let sealed = try AES.GCM.seal(plain, using: key, nonce: nonce, authenticating: aad)
        let env = SkyLinkEnvelope(
            v: 1,
            from: fromID,
            name: fromName,
            nonce: Data(nonce).base64EncodedString(),
            ct: sealed.ciphertext.base64EncodedString(),
            tag: sealed.tag.base64EncodedString()
        )
        return try JSONEncoder().encode(env)
    }

    public nonisolated static func decryptEnvelope(_ data: Data, pin: String) throws -> (envelope: SkyLinkEnvelope, payload: SkyLinkPayload) {
        let env = try JSONDecoder().decode(SkyLinkEnvelope.self, from: data)
        guard env.v == 1 else {
            throw NSError(domain: "SkyLink", code: -3, userInfo: [NSLocalizedDescriptionKey: "Unsupported SkyLink envelope version"])
        }
        guard let nonceData = Data(base64Encoded: env.nonce),
              let ctData = Data(base64Encoded: env.ct),
              let tagData = Data(base64Encoded: env.tag) else {
            throw NSError(domain: "SkyLink", code: -2, userInfo: [NSLocalizedDescriptionKey: "Invalid base64 envelope"])
        }
        let key = deriveKey(fromPIN: pin)
        let nonce = try AES.GCM.Nonce(data: nonceData)
        let box = try AES.GCM.SealedBox(nonce: nonce, ciphertext: ctData, tag: tagData)
        let aad = envelopeAAD(v: env.v, from: env.from, name: env.name)
        let plain = try AES.GCM.open(box, using: key, authenticating: aad)
        let payload = try JSONDecoder().decode(SkyLinkPayload.self, from: plain)
        return (env, payload)
    }

    // MARK: - Networking (UDP Broadcast Discovery + Framed TCP 49589)

    private func startNetworking() {
        stopNetworking()
        startTCPListener()
        startUDPDiscoverySocket()

        lastChangeCount = NSPasteboard.general.changeCount
        let bTimer = Timer(timeInterval: 4.5, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.pruneStalePeers()
                self?.broadcastDiscoveryBeacon()
            }
        }
        RunLoop.main.add(bTimer, forMode: .common)
        beaconTimer = bTimer
        broadcastDiscoveryBeacon()

        let cTimer = Timer(timeInterval: 0.85, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.checkLocalClipboardForOutgoingSync()
            }
        }
        RunLoop.main.add(cTimer, forMode: .common)
        clipboardTimer = cTimer
        lastStatus = tr("Đang lắng nghe kết nối SkyLink trên mạng Wi-Fi/LAN...", "Listening for SkyLink peers on Wi-Fi/LAN...")
    }

    private func stopNetworking() {
        beaconTimer?.invalidate()
        beaconTimer = nil
        clipboardTimer?.invalidate()
        clipboardTimer = nil
        tcpListener?.cancel()
        tcpListener = nil
        // Close UDP fd exclusively via DispatchSource cancelHandler to prevent use-after-close race
        if let src = udpReadSource {
            udpReadSource = nil
            udpFD = -1
            src.cancel()
        } else if udpFD >= 0 {
            close(udpFD)
            udpFD = -1
        }
        peers.removeAll()
        verifiedPeerIDs.removeAll()
    }

    private func startTCPListener() {
        guard let port = NWEndpoint.Port(rawValue: Self.syncPort),
              let listener = try? NWListener(using: .tcp, on: port) else { return }
        listener.newConnectionHandler = { conn in
            conn.start(queue: .global(qos: .userInitiated))
            // Guard against idle Slowloris TCP connections
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 25) {
                conn.cancel()
            }
            Self.readFramedPacket(from: conn) { data, remoteHost in
                conn.cancel()
                guard let data else { return }
                Task { @MainActor in
                    SkyLinkManager.shared.handleIncomingEncryptedFrame(data, remoteHost: remoteHost)
                }
            }
        }
        listener.start(queue: .global(qos: .userInitiated))
        tcpListener = listener
    }

    private nonisolated static func readFramedPacket(from conn: NWConnection, completion: @escaping @Sendable (Data?, String?) -> Void) {
        let remoteHost: String? = {
            if case let .hostPort(host, _) = conn.endpoint {
                return "\(host)".split(separator: "%").first.map(String.init)
            }
            return nil
        }()
        conn.receive(minimumIncompleteLength: 4, maximumLength: 4) { header, _, _, err in
            guard err == nil, let header, header.count == 4 else {
                completion(nil, remoteHost)
                return
            }
            let len = header.reduce(0) { ($0 << 8) | Int($1) }
            // Accommodate 15 MB payload + double-base64 envelope overhead (~28 MB wire ceiling)
            guard len > 0, len <= Self.maxSyncBytes * 2 else {
                completion(nil, remoteHost)
                return
            }
            receiveExact(from: conn, remaining: len, accumulated: Data()) { body in
                completion(body, remoteHost)
            }
        }
    }

    private nonisolated static func receiveExact(
        from conn: NWConnection,
        remaining: Int,
        accumulated: Data,
        completion: @escaping @Sendable (Data?) -> Void
    ) {
        guard remaining > 0 else {
            completion(accumulated)
            return
        }
        conn.receive(minimumIncompleteLength: 1, maximumLength: min(remaining, 65536)) { chunk, _, isComplete, err in
            guard err == nil, let chunk, !chunk.isEmpty else {
                completion(nil)
                return
            }
            var acc = accumulated
            acc.append(chunk)
            let left = remaining - chunk.count
            if left <= 0 {
                completion(acc)
            } else if isComplete {
                completion(nil)
            } else {
                receiveExact(from: conn, remaining: left, accumulated: acc, completion: completion)
            }
        }
    }

    private func startUDPDiscoverySocket() {
        let fd = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP)
        guard fd >= 0 else { return }
        var yes: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &yes, socklen_t(MemoryLayout<Int32>.size))
        setsockopt(fd, SOL_SOCKET, SO_REUSEPORT, &yes, socklen_t(MemoryLayout<Int32>.size))
        setsockopt(fd, SOL_SOCKET, SO_BROADCAST, &yes, socklen_t(MemoryLayout<Int32>.size))

        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = Self.discoveryPort.bigEndian
        addr.sin_addr.s_addr = INADDR_ANY.bigEndian

        let bindRes = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard bindRes == 0 else {
            close(fd)
            return
        }
        let flags = fcntl(fd, F_GETFL, 0)
        _ = fcntl(fd, F_SETFL, flags | O_NONBLOCK)
        udpFD = fd

        let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: .global(qos: .utility))
        source.setCancelHandler {
            close(fd)
        }
        let myID = self.deviceID
        source.setEventHandler { [weak self] in
            var buf = [UInt8](repeating: 0, count: 2048)
            var sender = sockaddr_in()
            var senderLen = socklen_t(MemoryLayout<sockaddr_in>.size)
            let n = withUnsafeMutablePointer(to: &sender) { sPtr in
                sPtr.withMemoryRebound(to: sockaddr.self, capacity: 1) { saPtr in
                    recvfrom(fd, &buf, buf.count, 0, saPtr, &senderLen)
                }
            }
            guard n > 0 else { return }
            let data = Data(buf[0..<n])
            guard let beacon = try? JSONDecoder().decode(SkyLinkDiscoveryBeacon.self, from: data),
                  beacon.magic == "SKYLINK1",
                  beacon.port == Self.syncPort,
                  beacon.id != myID else { return }

            var ipBuf = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
            var inAddr = sender.sin_addr
            guard inet_ntop(AF_INET, &inAddr, &ipBuf, socklen_t(INET_ADDRSTRLEN)) != nil else { return }
            let hostIP = String(cString: ipBuf)
            let peer = SkyLinkPeer(
                id: beacon.id,
                name: beacon.name,
                platform: beacon.platform,
                host: hostIP,
                port: beacon.port,
                lastSeen: Date()
            )
            Task { @MainActor [weak self] in
                self?.upsertPeer(peer)
            }
        }
        source.resume()
        udpReadSource = source
    }

    private func broadcastDiscoveryBeacon() {
        guard udpFD >= 0 else { return }
        let beacon = SkyLinkDiscoveryBeacon(
            magic: "SKYLINK1",
            id: deviceID,
            name: deviceName,
            platform: "macos",
            port: Self.syncPort
        )
        guard let data = try? JSONEncoder().encode(beacon) else { return }
        var bcast = sockaddr_in()
        bcast.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        bcast.sin_family = sa_family_t(AF_INET)
        bcast.sin_port = Self.discoveryPort.bigEndian
        bcast.sin_addr.s_addr = INADDR_BROADCAST.bigEndian

        data.withUnsafeBytes { rawBuf in
            guard let base = rawBuf.baseAddress else { return }
            withUnsafePointer(to: &bcast) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                    _ = sendto(udpFD, base, data.count, 0, sa, socklen_t(MemoryLayout<sockaddr_in>.size))
                }
            }
        }
    }

    private func upsertPeer(_ peer: SkyLinkPeer) {
        if let idx = peers.firstIndex(where: { $0.id == peer.id || $0.host == peer.host }) {
            peers[idx] = peer
        } else {
            guard peers.count < 16 else { return }
            peers.append(peer)
            // Send an encrypted ping (zero user clipboard data) to verify matching PIN before allowing automatic clipboard sync
            if !peer.id.hasPrefix("manual-") && !verifiedPeerIDs.contains(peer.id) {
                let ping = SkyLinkPayload(kind: "ping", text: nil, dataB64: nil, hash: UUID().uuidString)
                sendPayload(ping, to: [peer])
            }
            lastStatus = tr("Tìm thấy \(peer.name) (\(peer.host)) — đang xác thực PIN...", "Found \(peer.name) (\(peer.host)) — verifying PIN...")
        }
    }

    private func pruneStalePeers() {
        let cutoff = Date().addingTimeInterval(-25)
        peers.removeAll { !$0.id.hasPrefix("manual-") && $0.lastSeen < cutoff }
    }

    // MARK: - Outgoing & Incoming Clipboard Sync

    private func checkLocalClipboardForOutgoingSync() {
        let pb = NSPasteboard.general
        guard pb.changeCount != lastChangeCount else { return }
        lastChangeCount = pb.changeCount
        let trustedTargets = peers.filter { $0.id.hasPrefix("manual-") || verifiedPeerIDs.contains($0.id) }
        guard isEnabled, pairingPIN.count == 6, !trustedTargets.isEmpty else { return }

        // Concealed / password manager types must NEVER leave the machine
        if Self.isSensitivePasteboard(pb) {
            return
        }

        if let str = pb.string(forType: .string), !str.isEmpty, str.utf8.count <= 3 * 1024 * 1024 {
            let hash = Self.sha256Hex(Data(str.utf8))
            guard hash != lastAppliedRemoteHash, hash != lastSentHash else { return }
            lastSentHash = hash
            let payload = SkyLinkPayload(kind: "text", text: str, dataB64: nil, hash: hash)
            sendPayload(payload, to: trustedTargets)
            return
        }

        if let tiff = pb.data(forType: .tiff),
           let rep = NSBitmapImageRep(data: tiff),
           let png = rep.representation(using: .png, properties: [:]),
           png.count <= 10 * 1024 * 1024 {
            let hash = Self.sha256Hex(png)
            guard hash != lastAppliedRemoteHash, hash != lastSentHash else { return }
            lastSentHash = hash
            let payload = SkyLinkPayload(kind: "image", text: nil, dataB64: png.base64EncodedString(), hash: hash)
            sendPayload(payload, to: trustedTargets)
        }
    }

    private func sendPayload(_ payload: SkyLinkPayload, to targets: [SkyLinkPeer]) {
        guard pairingPIN.count == 6,
              let encrypted = try? Self.encryptPayload(payload, pin: pairingPIN, fromID: deviceID, fromName: deviceName) else {
            return
        }
        var lenBE = UInt32(encrypted.count).bigEndian
        var framedBuf = Data(bytes: &lenBE, count: 4)
        framedBuf.append(encrypted)
        let framed = framedBuf

        for peer in targets {
            guard let port = NWEndpoint.Port(rawValue: peer.port) else { continue }
            let conn = NWConnection(host: NWEndpoint.Host(peer.host), port: port, using: .tcp)
            conn.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    conn.send(content: framed, completion: .contentProcessed { _ in
                        conn.cancel()
                    })
                case .failed, .cancelled:
                    conn.cancel()
                default:
                    break
                }
            }
            conn.start(queue: .global(qos: .userInitiated))
        }
    }

    private func handleIncomingEncryptedFrame(_ data: Data, remoteHost: String?) {
        guard isEnabled, pairingPIN.count == 6 else { return }
        let ipKey = remoteHost ?? "unknown"
        if let locked = failedTCPAuthByIP[ipKey], locked.lockedUntil > Date() {
            return
        }
        guard let (env, payload) = try? Self.decryptEnvelope(data, pin: pairingPIN),
              env.from != deviceID else {
            var rec = failedTCPAuthByIP[ipKey] ?? (0, .distantPast)
            rec.count += 1
            if rec.count >= 5 { rec.lockedUntil = Date().addingTimeInterval(60) }
            failedTCPAuthByIP[ipKey] = rec
            lastStatus = tr("Nhận gói tin nhưng khác mã PIN ghép đôi 6 số.", "Received packet with mismatched 6-digit PIN.")
            return
        }
        failedTCPAuthByIP.removeValue(forKey: ipKey)

        // Replay protection: reject duplicate nonces
        guard !seenNonces.contains(env.nonce) else { return }
        seenNonces.insert(env.nonce)
        if seenNonces.count > 256 { seenNonces.removeAll(keepingCapacity: true); seenNonces.insert(env.nonce) }

        // Mark peer as cryptographically verified (proved knowledge of matching PIN)
        let wasVerified = verifiedPeerIDs.contains(env.from)
        verifiedPeerIDs.insert(env.from)

        if let host = remoteHost, !host.isEmpty {
            let verifiedPeer = SkyLinkPeer(
                id: env.from,
                name: env.name,
                platform: "windows",
                host: host,
                port: Self.syncPort,
                lastSeen: Date()
            )
            upsertPeer(verifiedPeer)
            if payload.kind == "ping" && !wasVerified {
                let pong = SkyLinkPayload(kind: "ping", text: nil, dataB64: nil, hash: UUID().uuidString)
                sendPayload(pong, to: [verifiedPeer])
            }
        }

        switch payload.kind {
        case "ping":
            lastStatus = tr("Đã xác thực kết nối với \(env.name)!", "Verified encrypted link with \(env.name)!")
        case "text":
            guard let text = payload.text, !text.isEmpty, payload.hash != lastAppliedRemoteHash else { return }
            lastAppliedRemoteHash = payload.hash
            let pb = NSPasteboard.general
            pb.clearContents()
            pb.setString(text, forType: .string)
            lastChangeCount = pb.changeCount
            lastStatus = tr("📋 Đã nhận văn bản từ \(env.name)", "📋 Synced text from \(env.name)")
        case "image":
            guard let b64 = payload.dataB64,
                  let imgData = Data(base64Encoded: b64),
                  let image = NSImage(data: imgData),
                  payload.hash != lastAppliedRemoteHash else { return }
            lastAppliedRemoteHash = payload.hash
            let pb = NSPasteboard.general
            pb.clearContents()
            pb.writeObjects([image])
            lastChangeCount = pb.changeCount
            lastStatus = tr("🖼 Đã nhận ảnh Clipboard từ \(env.name)", "🖼 Synced clipboard image from \(env.name)")
        case "url":
            // Strictly allow only http/https URLs — blocks file://, smb://, shortcuts:// execution
            guard let raw = payload.text, let url = Self.isSafeHandoffURL(raw) else { return }
            lastReceivedHandoffURL = url
            if autoOpenHandoffLinks {
                NSWorkspace.shared.open(url)
            }
            HUDToastManager.shared.show(icon: "safari", title: tr("Handoff từ \(env.name)", "Handoff from \(env.name)"))
            lastStatus = tr("🌐 Đã nhận link Handoff từ \(env.name)", "🌐 Received Handoff URL from \(env.name)")
        case "file":
            guard let name = payload.text,
                  let b64 = payload.dataB64,
                  let fileData = Data(base64Encoded: b64) else { return }
            let safeName = SkyLinkWebPortal.sanitizeFilename(name)
            let downloads = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
                ?? FileManager.default.temporaryDirectory
            if let dest = try? SkyLinkWebPortal.saveUpload(fileData, name: safeName, directory: downloads) {
                NSWorkspace.shared.activateFileViewerSelecting([dest])
                HUDToastManager.shared.show(icon: "arrow.down.doc.fill", title: dest.lastPathComponent)
                lastStatus = tr("📥 Đã lưu tệp '\(dest.lastPathComponent)' vào Tải về!", "📥 Saved '\(dest.lastPathComponent)' to Downloads!")
            }
        default:
            break
        }
    }
}
