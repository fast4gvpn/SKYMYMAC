import Foundation
import AppKit
import Combine

public struct StartupAgentItem: Identifiable, Equatable, Sendable {
    public let id: String // file path
    public let label: String
    public let appName: String
    public let program: String
    public let appURL: URL?
    public let url: URL
    public let isUserAgent: Bool
    public var isEnabled: Bool
}

@MainActor
public final class StartupManager: ObservableObject, SkyModule {
    public static let shared = StartupManager()
    public let moduleID = "startup"

    @Published public private(set) var agents: [StartupAgentItem] = []
    @Published public private(set) var isScanning: Bool = false
    @Published public var statusMessage: String?

    private let homeDirectory: URL

    public init(homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser) {
        self.homeDirectory = homeDirectory
    }

    public func start() {}
    public func stop() {}

    public func scanAgents() {
        guard !isScanning else { return }
        isScanning = true
        statusMessage = nil
        let userAgentsDir = homeDirectory.appendingPathComponent("Library/LaunchAgents")
        let systemAgentsDir = URL(fileURLWithPath: "/Library/LaunchAgents")

        DispatchQueue.global(qos: .userInitiated).async {
            let appCatalog = Self.buildInstalledAppCatalog()
            var found: [StartupAgentItem] = []
            found.append(contentsOf: Self.readAgents(in: userAgentsDir, isUser: true, appCatalog: appCatalog))
            found.append(contentsOf: Self.readAgents(in: systemAgentsDir, isUser: false, appCatalog: appCatalog))
            found.sort {
                if $0.isUserAgent != $1.isUserAgent { return $0.isUserAgent }
                return $0.appName.lowercased() < $1.appName.lowercased()
            }
            Task { @MainActor [weak self] in
                self?.agents = found
                self?.isScanning = false
            }
        }
    }

    public func toggleUserAgent(_ item: StartupAgentItem) {
        guard item.isUserAgent else { return }
        let nextEnabled = !item.isEnabled
        let url = item.url
        let uid = getuid()
        let label = item.label

        DispatchQueue.global(qos: .userInitiated).async {
            if let data = try? Data(contentsOf: url),
               var dict = try? PropertyListSerialization.propertyList(from: data, options: .mutableContainersAndLeaves, format: nil) as? [String: Any] {
                dict["Disabled"] = !nextEnabled
                if let out = try? PropertyListSerialization.data(fromPropertyList: dict, format: .xml, options: 0) {
                    try? out.write(to: url, options: .atomic)
                }
            }

            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: "/bin/launchctl")
            proc.arguments = nextEnabled
                ? ["bootstrap", "gui/\(uid)", url.path]
                : ["bootout", "gui/\(uid)/\(label)"]
            proc.standardOutput = FileHandle.nullDevice
            proc.standardError = FileHandle.nullDevice
            try? proc.run()
            proc.waitUntilExit()

            Task { @MainActor [weak self] in
                if let idx = self?.agents.firstIndex(where: { $0.id == item.id }) {
                    self?.agents[idx].isEnabled = nextEnabled
                }
                self?.statusMessage = nextEnabled
                    ? tr("Đã bật \(item.appName)", "Enabled \(item.appName)")
                    : tr("Đã tắt \(item.appName)", "Disabled \(item.appName)")
            }
        }
    }

    public func moveToTrash(_ item: StartupAgentItem) {
        guard item.isUserAgent else { return }
        let uid = getuid()
        let label = item.label
        let url = item.url
        let itemID = item.id
        let appName = item.appName
        DispatchQueue.global(qos: .userInitiated).async {
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: "/bin/launchctl")
            proc.arguments = ["bootout", "gui/\(uid)/\(label)"]
            proc.standardOutput = FileHandle.nullDevice
            proc.standardError = FileHandle.nullDevice
            try? proc.run()
            proc.waitUntilExit()

            let trashed = (try? FileManager.default.trashItem(at: url, resultingItemURL: nil)) != nil
            Task { @MainActor [weak self] in
                guard let self else { return }
                if trashed {
                    self.agents.removeAll { $0.id == itemID }
                    self.statusMessage = tr("Đã chuyển \(appName) vào Thùng rác.", "Moved \(appName) to Trash.")
                } else {
                    self.statusMessage = tr("Không thể đưa \(appName) vào Thùng rác.", "Could not move \(appName) to Trash.")
                }
            }
        }
    }

    private nonisolated static func buildInstalledAppCatalog() -> [(bundleID: String, name: String, url: URL)] {
        let fm = FileManager.default
        let dirs = [
            URL(fileURLWithPath: "/Applications"),
            fm.homeDirectoryForCurrentUser.appendingPathComponent("Applications")
        ]
        var list: [(String, String, URL)] = []
        for dir in dirs {
            guard let urls = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) else { continue }
            for url in urls where url.pathExtension == "app" {
                let bundle = Bundle(url: url)
                let bid = (bundle?.bundleIdentifier ?? "").lowercased()
                let name = (bundle?.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
                    ?? (bundle?.object(forInfoDictionaryKey: "CFBundleName") as? String)
                    ?? url.deletingPathExtension().lastPathComponent
                list.append((bid, name, url))
            }
        }
        return list
    }

    private nonisolated static func resolveParentApp(
        label: String,
        programPath: String,
        catalog: [(bundleID: String, name: String, url: URL)]
    ) -> (name: String, url: URL?) {
        // 1. Check if programPath lives inside an enclosing .app bundle
        if programPath.contains(".app/") {
            let comps = programPath.components(separatedBy: ".app/")
            if let first = comps.first {
                let appURL = URL(fileURLWithPath: first + ".app")
                let name = appURL.deletingPathExtension().lastPathComponent
                return (name, appURL)
            }
        }

        // 2. Match against installed apps by bundle ID prefix or vendor token
        let lowerLabel = label.lowercased()
        if let exact = catalog.first(where: { !$0.bundleID.isEmpty && lowerLabel.hasPrefix($0.bundleID) }) {
            return (exact.name, exact.url)
        }

        let knownVendors: [(token: String, name: String, appMatch: String)] = [
            ("com.google.keystone", "Google Chrome", "chrome"),
            ("com.google.googleupdater", "Google Chrome", "chrome"),
            ("com.microsoft.edge", "Microsoft Edge", "edge"),
            ("com.microsoft.autoupdate", "Microsoft Office", "microsoft"),
            ("com.adobe.", "Adobe Creative Cloud", "adobe"),
            ("com.digidna.imazing", "iMazing", "imazing"),
            ("com.coccoc.", "Cốc Cốc", "coccoc"),
            ("com.teamviewer.", "TeamViewer", "teamviewer"),
            ("com.docker.", "Docker Desktop", "docker"),
            ("com.spotify.", "Spotify", "spotify")
        ]
        for v in knownVendors where lowerLabel.contains(v.token) {
            let matchedURL = catalog.first(where: { $0.name.lowercased().contains(v.appMatch) })?.url
            return (v.name, matchedURL)
        }

        // 3. Fallback: clean up label into human-readable name
        let segments = label.split(separator: ".").map(String.init)
        let readable = segments.count >= 3 ? segments[2] : (segments.last ?? label)
        return (readable, nil)
    }

    public nonisolated static func readAgents(
        in directory: URL,
        isUser: Bool,
        appCatalog: [(bundleID: String, name: String, url: URL)] = []
    ) -> [StartupAgentItem] {
        let fm = FileManager.default
        guard let urls = try? fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) else {
            return []
        }
        var items: [StartupAgentItem] = []
        for url in urls where url.pathExtension == "plist" {
            guard let data = try? Data(contentsOf: url),
                  let dict = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any] else {
                continue
            }
            let label = (dict["Label"] as? String) ?? url.deletingPathExtension().lastPathComponent
            let programPath = (dict["Program"] as? String)
                ?? (dict["ProgramArguments"] as? [String])?.first
                ?? url.lastPathComponent
            let disabled = (dict["Disabled"] as? Bool) ?? false
            let parent = resolveParentApp(label: label, programPath: programPath, catalog: appCatalog)

            items.append(StartupAgentItem(
                id: url.path,
                label: label,
                appName: parent.name,
                program: URL(fileURLWithPath: programPath).lastPathComponent,
                appURL: parent.url,
                url: url,
                isUserAgent: isUser,
                isEnabled: !disabled
            ))
        }
        return items
    }
}
