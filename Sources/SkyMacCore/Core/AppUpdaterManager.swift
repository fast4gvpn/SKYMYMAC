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
    }

    public func stop() {}

    /// Selects the macOS `SkyMyMac.zip` asset from GitHub Releases, ignoring Windows `.zip` assets.
    public nonisolated static func selectMacOSZipAssetURL(from assets: [[String: Any]]) -> URL? {
        if let exact = assets.first(where: { ($0["name"] as? String ?? "").lowercased() == "skymymac.zip" }),
           let raw = exact["browser_download_url"] as? String,
           let url = URL(string: raw) {
            return url
        }
        let fallback = assets.first { asset in
            let name = (asset["name"] as? String ?? "").lowercased()
            return name.hasSuffix(".zip") && !name.contains("windows") && !name.contains("win64") && !name.contains("win32")
        }
        return (fallback?["browser_download_url"] as? String).flatMap(URL.init(string:))
    }

    /// Pure semantic version comparison (`"v1.3.2"` > `"1.3.1"` -> `true`).
    public nonisolated static func isRemoteNewer(remote: String, local: String) -> Bool {
        let parse: (String) -> [Int] = { raw in
            let cleaned = raw
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .trimmingCharacters(in: CharacterSet(charactersIn: "vV"))
                .split(separator: "-").first.map(String.init) ?? raw
            return cleaned.split(separator: ".").map { Int($0) ?? 0 }
        }
        let r = parse(remote)
        let l = parse(local)
        let count = max(r.count, l.count)
        for i in 0..<count {
            let rv = i < r.count ? r[i] : 0
            let lv = i < l.count ? l[i] : 0
            if rv != lv { return rv > lv }
        }
        return false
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
        state = .downloading(version: version)

        Task.detached(priority: .userInitiated) {
            let fm = FileManager.default
            let stageDir = fm.temporaryDirectory.appendingPathComponent("skymymac_update_\(UUID().uuidString)")
            do {
                try fm.createDirectory(at: stageDir, withIntermediateDirectories: true)
                let zipPath = stageDir.appendingPathComponent("SkyMyMac.zip")

                var req = URLRequest(url: zipURL)
                req.setValue("SkyMyMac-Updater", forHTTPHeaderField: "User-Agent")
                req.timeoutInterval = 60
                let (tempDownloadedURL, resp) = try await URLSession.shared.download(for: req)
                guard let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode) else {
                    throw NSError(domain: "SkyMyMacUpdater", code: 1, userInfo: [NSLocalizedDescriptionKey: "Download failed"])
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
                let execBinary = extractedApp.appendingPathComponent("Contents/MacOS/SkyMyMac")
                guard fm.isExecutableFile(atPath: execBinary.path) else {
                    throw NSError(domain: "SkyMyMacUpdater", code: 2, userInfo: [NSLocalizedDescriptionKey: "Gói cập nhật không chứa SkyMyMac.app hợp lệ."])
                }

                // Clear Gatekeeper quarantine on downloaded update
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
                        try? sign.run()
                        sign.waitUntilExit()
                    }
                }

                let targetAppPath: String
                let bundlePath = Bundle.main.bundleURL.path
                if bundlePath.hasSuffix(".app") {
                    targetAppPath = bundlePath
                } else {
                    targetAppPath = "/Applications/SkyMyMac.app"
                }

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
                let elevatedScript = "do shell script " + Self.appleScriptQuote(installCommand) + " with administrator privileges"
                let scriptBody = """
                #!/bin/bash
                export PATH=/usr/bin:/bin:/usr/sbin:/sbin
                for _ in 1 2 3 4 5 6 7 8 9 10; do
                    kill -0 \(pid) 2>/dev/null || break
                    sleep 0.25
                done
                # Never replace a bundle while its process is still running.
                kill -0 \(pid) 2>/dev/null && exit 1
                if \(installCommand); then
                    :
                elif /usr/bin/osascript -e \(Self.shellQuote(elevatedScript)); then
                    :
                else
                    /usr/bin/open -n \(Self.shellQuote(targetAppPath))
                    exit 1
                fi
                if /usr/bin/open -n \(Self.shellQuote(targetAppPath)); then
                    /bin/rm -rf \(Self.shellQuote(backupPath)) \(Self.shellQuote(stageDir.path))
                fi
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
    if [ -e "$incoming" ] || [ -L "$incoming" ]; then exit 1; fi
    if [ -e "$backup" ] || [ -L "$backup" ]; then exit 1; fi
    copy_started=1
    /usr/bin/ditto "$source_app" "$incoming"
    [ -x "$incoming/Contents/MacOS/SkyMyMac" ]
    if [ -e "$target" ]; then
        /bin/mv "$target" "$backup"
        old_moved=1
    fi
    /bin/mv "$incoming" "$target"
    """#
}
