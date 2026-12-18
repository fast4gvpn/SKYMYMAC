import Foundation
import AppKit
import Network
import CoreImage
import Combine
import Security
import Darwin

/// Local LAN HTTP Web Drop Portal so Android, iOS, iPad, Windows, and Mac can share files & clipboard via QR Code with zero app install.
@MainActor
public final class SkyLinkWebPortal: ObservableObject {
    public static let shared = SkyLinkWebPortal()

    public nonisolated static let webPort: UInt16 = 49590
    public nonisolated static let maxUploadBytes: Int = 100 * 1024 * 1024 // 100 MB (streamed to disk)
    public nonisolated static let maxClipBytes: Int = 1 * 1024 * 1024 // 1 MB cap for /clip in RAM
    public nonisolated static let maxConnections: Int = 8
    public nonisolated static let idleTimeoutSeconds: TimeInterval = 25.0

    @Published public private(set) var isRunning: Bool = false
    @Published public private(set) var sharedFiles: [URL] = []
    @Published public private(set) var lastPortalMessage: String?

    private var listener: NWListener?
    private let queue = DispatchQueue(label: "com.skymymac.skylink.webportal", qos: .userInitiated)
    private nonisolated(unsafe) var activeConnections = 0 // accessed only on queue
    private nonisolated(unsafe) var sessionToken: String = SkyLinkWebPortal.generateSessionToken()
    private nonisolated(unsafe) var failedAttemptsByIP: [String: (count: Int, lockedUntil: Date)] = [:] // accessed only on queue

    private static let sharedCIContext = CIContext(options: nil)
    private var cachedQRURL: String = ""
    private var cachedQRSize: CGFloat = 0
    private var cachedQRImage: NSImage?

    private init() {}

    public nonisolated static func generateSessionToken() -> String {
        var bytes = [UInt8](repeating: 0, count: 16)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        return Data(bytes).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    public nonisolated static func constantTimeEqual(_ a: String, _ b: String) -> Bool {
        let ab = Array(a.utf8)
        let bb = Array(b.utf8)
        guard ab.count == bb.count, !ab.isEmpty else { return false }
        var diff: UInt8 = 0
        for i in 0..<ab.count { diff |= ab[i] ^ bb[i] }
        return diff == 0
    }

    public nonisolated static func sanitizeFilename(_ raw: String) -> String {
        // Strip NUL and all ASCII control characters first so POSIX open() cannot truncate extensions
        let noCtrl = String(raw.unicodeScalars.filter { $0.value >= 0x20 && $0.value != 0x7F })
        let base = URL(fileURLWithPath: noCtrl.replacingOccurrences(of: "\\", with: "/")).lastPathComponent
        var cleaned = base
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: ":", with: "_")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        while cleaned.hasPrefix(".") { cleaned.removeFirst() }
        if cleaned.isEmpty || cleaned == "." || cleaned == ".." {
            return "file.bin"
        }
        return String(cleaned.prefix(180))
    }

    public nonisolated static func escapeHTML(_ raw: String) -> String {
        raw.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&#39;")
    }

    public var portalURLString: String {
        let ip = SkyLinkManager.shared.localLANIP
        return "http://\(ip):\(Self.webPort)/?token=\(sessionToken)"
    }

    public func qrCodeImage(size: CGFloat = 140) -> NSImage? {
        let urlStr = portalURLString
        if cachedQRURL == urlStr, cachedQRSize == size, let img = cachedQRImage {
            return img
        }
        guard let data = urlStr.data(using: .utf8),
              let filter = CIFilter(name: "CIQRCodeGenerator") else { return nil }
        filter.setValue(data, forKey: "inputMessage")
        filter.setValue("M", forKey: "inputCorrectionLevel")
        guard let output = filter.outputImage else { return nil }
        let scale = max(1, size / max(1, output.extent.width))
        let transformed = output.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        guard let cg = Self.sharedCIContext.createCGImage(transformed, from: transformed.extent) else { return nil }
        let img = NSImage(cgImage: cg, size: NSSize(width: size, height: size))
        cachedQRURL = urlStr
        cachedQRSize = size
        cachedQRImage = img
        return img
    }

    public func toggle() {
        if isRunning { stop() } else { start() }
    }

    public func start() {
        guard !isRunning else { return }
        // Rotate fresh 128-bit session token on every activation (isolated from SkyLink 6-digit PIN)
        let freshToken = Self.generateSessionToken()
        sessionToken = freshToken
        cachedQRImage = nil

        guard let port = NWEndpoint.Port(rawValue: Self.webPort),
              let newListener = try? NWListener(using: .tcp, on: port) else {
            lastPortalMessage = tr("Không mở được cổng Web Drop \(Self.webPort).", "Could not bind Web Drop port \(Self.webPort).")
            return
        }
        newListener.newConnectionHandler = { [weak self] conn in
            guard let self else { conn.cancel(); return }
            guard self.activeConnections < Self.maxConnections else { conn.cancel(); return }
            self.activeConnections += 1
            self.handleConnection(conn, expectedToken: freshToken)
        }
        newListener.stateUpdateHandler = { [weak self] state in
            Task { @MainActor [weak self] in
                switch state {
                case .ready:
                    self?.isRunning = true
                    self?.lastPortalMessage = tr("Đã bật cổng Web Drop LAN (Android / iOS / Windows)", "LAN Web Drop active (Android / iOS / Windows)")
                case .failed(let err):
                    self?.isRunning = false
                    self?.lastPortalMessage = err.localizedDescription
                case .cancelled:
                    self?.isRunning = false
                default:
                    break
                }
            }
        }
        newListener.start(queue: queue)
        listener = newListener
    }

    public func stop() {
        listener?.cancel()
        listener = nil
        isRunning = false
        queue.async { [weak self] in
            self?.failedAttemptsByIP.removeAll()
        }
    }

    public func pickFilesToShare() {
        NSApp.activate(ignoringOtherApps: true)
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        panel.prompt = tr("Chia sẻ qua Web", "Share via Web")
        if panel.runModal() == .OK, !panel.urls.isEmpty {
            for u in panel.urls where !sharedFiles.contains(u) {
                sharedFiles.append(u)
            }
            if !isRunning { start() }
        }
    }

    public func clearSharedFiles() {
        sharedFiles.removeAll()
    }

    private nonisolated func remoteIP(of conn: NWConnection) -> String {
        if case let .hostPort(host, _) = conn.endpoint {
            return "\(host)".split(separator: "%").first.map(String.init) ?? "unknown"
        }
        return "unknown"
    }

    private nonisolated func isIPRateLimited(_ ip: String) -> Bool {
        guard let rec = failedAttemptsByIP[ip] else { return false }
        if rec.lockedUntil > Date() { return true }
        failedAttemptsByIP.removeValue(forKey: ip)
        return false
    }

    private nonisolated func recordAuthFailure(for ip: String) {
        let now = Date()
        var entry = failedAttemptsByIP[ip] ?? (0, .distantPast)
        entry.count += 1
        if entry.count >= 5 {
            entry.lockedUntil = now.addingTimeInterval(60)
        }
        failedAttemptsByIP[ip] = entry
    }

    private nonisolated func clearAuthFailure(for ip: String) {
        failedAttemptsByIP.removeValue(forKey: ip)
    }

    private nonisolated static func headerValue(_ name: String, in header: String) -> String? {
        let needle = name.lowercased() + ":"
        for line in header.split(whereSeparator: \.isNewline) {
            if line.lowercased().hasPrefix(needle) {
                return line.dropFirst(needle.count).trimmingCharacters(in: .whitespaces)
            }
        }
        return nil
    }

    private final class PortalConnState: @unchecked Sendable {
        var buffer = Data()
        var authenticated = false
        var uploadFile: FileHandle?
        var uploadURL: URL?
        var uploadLength = 0
        var received = 0
        var uploadHeader = ""
        var idleWork: DispatchWorkItem?
        var didDecrement = false

        func discardUpload() {
            try? uploadFile?.close()
            uploadFile = nil
            if let uploadURL { try? FileManager.default.removeItem(at: uploadURL) }
            uploadURL = nil
        }

        func cancelIdle() {
            idleWork?.cancel()
            idleWork = nil
        }

        func bumpIdle(on queue: DispatchQueue, timeout: TimeInterval, cancelHandler: @escaping @Sendable () -> Void) {
            idleWork?.cancel()
            let work = DispatchWorkItem(block: cancelHandler)
            idleWork = work
            queue.asyncAfter(deadline: .now() + timeout, execute: work)
        }
    }

    private nonisolated func handleConnection(_ conn: NWConnection, expectedToken: String) {
        let clientIP = remoteIP(of: conn)
        let connState = PortalConnState()
        let timeout = Self.idleTimeoutSeconds
        let workQueue = queue

        // Register state handler ONCE before starting connection (prevents race/double-decrement)
        conn.stateUpdateHandler = { [weak self] state in
            switch state {
            case .cancelled:
                connState.cancelIdle()
                connState.discardUpload()
                if !connState.didDecrement {
                    connState.didDecrement = true
                    self?.activeConnections = max(0, (self?.activeConnections ?? 1) - 1)
                }
            case .failed:
                conn.cancel()
            default:
                break
            }
        }
        conn.start(queue: workQueue)
        connState.bumpIdle(on: workQueue, timeout: timeout) { conn.cancel() }

        if isIPRateLimited(clientIP) {
            sendHTTP(conn, status: "429 Too Many Requests", contentType: "text/plain; charset=utf-8", body: Data("Too many failed attempts. Try again in 60s.".utf8))
            return
        }

        @Sendable func receiveMore() {
            conn.receive(minimumIncompleteLength: 1, maximumLength: 262_144) { [weak self] data, _, isComplete, error in
                guard let self else { conn.cancel(); return }
                connState.bumpIdle(on: workQueue, timeout: timeout) { conn.cancel() }
                if let file = connState.uploadFile {
                    do {
                        let chunk = data ?? Data()
                        guard chunk.count <= connState.uploadLength - connState.received else { connState.discardUpload(); conn.cancel(); return }
                        if !chunk.isEmpty {
                            try file.write(contentsOf: chunk)
                            connState.received += chunk.count
                        }
                        if connState.received == connState.uploadLength, let url = connState.uploadURL {
                            try file.close(); connState.uploadFile = nil; connState.uploadURL = nil
                            connState.cancelIdle()
                            self.routeRequest(conn: conn, header: connState.uploadHeader, body: Data(), uploadURL: url, expectedToken: expectedToken)
                            return
                        }
                    } catch { connState.discardUpload(); conn.cancel(); return }
                    if isComplete || error != nil { connState.discardUpload(); conn.cancel() } else { receiveMore() }
                    return
                }
                if let data, !data.isEmpty {
                    connState.buffer.append(data)
                }
                if connState.buffer.range(of: Data("\r\n\r\n".utf8)) == nil {
                    if connState.buffer.count > 16_384 || isComplete || error != nil { conn.cancel(); return }
                    receiveMore()
                    return
                }
                if let headerEnd = connState.buffer.range(of: Data("\r\n\r\n".utf8)) {
                    guard headerEnd.lowerBound <= 16_384 else { conn.cancel(); return }
                    let headerData = connState.buffer[..<headerEnd.lowerBound]
                    let headerStr = String(data: headerData, encoding: .utf8) ?? ""
                    let requestParts = headerStr.split(whereSeparator: \.isNewline).first?.split(separator: " ") ?? []
                    guard requestParts.count >= 2,
                          let target = URLComponents(string: "http://localhost" + requestParts[1]) else {
                        self.sendHTTP(conn, status: "400 Bad Request", contentType: "text/plain", body: Data("Bad Request".utf8))
                        return
                    }
                    let method = String(requestParts[0])
                    let path = target.path

                    if !connState.authenticated {
                        let qToken = target.queryItems?.first(where: { $0.name == "token" })?.value ?? ""
                        let hToken = Self.headerValue("X-SkyLink-Token", in: headerStr) ?? ""
                        let tokenOk = Self.constantTimeEqual(qToken, expectedToken) || Self.constantTimeEqual(hToken, expectedToken)
                        if !tokenOk {
                            self.recordAuthFailure(for: clientIP)
                            self.sendHTTP(conn, status: "403 Forbidden", contentType: "text/html; charset=utf-8", body: Data("<h3>Phiên SkyLink không hợp lệ hoặc đã hết hạn. Hãy quét lại mã QR trên máy Mac.</h3>".utf8))
                            return
                        }
                        // CSRF protection on mutating endpoints: require custom header and reject foreign Origin
                        if method == "POST" {
                            guard Self.constantTimeEqual(hToken, expectedToken) else {
                                self.sendHTTP(conn, status: "403 Forbidden", contentType: "text/plain", body: Data("Missing X-SkyLink-Token".utf8))
                                return
                            }
                            if let origin = Self.headerValue("Origin", in: headerStr),
                               let host = Self.headerValue("Host", in: headerStr),
                               let originURL = URL(string: origin),
                               let originHost = originURL.host {
                                let expectedHost = host.split(separator: ":").first.map(String.init) ?? host
                                if originHost.lowercased() != expectedHost.lowercased() {
                                    self.sendHTTP(conn, status: "403 Forbidden", contentType: "text/plain", body: Data("Cross-origin POST rejected".utf8))
                                    return
                                }
                            }
                        }
                        self.clearAuthFailure(for: clientIP)
                        connState.authenticated = true
                    }

                    guard let contentLength = Self.parseContentLength(headerStr) else {
                        self.sendHTTP(conn, status: "400 Bad Request", contentType: "text/plain", body: Data("Invalid Content-Length".utf8))
                        return
                    }
                    let isUpload = (method == "POST" && path == "/upload")
                    let maxAllowedBody = isUpload ? Self.maxUploadBytes : (method == "POST" && path == "/clip" ? Self.maxClipBytes : 0)
                    guard contentLength <= maxAllowedBody else {
                        self.sendHTTP(conn, status: "413 Payload Too Large", contentType: "text/plain; charset=utf-8", body: Data("Payload too large".utf8))
                        return
                    }

                    let bodyStart = headerEnd.upperBound
                    if isUpload {
                        do {
                            let url = FileManager.default.temporaryDirectory.appendingPathComponent("skylink-upload-\(UUID().uuidString)")
                            let fd = open(url.path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, 0o600)
                            guard fd >= 0 else { throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno)) }
                            connState.uploadURL = url
                            let file = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
                            connState.uploadFile = file
                            connState.uploadLength = contentLength
                            connState.uploadHeader = headerStr
                            let chunk = connState.buffer.subdata(in: bodyStart..<connState.buffer.count)
                            guard chunk.count <= contentLength else { connState.discardUpload(); conn.cancel(); return }
                            if !chunk.isEmpty { try file.write(contentsOf: chunk) }
                            connState.received = chunk.count
                            connState.buffer.removeAll(keepingCapacity: false)
                            if connState.received == connState.uploadLength {
                                try file.close(); connState.uploadFile = nil; connState.uploadURL = nil
                                connState.cancelIdle()
                                self.routeRequest(conn: conn, header: connState.uploadHeader, body: Data(), uploadURL: url, expectedToken: expectedToken)
                                return
                            }
                            if isComplete || error != nil { connState.discardUpload(); conn.cancel() } else { receiveMore() }
                            return
                        } catch { connState.discardUpload(); conn.cancel(); return }
                    }
                    if connState.buffer.count - bodyStart >= contentLength {
                        let body = connState.buffer.subdata(in: bodyStart..<(bodyStart + contentLength))
                        connState.cancelIdle()
                        self.routeRequest(conn: conn, header: headerStr, body: body, expectedToken: expectedToken)
                        return
                    }
                }
                if isComplete || error != nil {
                    conn.cancel()
                } else {
                    receiveMore()
                }
            }
        }
        receiveMore()
    }

    nonisolated static func parseContentLength(_ header: String) -> Int? {
        var length: Int?
        for line in header.split(whereSeparator: \.isNewline) {
            let lower = line.lowercased()
            if lower.hasPrefix("transfer-encoding:") { return nil }
            if lower.hasPrefix("content-length:") {
                let raw = line.dropFirst("content-length:".count).trimmingCharacters(in: .whitespaces)
                guard length == nil, !raw.isEmpty, raw.utf8.allSatisfy({ $0 >= 48 && $0 <= 57 }), let parsed = Int(raw) else { return nil }
                length = parsed
            }
        }
        return length ?? 0
    }

    private nonisolated func routeRequest(conn: NWConnection, header: String, body: Data, uploadURL: URL? = nil, expectedToken: String) {
        let firstLine = header.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
        let parts = firstLine.split(separator: " ")
        guard parts.count >= 2 else {
            if let uploadURL { try? FileManager.default.removeItem(at: uploadURL) }
            sendHTTP(conn, status: "400 Bad Request", contentType: "text/plain", body: Data("Bad Request".utf8))
            return
        }
        let method = String(parts[0])
        let rawTarget = String(parts[1])
        let comps = URLComponents(string: "http://localhost" + rawTarget)
        let path = comps?.path ?? "/"

        Task { @MainActor in
            if method == "GET" && path == "/" {
                let html = self.renderMobileHTML(token: expectedToken)
                self.sendHTTP(
                    conn,
                    status: "200 OK",
                    contentType: "text/html; charset=utf-8",
                    extraHeaders: "Content-Security-Policy: default-src 'self' 'unsafe-inline'\r\n",
                    body: Data(html.utf8)
                )
            } else if method == "GET" && path == "/clip" {
                let pb = NSPasteboard.general
                // Never leak password manager / concealed pasteboard entries over LAN HTTP
                let clip = SkyLinkManager.isSensitivePasteboard(pb) ? "" : (pb.string(forType: .string) ?? "")
                self.sendHTTP(conn, status: "200 OK", contentType: "text/plain; charset=utf-8", body: Data(clip.utf8))
            } else if method == "POST" && path == "/clip" {
                if let txt = String(data: body, encoding: .utf8), !txt.isEmpty {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(txt, forType: .string)
                    HUDToastManager.shared.show(icon: "doc.on.clipboard", title: tr("SkyLink Web: Đã nhận chữ vào Clipboard", "SkyLink Web: Clipboard received"), tint: Tone.good)
                    DynamicIslandManager.shared.showBanner(IslandBannerEvent(icon: "link", title: tr("Nhận chữ từ điện thoại", "Received text via SkyLink"), tintName: "cyan"))
                }
                self.sendHTTP(conn, status: "200 OK", contentType: "text/plain; charset=utf-8", body: Data("OK".utf8))
            } else if method == "POST" && path == "/upload" {
                let rawName = comps?.queryItems?.first(where: { $0.name == "name" })?.value ?? "file_\(Int(Date().timeIntervalSince1970))"
                let safeName = Self.sanitizeFilename(rawName)
                let dir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads/SkyLink")
                DispatchQueue.global(qos: .utility).async {
                    defer { if let uploadURL { try? FileManager.default.removeItem(at: uploadURL) } }
                    do {
                        let dest = try Self.saveUpload(uploadURL: uploadURL, body: body, name: safeName, directory: dir)
                        Task { @MainActor in
                            self.lastPortalMessage = tr("Đã nhận tệp: \(dest.lastPathComponent)", "Received file: \(dest.lastPathComponent)")
                            HUDToastManager.shared.show(icon: "arrow.down.doc.fill", title: tr("Đã nhận \(dest.lastPathComponent)", "Received \(dest.lastPathComponent)"), tint: Tone.good)
                        }
                        self.sendHTTP(conn, status: "200 OK", contentType: "text/plain", body: Data("SAVED".utf8))
                    } catch {
                        self.sendHTTP(conn, status: "500 Internal Server Error", contentType: "text/plain", body: Data("Unable to save file".utf8))
                    }
                }
            } else if method == "GET" && path.hasPrefix("/download/") {
                let idxStr = String(path.dropFirst("/download/".count))
                if let idx = Int(idxStr), idx >= 0, idx < self.sharedFiles.count {
                    let fileURL = self.sharedFiles[idx]
                    self.sendFile(conn, url: fileURL)
                    return
                }
                self.sendHTTP(conn, status: "404 Not Found", contentType: "text/plain", body: Data("Not Found".utf8))
            } else {
                self.sendHTTP(conn, status: "404 Not Found", contentType: "text/plain", body: Data("Not Found".utf8))
            }
        }
    }

    nonisolated static func saveUpload(_ data: Data, name: String, directory: URL) throws -> URL {
        try saveUpload(uploadURL: nil, body: data, name: name, directory: directory)
    }

    nonisolated static func saveUpload(uploadURL: URL?, body data: Data, name: String, directory: URL) throws -> URL {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let base = sanitizeFilename(name)
        for attempt in 0..<10 {
            let dest = directory.appendingPathComponent(attempt == 0 ? base : "\(UUID().uuidString)_\(base)")
            let fd = open(dest.path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, 0o600)
            if fd < 0 {
                if errno == EEXIST { continue }
                throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
            }
            let handle = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
            do {
                if let uploadURL {
                    let input = try FileHandle(forReadingFrom: uploadURL)
                    defer { try? input.close() }
                    while let chunk = try input.read(upToCount: 256 * 1024), !chunk.isEmpty { try handle.write(contentsOf: chunk) }
                } else { try handle.write(contentsOf: data) }
                try handle.close(); return dest
            } catch {
                try? handle.close()
                try? FileManager.default.removeItem(at: dest)
                throw error
            }
        }
        throw CocoaError(.fileWriteFileExists)
    }

    private nonisolated func sendFile(_ conn: NWConnection, url: URL) {
        DispatchQueue.global(qos: .utility).async {
            do {
                let file = try FileHandle(forReadingFrom: url)
                let size = try file.seekToEnd()
                try file.seek(toOffset: 0)
                let name = url.lastPathComponent.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? "file"
                let header = "HTTP/1.1 200 OK\r\nContent-Type: application/octet-stream\r\nX-Content-Type-Options: nosniff\r\nContent-Length: \(size)\r\nContent-Disposition: attachment; filename*=UTF-8''\(name)\r\nConnection: close\r\n\r\n"
                func sendNext() {
                    do {
                        guard let data = try file.read(upToCount: 256 * 1024), !data.isEmpty else { try? file.close(); conn.cancel(); return }
                        conn.send(content: data, completion: .contentProcessed { error in
                            if error != nil { try? file.close(); conn.cancel() }
                            else { DispatchQueue.global(qos: .utility).async { sendNext() } }
                        })
                    } catch { try? file.close(); conn.cancel() }
                }
                conn.send(content: Data(header.utf8), completion: .contentProcessed { error in
                    if error != nil { try? file.close(); conn.cancel() } else { sendNext() }
                })
            } catch { self.sendHTTP(conn, status: "404 Not Found", contentType: "text/plain", body: Data("Not Found".utf8)) }
        }
    }

    private nonisolated func sendHTTP(_ conn: NWConnection, status: String, contentType: String, extraHeaders: String = "", body: Data) {
        let header = "HTTP/1.1 \(status)\r\nContent-Type: \(contentType)\r\nX-Content-Type-Options: nosniff\r\nContent-Length: \(body.count)\r\n\(extraHeaders)Connection: close\r\n\r\n"
        var payload = Data(header.utf8)
        payload.append(body)
        conn.send(content: payload, completion: .contentProcessed { _ in
            conn.cancel()
        })
    }

    private func renderMobileHTML(token: String) -> String {
        let safeHost = Self.escapeHTML(Host.current().localizedName ?? "Mac")
        let fileRows: String = sharedFiles.enumerated().map { idx, url in
            let safe = Self.escapeHTML(url.lastPathComponent)
            return "<a class='file' href='/download/\(idx)?token=\(token)'>⬇ \(safe)</a>"
        }.joined(separator: "\n")

        let filesSection = sharedFiles.isEmpty
            ? "<p class='muted'>Chưa có tệp nào được chọn chia sẻ từ Mac.</p>"
            : fileRows

        return """
        <!doctype html><html lang="vi"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
        <title>SkyLink Drop — Mac ↔ Phone ↔ Windows</title>
        <style>
        body{font-family:-apple-system,system-ui,sans-serif;background:#0d1117;color:#f0f6fc;margin:0;padding:18px}
        .card{background:#161b22;border:1px solid #30363d;border-radius:14px;padding:16px;margin-bottom:14px}
        h2{margin:0 0 10px;font-size:18px} h3{margin:0 0 8px;font-size:15px;color:#58a6ff}
        textarea{width:100%;box-sizing:border-box;background:#0d1117;color:#fff;border:1px solid #30363d;border-radius:10px;padding:10px;font-size:14px}
        button,.file{display:inline-block;background:#238636;color:#fff;border:none;border-radius:10px;padding:10px 14px;font-weight:600;font-size:14px;margin-top:8px;text-decoration:none}
        .btn2{background:#1f6feb} .file{display:block;background:#21262d;border:1px solid #30363d;margin-top:6px}
        .muted{color:#8b949e;font-size:13px} #st{margin-top:8px;color:#3fb950;font-size:13px}
        </style></head><body>
        <h2>⚡ SkyLink Drop — \(safeHost)</h2>
        <div class="card"><h3>📤 Gửi Tệp / Ảnh lên Mac</h3>
        <input id="fi" type="file" multiple><br><button onclick="sendFiles()">Gửi lên Mac</button><div id="st"></div></div>
        <div class="card"><h3>📋 Đồng bộ Chữ / Link</h3>
        <textarea id="txt" rows="3" placeholder="Dán chữ hoặc link muốn gửi sang Mac..."></textarea><br>
        <button onclick="sendClip()">Gửi sang Mac</button>
        <button class="btn2" onclick="getClip()">Lấy từ Clipboard Mac</button></div>
        <div class="card"><h3>📥 Tệp đang chia sẻ từ Mac</h3>\(filesSection)</div>
        <script>
        const TOKEN='\(token)';
        async function sendFiles(){
          const files=document.getElementById('fi').files; if(!files.length) return;
          const st=document.getElementById('st');
          for(let i=0;i<files.length;i++){
            st.textContent='Đang gửi '+(i+1)+'/'+files.length+': '+files[i].name+'...';
            const r=await fetch('/upload?name='+encodeURIComponent(files[i].name),{method:'POST',headers:{'X-SkyLink-Token':TOKEN},body:files[i]});
            if(!r.ok){st.textContent='Lỗi: '+r.status; return;}
          }
          st.textContent='✅ Đã gửi xong '+files.length+' tệp vào Downloads/SkyLink!';
        }
        async function sendClip(){
          const t=document.getElementById('txt').value; if(!t) return;
          const r=await fetch('/clip',{method:'POST',headers:{'X-SkyLink-Token':TOKEN},body:t});
          document.getElementById('st').textContent=r.ok?'✅ Đã gửi vào Clipboard máy Mac!':'Lỗi: '+r.status;
        }
        async function getClip(){
          const r=await fetch('/clip',{headers:{'X-SkyLink-Token':TOKEN}});
          document.getElementById('txt').value=await r.text();
        }
        </script></body></html>
        """
    }
}
