import AppKit
import CoreGraphics
import Combine

public struct DisplayResolution: Hashable, Identifiable, Sendable {
    public let width: Int
    public let height: Int
    public let pixelWidth: Int
    public let pixelHeight: Int

    public var id: Self { self }
    public var isHiDPI: Bool { pixelWidth > width || pixelHeight > height }
    public var title: String { "\(width) × \(height)" + (isHiDPI ? " · HiDPI" : "") }

    public init(width: Int, height: Int, pixelWidth: Int, pixelHeight: Int) {
        self.width = width
        self.height = height
        self.pixelWidth = pixelWidth
        self.pixelHeight = pixelHeight
    }
}

public struct DisplayModeOption: Identifiable, Equatable, Sendable {
    public let id: Int32
    public let resolution: DisplayResolution
    /// Preserves fractional refresh rates (e.g. 59940 for 59.94 Hz). Zero means unspecified.
    public let milliHertz: Int

    @MainActor
    public var refreshTitle: String {
        guard milliHertz > 0 else { return tr("Mặc định", "System default") }
        let value = Double(milliHertz) / 1000.0
        let number = String(format: "%.3f", value)
            .replacingOccurrences(of: "0+$", with: "", options: .regularExpression)
            .replacingOccurrences(of: "\\.$", with: "", options: .regularExpression)
        return number + " Hz"
    }

    public init(id: Int32, resolution: DisplayResolution, milliHertz: Int) {
        self.id = id
        self.resolution = resolution
        self.milliHertz = max(0, milliHertz)
    }

    public init(_ mode: CGDisplayMode) {
        self.init(
            id: mode.ioDisplayModeID,
            resolution: DisplayResolution(
                width: mode.width,
                height: mode.height,
                pixelWidth: mode.pixelWidth,
                pixelHeight: mode.pixelHeight
            ),
            milliHertz: mode.refreshRate.isFinite && mode.refreshRate > 0 ? Int((mode.refreshRate * 1000).rounded()) : 0
        )
    }
}

public struct DisplayModeCatalog: Equatable, Sendable {
    public let current: DisplayModeOption
    public let modes: [DisplayModeOption]
    public let isMirrored: Bool

    public init(current: DisplayModeOption, modes: [DisplayModeOption], isMirrored: Bool = false) {
        self.current = current
        self.isMirrored = isMirrored
        var unique: [DisplayModeOption] = []
        for mode in [current] + modes where mode.resolution.width > 0 && mode.resolution.height > 0 {
            if !unique.contains(where: { $0.resolution == mode.resolution && $0.milliHertz == mode.milliHertz }) {
                unique.append(mode)
            }
        }
        self.modes = unique
    }

    public var resolutions: [DisplayResolution] {
        Array(Set(modes.map(\.resolution))).sorted {
            if $0.width != $1.width { return $0.width < $1.width }
            if $0.height != $1.height { return $0.height < $1.height }
            if $0.pixelWidth != $1.pixelWidth { return $0.pixelWidth > $1.pixelWidth }
            return $0.pixelHeight > $1.pixelHeight
        }
    }

    public func rates(for resolution: DisplayResolution) -> [DisplayModeOption] {
        modes.filter { $0.resolution == resolution }.sorted { $0.milliHertz > $1.milliHertz }
    }

    public func preferredMode(for resolution: DisplayResolution) -> DisplayModeOption? {
        let options = rates(for: resolution)
        return options.first(where: { $0.milliHertz == current.milliHertz }) ?? options.min {
            abs($0.milliHertz - current.milliHertz) < abs($1.milliHertz - current.milliHertz)
        }
    }
}

public protocol DisplayModeBackend: Sendable {
    func catalog(for display: CGDirectDisplayID) -> DisplayModeCatalog?
    func apply(_ option: DisplayModeOption, to display: CGDirectDisplayID) -> CGError
}

public struct CoreGraphicsDisplayModeBackend: DisplayModeBackend {
    public init() {}

    private func modes(for display: CGDirectDisplayID) -> [CGDisplayMode] {
        CGDisplayCopyAllDisplayModes(
            display,
            [kCGDisplayShowDuplicateLowResolutionModes: true] as CFDictionary
        ) as? [CGDisplayMode] ?? []
    }

    public func catalog(for display: CGDirectDisplayID) -> DisplayModeCatalog? {
        guard CGDisplayIsOnline(display) != 0,
              CGDisplayIsActive(display) != 0,
              let current = CGDisplayCopyDisplayMode(display) else { return nil }
        return DisplayModeCatalog(
            current: DisplayModeOption(current),
            modes: modes(for: display).filter { $0.isUsableForDesktopGUI() }.map(DisplayModeOption.init),
            isMirrored: CGDisplayIsInMirrorSet(display) != 0
        )
    }

    public func apply(_ option: DisplayModeOption, to display: CGDirectDisplayID) -> CGError {
        guard CGDisplayIsOnline(display) != 0, CGDisplayIsActive(display) != 0 else { return .invalidConnection }
        guard let mode = modes(for: display).first(where: {
            $0.isUsableForDesktopGUI() && DisplayModeOption($0) == option
        }) else { return .illegalArgument }

        var config: CGDisplayConfigRef?
        let begin = CGBeginDisplayConfiguration(&config)
        guard begin == .success else { return begin }
        let configure = CGConfigureDisplayWithDisplayMode(config, display, mode, nil)
        guard configure == .success else {
            _ = CGCancelDisplayConfiguration(config)
            return configure
        }
        return CGCompleteDisplayConfiguration(config, .permanently)
    }
}

@MainActor
public final class DisplayModeManager: ObservableObject {
    public static let shared = DisplayModeManager()

    @Published public private(set) var catalogs: [CGDirectDisplayID: DisplayModeCatalog] = [:]
    @Published public private(set) var errors: [CGDirectDisplayID: String] = [:]
    @Published public private(set) var previous: [CGDirectDisplayID: DisplayModeOption] = [:]
    @Published public private(set) var pendingRevertSeconds: [CGDirectDisplayID: Int] = [:]
    @Published public private(set) var applyingDisplay: CGDirectDisplayID?

    private let backend: any DisplayModeBackend
    private let queue = DispatchQueue(label: "com.opensource.skymac.display-modes", qos: .userInitiated)
    private var connectedIDs: Set<CGDirectDisplayID> = []
    private var revertTimers: [CGDirectDisplayID: Timer] = [:]
    private let autoRevertTimeoutSeconds: Int

    public init(backend: any DisplayModeBackend = CoreGraphicsDisplayModeBackend(), autoRevertTimeoutSeconds: Int = 15) {
        self.backend = backend
        self.autoRevertTimeoutSeconds = autoRevertTimeoutSeconds
    }

    public func refresh(displays: [CGDirectDisplayID]) {
        connectedIDs = Set(displays)
        var next: [CGDirectDisplayID: DisplayModeCatalog] = [:]
        for id in displays {
            next[id] = backend.catalog(for: id)
        }
        if catalogs != next { catalogs = next }
        errors = errors.filter { connectedIDs.contains($0.key) }
        previous = previous.filter { id, option in next[id]?.modes.contains(option) == true }
    }

    public func selectResolution(_ resolution: DisplayResolution, for display: CGDirectDisplayID) {
        guard let option = catalogs[display]?.preferredMode(for: resolution) else { return }
        select(option, for: display)
    }

    public func select(_ option: DisplayModeOption, for display: CGDirectDisplayID, undoing: Bool = false) {
        guard applyingDisplay == nil,
              let catalog = catalogs[display],
              catalog.modes.contains(option),
              option != catalog.current else { return }

        let original = catalog.current
        applyingDisplay = display
        errors[display] = nil
        let backend = self.backend

        queue.async { [weak self] in
            let result = backend.apply(option, to: display)
            DispatchQueue.main.async {
                guard let self else { return }
                self.applyingDisplay = nil
                self.refresh(displays: Array(self.connectedIDs))
                guard self.connectedIDs.contains(display) else { return }
                if result == .success, let actual = self.catalogs[display]?.current, actual == option {
                    self.previous[display] = undoing ? nil : original
                    if undoing {
                        self.cancelAutoRevert(for: display)
                    } else if self.autoRevertTimeoutSeconds > 0 {
                        self.startAutoRevertCountdown(for: display)
                    }
                } else {
                    self.errors[display] = tr("Không thể đổi chế độ hiển thị.", "Failed to apply display mode.")
                }
            }
        }
    }

    public func keepMode(for display: CGDirectDisplayID) {
        cancelAutoRevert(for: display)
    }

    public func undo(for display: CGDirectDisplayID) {
        cancelAutoRevert(for: display)
        guard let prev = previous[display] else { return }
        select(prev, for: display, undoing: true)
    }

    private func startAutoRevertCountdown(for display: CGDirectDisplayID) {
        cancelAutoRevert(for: display)
        pendingRevertSeconds[display] = autoRevertTimeoutSeconds
        let timer = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, let remaining = self.pendingRevertSeconds[display] else { return }
                if remaining <= 1 {
                    self.undo(for: display)
                } else {
                    self.pendingRevertSeconds[display] = remaining - 1
                }
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        revertTimers[display] = timer
    }

    private func cancelAutoRevert(for display: CGDirectDisplayID) {
        revertTimers[display]?.invalidate()
        revertTimers.removeValue(forKey: display)
        pendingRevertSeconds.removeValue(forKey: display)
    }
}
