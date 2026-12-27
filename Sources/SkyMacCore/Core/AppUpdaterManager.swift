import Foundation
import AppKit
import Combine

public enum AppUpdateState: Equatable, Sendable {
    case idle
    case checking
    case upToDate(String)
    case available(version: String, downloadURL: URL)
    case downloading(version: String)
    case installing(version: String)
    case failed(String)
}

/// Checks `https://github.com/fast4gvpn/SKYMYMAC/releases/latest` and performs 1-click in-place app updates.
@MainActor
public final class AppUpdaterManager: ObservableObject, SkyModule {
    public static let shared = AppUpdaterManager()
    public let moduleID = "app_updater"

    public static let repoSlug = "fast4gvpn/SKYMYMAC"
    public static let latestReleaseAPI = URL(string: "https://api.github.com/repos/fast4gvpn/SKYMYMAC/releases/latest")!
    public static let releasesWebURL = URL(string: "https://github.com/fast4gvpn/SKYMYMAC/releases")!

    @Published public private(set) var state: AppUpdateState = .idle
    @Published public private(set) var latestDownloadURL: URL?
    @Published public private(set) var latestVersionTag: String?
    private var periodicCheckTimer: Timer?
    @Published public var isAutoUpdateEnabled: Bool {
        didSet {
            UserDefaults.standard.set(isAutoUpdateEnabled, forKey: "skymymac_auto_update_github_v2")
            if isAutoUpdateEnabled {
                Task { @MainActor [weak self] in
                    await self?.checkForUpdates(silent: true, autoInstallIfNewer: true)
                }
            }
        }
    }

    public var currentVersion: String {
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? SkyLogger.appVersion
    }

    public var hasUpdateAvailable: Bool {
        if case .available = state { return true }
        return false
    }

    private init() {
        if UserDefaults.standard.object(forKey: "skymymac_auto_update_github_v2") != nil {
            self.isAutoUpdateEnabled = UserDefaults.standard.bool(forKey: "skymymac_auto_update_github_v2")
        } else {
            // Default false so background checks show the "⬆ v1.x.x" badge without unexpectedly restarting the app mid-work
            self.isAutoUpdateEnabled = false
        }
    }

    public func start() {
        // Quietly check GitHub Releases 8s after launch (auto-installs if user enabled Auto-Update)
        Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 8_000_000_000)
            guard let self else { return }
            await self.checkForUpdates(silent: true, autoInstallIfNewer: self.isAutoUpdateEnabled)
        }
        // Also re-check every 6 hours so Macs kept awake for days/weeks still pick up new releases automatically
        periodicCheckTimer?.invalidate()
        let timer = Timer(timeInterval: 6 * 3600, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                await self.checkForUpdates(silent: true, autoInstallIfNewer: self.isAutoUpdateEnabled)
            }
        }
        timer.tolerance = 600
        RunLoop.main.add(timer, forMode: .common)
        periodicCheckTimer = timer
    }

    public func stop() {
        periodicCheckTimer?.invalidate()
        periodicCheckTimer = nil
    }

    /// Validates that a remote update download URL uses HTTPS on an official GitHub release host.
    public nonisolated static func isTrustedReleaseURL(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https",
              let host = url.host?.lowercased() else { return false }
        return host == "github.com"
            || host == "objects.githubusercontent.com"
            || host == "release-assets.githubusercontent.com"
            || host.hasSuffix(".githubusercontent.com")
    }

    /// Selects the macOS `SkyMyMac.zip` asset from GitHub Releases, ignoring Windows `.zip` assets and untrusted hosts.
    public nonisolated static func selectMacOSZipAssetURL(from assets: [[String: Any]]) -> URL? {
        if let exact = assets.first(where: { ($0["name"] as? String ?? "").lowercased() == "skymymac.zip" }),
           let raw = exact["browser_download_url"] as? String,
           let url = URL(string: raw),
           isTrustedReleaseURL(url) {
            return url
        }
        let fallback = assets.first { asset in
            let name = (asset["name"] as? String ?? "").lowercased()
            return name.hasSuffix(".zip") && !name.contains("windows") && !name.contains("win64") && !name.contains("win32")
        }
        if let raw = fallback?["browser_download_url"] as? String,
           let url = URL(string: raw),
           isTrustedReleaseURL(url) {
            return url
        }
        return nil
    }

    /// Pure semantic version comparison (`"v1.3.2"` > `"1.3.1"` -> `true`). Rejects pre-release tags when comparing against stable.
    public nonisolated static func isRemoteNewer(remote: String, local: String) -> Bool {
        let stripLeadingV: (String) -> String = { raw in
            var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if s.hasPrefix("v") || s.hasPrefix("V") { s.removeFirst() }
            return s
        }
        let cleanRemote = stripLeadingV(remote)
        let cleanLocal = stripLeadingV(local)
        // Ignore pre-release tags (e.g. v2.3.0-beta.1) for automatic stable updates
        if cleanRemote.contains("-") && !cleanLocal.contains("-") {
            return false
        }
        let parseNums: (String) -> [Int] = { raw in
            let core = raw.split(separator: "-").first.map(String.init) ?? raw
            return core.split(separator: ".").map { Int($0) ?? 0 }
        }
        let r = parseNums(cleanRemote)
        let l = parseNums(cleanLocal)
        let count = max(r.count, l.count)
        for i in 0..<count {
            let rv = i < r.count ? r[i] : 0
            let lv = i < l.count ? l[i] : 0
            if rv != lv { return rv > lv }
        }
        return false
    }

    /// Resolves a writable target `.app` path, redirecting App Translocation or read-only DMG mounts to `/Applications/SkyMyMac.app`.
    public nonisolated static func resolveTargetAppPath(forBundlePath bundlePath: String) -> String {
        guard bundlePath.hasSuffix(".app") else { return "/Applications/SkyMyMac.app" }
        if bundlePath.contains("/AppTranslocation/") || bundlePath.hasPrefix("/Volumes/") {
            return "/Applications/SkyMyMac.app"
        }
        var st = statfs()
        if statfs(bundlePath, &st) == 0, (Int32(st.f_flags) & MNT_RDONLY) != 0 {
            return "/Applications/SkyMyMac.app"
        }
        return bundlePath
    }

    /// Verifies an extracted `.app` bundle has no escaping symlinks and matches the expected bundle identifier.
    public nonisolated static func validateExtractedBundle(at extractedApp: URL) throws {
        let fm = FileManager.default
        let appVals = try extractedApp.resourceValues(forKeys: [.isSymbolicLinkKey, .isDirectoryKey])
        guard appVals.isSymbolicLink != true, appVals.isDirectory == true else {
            throw NSError(domain: "SkyMyMacUpdater", code: 2, userInfo: [NSLocalizedDescriptionKey: "Gói cập nhật không phải thư mục .app hợp lệ."])
        }
        let execBinary = extractedApp.appendingPathComponent("Contents/MacOS/SkyMyMac")
        let execVals = try execBinary.resourceValues(forKeys: [.isSymbolicLinkKey, .isRegularFileKey])
        guard execVals.isSymbolicLink != true, execVals.isRegularFile == true, fm.isExecutableFile(atPath: execBinary.path) else {
            throw NSError(domain: "SkyMyMacUpdater", code: 2, userInfo: [NSLocalizedDescriptionKey: "Gói cập nhật không chứa SkyMyMac thực thi hợp lệ."])
        }
        let infoURL = extractedApp.appendingPathComponent("Contents/Info.plist")
        guard let info = NSDictionary(contentsOf: infoURL) as? [String: Any],
              (info["CFBundleIdentifier"] as? String) == "com.opensource.skymymac" else {
            throw NSError(domain: "SkyMyMacUpdater", code: 4, userInfo: [NSLocalizedDescriptionKey: "Bundle Identifier trong gói cập nhật không khớp SkyMyMac."])
        }
        let canonicalRoot = extractedApp.resolvingSymlinksInPath().standardizedFileURL.path
        if let enumerator = fm.enumerator(at: extractedApp, includingPropertiesForKeys: [.isSymbolicLinkKey]) {
            for case let fileURL as URL in enumerator {
                if (try? fileURL.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == true {
                    let target = fileURL.resolvingSymlinksInPath().standardizedFileURL.path
                    if target != canonicalRoot && !target.hasPrefix(canonicalRoot + "/") {
                        throw NSError(domain: "SkyMyMacUpdater", code: 5, userInfo: [NSLocalizedDescriptionKey: "Phát hiện symlink thoát khỏi gói cập nhật (bị chặn vì bảo mật)."])
                    }
                }
            }
        }
    }

    public func checkAndInstallIfAvailable() {
        if case .available(let ver, let url) = state {
            downloadAndInstall(version: ver, zipURL: url)
            return
        }
        Task { @MainActor [weak self] in
            await self?.checkForUpdates(silent: false, autoInstallIfNewer: true)
        }
    }

    public func forceReinstallLatestFromGitHub() {
        if let url = latestDownloadURL, let ver = latestVersionTag {
            downloadAndInstall(version: ver, zipURL: url)
            return
        }
        Task { @MainActor [weak self] in
            guard let self else { return }
            await self.checkForUpdates(silent: false, autoInstallIfNewer: false)
            if let url = self.latestDownloadURL, let ver = self.latestVersionTag {
                self.downloadAndInstall(version: ver, zipURL: url)
            }
        }
    }

    public func checkForUpdates(silent: Bool, autoInstallIfNewer: Bool) async {
        if !silent {
            state = .checking
        }

        var req = URLRequest(url: Self.latestReleaseAPI)
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.setValue("SkyMyMac/\(currentVersion)", forHTTPHeaderField: "User-Agent")
        req.timeoutInterval = 12

        do {
            let (data, response) = try await URLSession.shared.data(for: req)
            guard let http = response as? HTTPURLResponse else {
                if !silent { state = .failed(tr("Không thể kết nối GitHub.", "Could not reach GitHub.")) }
                return
            }
            if http.statusCode == 404 {
                if !silent {
                    state = .upToDate(currentVersion)
                }
                return
            }
            guard http.statusCode == 200 else {
                if !silent { state = .failed("GitHub HTTP \(http.statusCode)") }
                return
            }

            guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let tagName = json["tag_name"] as? String else {
                if !silent { state = .failed(tr("Phản hồi GitHub không hợp lệ.", "Invalid GitHub release payload.")) }
                return
            }

            let assets = (json["assets"] as? [[String: Any]]) ?? []
            let downloadURL = Self.selectMacOSZipAssetURL(from: assets)

            let cleanVer = tagName.trimmingCharacters(in: CharacterSet(charactersIn: "vV"))
            latestVersionTag = cleanVer
            latestDownloadURL = downloadURL

            if Self.isRemoteNewer(remote: cleanVer, local: currentVersion), let downloadURL {
                state = .available(version: cleanVer, downloadURL: downloadURL)
                if autoInstallIfNewer {
                    downloadAndInstall(version: cleanVer, zipURL: downloadURL)
                }
            } else {
                state = .upToDate(currentVersion)
                if !silent {
                    Task { @MainActor [weak self] in
                        try? await Task.sleep(nanoseconds: 4_000_000_000)
                        if case .upToDate = self?.state {
                            self?.state = .idle
                        }
                    }
                }
            }
        } catch {
            if !silent {
                state = .failed(tr("Lỗi mạng khi kiểm tra cập nhật.", "Network error while checking updates."))
            }
        }
    }

    public func downloadAndInstall(version: String, zipURL: URL) {
        if case .downloading = state { return }
        if case .installing = state { return }
        guard Self.isTrustedReleaseURL(zipURL) else {
            state = .failed(tr("URL cập nhật không thuộc nguồn GitHub hợp lệ.", "Untrusted update download URL."))
            return
        }
        state = .downloading(version: version)

        Task.detached(priority: .userInitiated) {
            let fm = FileManager.default
            let stageDir = fm.temporaryDirectory.appendingPathComponent("skymymac_update_\(UUID().uuidString)")
            do {
                try fm.createDirectory(at: stageDir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
                let zipPath = stageDir.appendingPathComponent("SkyMyMac.zip")

                var req = URLRequest(url: zipURL)
                req.setValue("SkyMyMac-Updater", forHTTPHeaderField: "User-Agent")
                req.timeoutInterval = 60
                let (tempDownloadedURL, resp) = try await URLSession.shared.download(for: req)
                guard let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                    throw NSError(domain: "SkyMyMacUpdater", code: 1, userInfo: [NSLocalizedDescriptionKey: "Download failed"])
                }
                if let finalURL = resp.url, !Self.isTrustedReleaseURL(finalURL) {
                    throw NSError(domain: "SkyMyMacUpdater", code: 6, userInfo: [NSLocalizedDescriptionKey: "Chuyển hướng tới máy chủ không tin cậy."])
                }
                try fm.moveItem(at: tempDownloadedURL, to: zipPath)

                await MainActor.run {
                    AppUpdaterManager.shared.state = .installing(version: version)
                }

                let extractDir = stageDir.appendingPathComponent("extracted")
                try fm.createDirectory(at: extractDir, withIntermediateDirectories: true)

                let ditto = Process()
                ditto.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
                ditto.arguments = ["-x", "-k", zipPath.path, extractDir.path]
                try ditto.run()
                ditto.waitUntilExit()
                guard ditto.terminationStatus == 0 else {
                    throw NSError(domain: "SkyMyMacUpdater", code: 3, userInfo: [NSLocalizedDescriptionKey: "Could not extract update"])
                }

                let extractedApp = extractDir.appendingPathComponent("SkyMyMac.app")
                try Self.validateExtractedBundle(at: extractedApp)

                // Verify extracted bundle signature before clearing quarantine
                let verifyPre = Process()
                verifyPre.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
                verifyPre.arguments = ["--verify", "--deep", "--strict", extractedApp.path]
                verifyPre.standardOutput = FileHandle.nullDevice
                verifyPre.standardError = FileHandle.nullDevice
                try verifyPre.run()
                verifyPre.waitUntilExit()
                guard verifyPre.terminationStatus == 0 else {
                    throw NSError(domain: "SkyMyMacUpdater", code: 7, userInfo: [NSLocalizedDescriptionKey: "Chữ ký mã của gói cập nhật không hợp lệ."])
                }

                // Clear Gatekeeper quarantine after integrity checks pass
                let xattr = Process()
                xattr.executableURL = URL(fileURLWithPath: "/usr/bin/xattr")
                xattr.arguments = ["-cr", extractedApp.path]
                try? xattr.run()
                xattr.waitUntilExit()

                // Re-sign with local 'SkyMac Self-Signed' if present in Keychain so Accessibility TCC stays intact
                let checkIdent = Process()
                checkIdent.executableURL = URL(fileURLWithPath: "/usr/bin/security")
                checkIdent.arguments = ["find-identity", "-v", "-p", "codesigning"]
                let identPipe = Pipe()
                checkIdent.standardOutput = identPipe
                checkIdent.standardError = FileHandle.nullDevice
                if (try? checkIdent.run()) != nil {
                    let identData = identPipe.fileHandleForReading.readDataToEndOfFile()
                    checkIdent.waitUntilExit()
                    let identOut = String(data: identData, encoding: .utf8) ?? ""
                    if identOut.contains("SkyMac Self-Signed") {
                        let sign = Process()
                        sign.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
                        sign.arguments = ["--force", "--deep", "--sign", "SkyMac Self-Signed", "--identifier", "com.opensource.skymymac", extractedApp.path]
                        try sign.run()
                        sign.waitUntilExit()
                        guard sign.terminationStatus == 0 else {
                            throw NSError(domain: "SkyMyMacUpdater", code: 8, userInfo: [NSLocalizedDescriptionKey: "Không thể ký lại gói cập nhật với chứng chỉ SkyMac Self-Signed."])
                        }
                    }
                }

                let targetAppPath = Self.resolveTargetAppPath(forBundlePath: Bundle.main.bundleURL.path)

                // Launch detached updater script that replaces .app after current process exits and relaunches
                let scriptURL = stageDir.appendingPathComponent("apply_update.sh")
                let pid = ProcessInfo.processInfo.processIdentifier
                let replacementURL = stageDir.appendingPathComponent("replace_app.sh")
                try Self.replacementScript.write(to: replacementURL, atomically: true, encoding: .utf8)
                let identifier = UUID().uuidString
                let backupPath = targetAppPath + ".backup-" + identifier
                let incomingPath = targetAppPath + ".incoming-" + identifier
                let installCommand = (["/bin/bash", replacementURL.path, extractedApp.path, targetAppPath, backupPath, incomingPath])
                    .map(Self.shellQuote).joined(separator: " ")
                let elevatedInstallAndCleanup = installCommand + " && /bin/rm -rf " + Self.shellQuote(backupPath)
                let elevatedScript = "do shell script " + Self.appleScriptQuote(elevatedInstallAndCleanup) + " with administrator privileges"
                let scriptBody = """
                #!/bin/bash
                export PATH=/usr/bin:/bin:/usr/sbin:/sbin
                trap '/bin/rm -rf \(Self.shellQuote(stageDir.path))' EXIT
                for _ in $(seq 1 60); do
                    kill -0 \(pid) 2>/dev/null || break
                    sleep 0.25
                done
                # Never replace a bundle while its process is still running.
                if kill -0 \(pid) 2>/dev/null; then
                    exit 1
                fi
                if \(installCommand); then
                    /bin/rm -rf \(Self.shellQuote(backupPath))
                elif /usr/bin/osascript -e \(Self.shellQuote(elevatedScript)); then
                    :
                else
                    /usr/bin/open -n \(Self.shellQuote(targetAppPath))
                    exit 1
                fi
                /usr/bin/open -n \(Self.shellQuote(targetAppPath)) || true
                """
                try scriptBody.write(to: scriptURL, atomically: true, encoding: .utf8)
                try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: scriptURL.path)

                await MainActor.run {
                    let launcher = Process()
                    launcher.executableURL = URL(fileURLWithPath: "/bin/bash")
                    launcher.arguments = [scriptURL.path]
                    launcher.standardOutput = FileHandle.nullDevice
                    launcher.standardError = FileHandle.nullDevice
                    do {
                        try launcher.run()
                        KeyInterceptor.shared.stop()
                        NSApp.terminate(nil)
                    } catch {
                        AppUpdaterManager.shared.state = .failed(error.localizedDescription)
                    }
                }
            } catch {
                try? fm.removeItem(at: stageDir)
                await MainActor.run {
                    AppUpdaterManager.shared.state = .failed(error.localizedDescription)
                }
            }
        }
    }

    nonisolated static func shellQuote(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    private nonisolated static func appleScriptQuote(_ value: String) -> String {
        "\"" + value.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }

    /// Copy to the destination filesystem before touching the installed app, then
    /// rename with a rollback on failure. The source and backup survive failures.
    nonisolated static let replacementScript = #"""
    #!/bin/bash
    set -eu
    export PATH=/usr/bin:/bin:/usr/sbin:/sbin
    source_app=$1
    target=$2
    backup=$3
    incoming=$4
    old_moved=0
    cleanup() {
        result=$?
        trap - EXIT
        if [ "$result" -ne 0 ] && [ "$old_moved" -eq 1 ] && [ ! -e "$target" ]; then
            /bin/mv "$backup" "$target" || /bin/echo "Restore failed; previous app retained at $backup" >&2
        fi
        # Only remove an incoming copy created by this invocation.
        if [ "${copy_started:-0}" -eq 1 ]; then /bin/rm -rf "$incoming"; fi
        exit "$result"
    }
    trap cleanup EXIT
    if [ -L "$source_app" ] || [ ! -d "$source_app" ]; then exit 1; fi
    if [ -e "$incoming" ] || [ -L "$incoming" ]; then exit 1; fi
    if [ -e "$backup" ] || [ -L "$backup" ]; then exit 1; fi
    orig_owner=""
    if [ -e "$target" ]; then
        orig_owner=$(/usr/bin/stat -f "%u:%g" "$target" 2>/dev/null || true)
    fi
    copy_started=1
    /usr/bin/ditto "$source_app" "$incoming"
    if [ -L "$incoming/Contents/MacOS/SkyMyMac" ] || [ ! -f "$incoming/Contents/MacOS/SkyMyMac" ] || [ ! -x "$incoming/Contents/MacOS/SkyMyMac" ]; then
        exit 1
    fi
    if [ -n "$orig_owner" ] && [ "$(/usr/bin/id -u)" -eq 0 ]; then
        /usr/sbin/chown -R "$orig_owner" "$incoming" 2>/dev/null || true
    fi
    if [ -e "$target" ]; then
        /bin/mv "$target" "$backup"
        old_moved=1
    fi
    /bin/mv "$incoming" "$target"
    """#
}
