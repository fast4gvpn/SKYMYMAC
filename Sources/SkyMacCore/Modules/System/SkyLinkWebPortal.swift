import Foundation
import AppKit
import Network
import CoreImage
import Combine

/// Local LAN HTTP Web Drop Portal so Android, iOS, iPad, Windows, and Mac can share files & clipboard via QR Code with zero app install.
@MainActor
public final class SkyLinkWebPortal: ObservableObject {
    public static let shared = SkyLinkWebPortal()

    public nonisolated static let webPort: UInt16 = 49590
    public nonisolated static let maxUploadBytes: Int = 100 * 1024 * 1024 // 100 MB

    @Published public private(set) var isRunning: Bool = false
    @Published public private(set) var sharedFiles: [URL] = []
    @Published public private(set) var lastPortalMessage: String?

    private var listener: NWListener?
    private let queue = DispatchQueue(label: "com.skymymac.skylink.webportal", qos: .userInitiated)

    private init() {}

    public var portalURLString: String {
        let ip = SkyLinkManager.shared.localLANIP
        let pin = SkyLinkManager.shared.pairingPIN
        return "http://\(ip):\(Self.webPort)/?pin=\(pin)"
    }

    public func qrCodeImage(size: CGFloat = 140) -> NSImage? {
        guard let data = portalURLString.data(using: .utf8),
              let filter = CIFilter(name: "CIQRCodeGenerator") else { return nil }
        filter.setValue(data, forKey: "inputMessage")
        filter.setValue("M", forKey: "inputCorrectionLevel")
        guard let output = filter.outputImage else { return nil }
        let scale = max(1, size / max(1, output.extent.width))
        let transformed = output.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        let ctx = CIContext(options: nil)
        guard let cg = ctx.createCGImage(transformed, from: transformed.extent) else { return nil }
        return NSImage(cgImage: cg, size: NSSize(width: size, height: size))
    }

    public func toggle() {
        if isRunning { stop() } else { start() }
    }

    public func start() {
        guard !isRunning else { return }
        guard let port = NWEndpoint.Port(rawValue: Self.webPort),
              let newListener = try? NWListener(using: .tcp, on: port) else {
            lastPortalMessage = tr("Không mở được cổng Web Drop \(Self.webPort).", "Could not bind Web Drop port \(Self.webPort).")
            return
        }
        newListener.newConnectionHandler = { [weak self] conn in
            self?.handleConnection(conn)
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

    private nonisolated func handleConnection(_ conn: NWConnection) {
        conn.start(queue: queue)
        var buffer = Data()

        func receiveMore() {
            conn.receive(minimumIncompleteLength: 1, maximumLength: 262_144) { [weak self] data, _, isComplete, error in
                guard let self else { conn.cancel(); return }
                if let data, !data.isEmpty {
                    buffer.append(data)
                }
                if buffer.count > Self.maxUploadBytes + 65_536 {
                    self.sendHTTP(conn, status: "413 Payload Too Large", contentType: "text/plain; charset=utf-8", body: Data("File too large (max 100MB)".utf8))
                    return
                }
                if let headerEnd = buffer.range(of: Data("\r\n\r\n".utf8)) {
                    let headerData = buffer[..<headerEnd.lowerBound]
                    let headerStr = String(data: headerData, encoding: .utf8) ?? ""
                    let contentLength = Self.parseContentLength(headerStr)
                    let bodyStart = headerEnd.upperBound
                    if buffer.count - bodyStart >= contentLength {
                        let body = buffer.subdata(in: bodyStart..<(bodyStart + contentLength))
                        self.routeRequest(conn: conn, header: headerStr, body: body)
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

    private nonisolated static func parseContentLength(_ header: String) -> Int {
        for line in header.split(whereSeparator: \.isNewline) {
            let lower = line.lowercased()
            if lower.hasPrefix("content-length:") {
                let raw = line.dropFirst("content-length:".count).trimmingCharacters(in: .whitespaces)
                return Int(raw) ?? 0
            }
        }
        return 0
    }

    private nonisolated func routeRequest(conn: NWConnection, header: String, body: Data) {
        let firstLine = header.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
        let parts = firstLine.split(separator: " ")
        guard parts.count >= 2 else {
            sendHTTP(conn, status: "400 Bad Request", contentType: "text/plain", body: Data("Bad Request".utf8))
            return
        }
        let method = String(parts[0])
        let rawTarget = String(parts[1])
        let comps = URLComponents(string: "http://localhost" + rawTarget)
        let path = comps?.path ?? "/"
        let queryPin = comps?.queryItems?.first(where: { $0.name == "pin" })?.value ?? ""

        Task { @MainActor in
            let expectedPin = SkyLinkManager.shared.pairingPIN
            guard queryPin == expectedPin else {
                self.sendHTTP(conn, status: "403 Forbidden", contentType: "text/html; charset=utf-8", body: Data("<h3>Sai mã PIN SkyLink. Hãy quét lại mã QR trên máy Mac.</h3>".utf8))
                return
            }

            if method == "GET" && path == "/" {
                let html = self.renderMobileHTML(pin: expectedPin)
                self.sendHTTP(conn, status: "200 OK", contentType: "text/html; charset=utf-8", body: Data(html.utf8))
            } else if method == "GET" && path == "/clip" {
                let clip = NSPasteboard.general.string(forType: .string) ?? ""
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
                let safeName = URL(fileURLWithPath: rawName).lastPathComponent.replacingOccurrences(of: "/", with: "_")
                let dir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads/SkyLink")
                try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                var dest = dir.appendingPathComponent(safeName.isEmpty ? "file.bin" : safeName)
                if FileManager.default.fileExists(atPath: dest.path) {
                    dest = dir.appendingPathComponent("\(Int(Date().timeIntervalSince1970))_\(dest.lastPathComponent)")
                }
                do {
                    try body.write(to: dest, options: .atomic)
                    self.lastPortalMessage = tr("Đã nhận tệp: \(dest.lastPathComponent)", "Received file: \(dest.lastPathComponent)")
                    HUDToastManager.shared.show(icon: "arrow.down.doc.fill", title: tr("Đã nhận \(dest.lastPathComponent)", "Received \(dest.lastPathComponent)"), tint: Tone.good)
                    DynamicIslandManager.shared.showBanner(IslandBannerEvent(icon: "arrow.down.circle.fill", title: dest.lastPathComponent, subtitle: tr("Đã lưu vào Downloads/SkyLink", "Saved to Downloads/SkyLink"), tintName: "green"))
                    self.sendHTTP(conn, status: "200 OK", contentType: "text/plain; charset=utf-8", body: Data("SAVED".utf8))
                } catch {
                    self.sendHTTP(conn, status: "500 Internal Server Error", contentType: "text/plain; charset=utf-8", body: Data(error.localizedDescription.utf8))
                }
            } else if method == "GET" && path.hasPrefix("/download/") {
                let idxStr = String(path.dropFirst("/download/".count))
                if let idx = Int(idxStr), idx >= 0, idx < self.sharedFiles.count {
                    let fileURL = self.sharedFiles[idx]
                    if let data = try? Data(contentsOf: fileURL) {
                        let fname = fileURL.lastPathComponent.replacingOccurrences(of: "\"", with: "")
                        self.sendHTTP(
                            conn,
                            status: "200 OK",
                            contentType: "application/octet-stream",
                            extraHeaders: "Content-Disposition: attachment; filename=\"\(fname)\"\r\n",
                            body: data
                        )
                        return
                    }
                }
                self.sendHTTP(conn, status: "404 Not Found", contentType: "text/plain", body: Data("Not Found".utf8))
            } else {
                self.sendHTTP(conn, status: "404 Not Found", contentType: "text/plain", body: Data("Not Found".utf8))
            }
        }
    }

    private nonisolated func sendHTTP(_ conn: NWConnection, status: String, contentType: String, extraHeaders: String = "", body: Data) {
        let header = "HTTP/1.1 \(status)\r\nContent-Type: \(contentType)\r\nContent-Length: \(body.count)\r\n\(extraHeaders)Connection: close\r\n\r\n"
        var payload = Data(header.utf8)
        payload.append(body)
        conn.send(content: payload, completion: .contentProcessed { _ in
            conn.cancel()
        })
    }

    private func renderMobileHTML(pin: String) -> String {
        let fileRows: String = sharedFiles.enumerated().map { idx, url in
            let safe = url.lastPathComponent
                .replacingOccurrences(of: "&", with: "&amp;")
                .replacingOccurrences(of: "<", with: "&lt;")
            return "<a class='file' href='/download/\(idx)?pin=\(pin)'>⬇ \(safe)</a>"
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
        <h2>⚡ SkyLink Drop — \(Host.current().localizedName ?? "Mac")</h2>
        <div class="card"><h3>📤 Gửi Tệp / Ảnh lên Mac</h3>
        <input id="fi" type="file" multiple><br><button onclick="sendFiles()">Gửi lên Mac</button><div id="st"></div></div>
        <div class="card"><h3>📋 Đồng bộ Chữ / Link</h3>
        <textarea id="txt" rows="3" placeholder="Dán chữ hoặc link muốn gửi sang Mac..."></textarea><br>
        <button onclick="sendClip()">Gửi sang Mac</button>
        <button class="btn2" onclick="getClip()">Lấy từ Clipboard Mac</button></div>
        <div class="card"><h3>📥 Tệp đang chia sẻ từ Mac</h3>\(filesSection)</div>
        <script>
        const PIN='\(pin)';
        async function sendFiles(){
          const files=document.getElementById('fi').files; if(!files.length) return;
          const st=document.getElementById('st');
          for(let i=0;i<files.length;i++){
            st.textContent='Đang gửi '+(i+1)+'/'+files.length+': '+files[i].name+'...';
            const r=await fetch('/upload?pin='+PIN+'&name='+encodeURIComponent(files[i].name),{method:'POST',body:files[i]});
            if(!r.ok){st.textContent='Lỗi: '+r.status; return;}
          }
          st.textContent='✅ Đã gửi xong '+files.length+' tệp vào Downloads/SkyLink!';
        }
        async function sendClip(){
          const t=document.getElementById('txt').value; if(!t) return;
          await fetch('/clip?pin='+PIN,{method:'POST',body:t});
          document.getElementById('st').textContent='✅ Đã gửi vào Clipboard máy Mac!';
        }
        async function getClip(){
          const r=await fetch('/clip?pin='+PIN);
          document.getElementById('txt').value=await r.text();
        }
        </script></body></html>
        """
    }
}
