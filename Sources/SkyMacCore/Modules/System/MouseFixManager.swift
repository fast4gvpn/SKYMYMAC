import AppKit
import CoreGraphics
import Combine

/// Smooth scroll feel presets inspired by Mac Mouse Fix (critically-damped spring physics).
public enum MouseScrollSmoothness: String, CaseIterable, Identifiable, Sendable {
    case crisp
    case standard
    case silky

    public var id: String { rawValue }

    @MainActor
    public var displayName: String {
        switch self {
        case .crisp: return tr("Sắc nét", "Crisp")
        case .standard: return tr("Mượt chuẩn", "Balanced")
        case .silky: return tr("Trượt dài", "Silky")
        }
    }

    /// Natural angular frequency ω (rad/s) for critically-damped spring (ζ = 1.0).
    /// Higher ω = tighter/snappier stop; lower ω = longer, silkier Mac Mouse Fix glide.
    public var springOmega: Double {
        switch self {
        case .crisp: return 28.0
        case .standard: return 19.0
        case .silky: return 13.5
        }
    }

    /// Characteristic time constant (1 / ω) in seconds.
    public var decayTau: Double { 1.0 / springOmega }
}

/// Pure scroll-inversion, phase, critically-damped spring & acceleration math helper (unit-testable).
public enum MouseScrollTransform {
    /// Built-in apps (remote desktop & VM consoles) where discrete scrolling should not be smoothed.
    public static let defaultExcludedBundleIDs: Set<String> = [
        "com.parsec.parsec",
        "tv.parsec.www",
        "com.carriez.rustdesk",
        "com.teamviewer.TeamViewer",
        "com.philandro.anydesk",
        "com.parallels.desktop.console",
        "com.vmware.fusion",
        "com.microsoft.rdc.macos",
        "com.apple.ScreenSharing",
        "com.apple.ScreenContinuity"
    ]

    public static func shouldInvert(isContinuousTrackpad: Bool, reverseMouseEnabled: Bool) -> Bool {
        reverseMouseEnabled && !isContinuousTrackpad
    }

    /// Resolves macOS `scrollWheelEventScrollPhase` and `scrollWheelEventMomentumPhase`.
    /// When `elasticBounceEnabled == false` (default — matching Mac Mouse Fix hard-stop behavior),
    /// phases are `0` so AppKit / Safari / Chrome / Electron stop cleanly at top/bottom boundaries
    /// without rubber-banding into a blank/black overscroll gap.
    public static func resolvedScrollPhases(
        phase: Int64,
        elasticBounceEnabled: Bool
    ) -> (scrollPhase: Int64, momentumPhase: Int64) {
        guard elasticBounceEnabled else { return (0, 0) }
        return (phase, 0)
    }

    /// Remaps vertical wheel ticks to horizontal scroll when Shift is held (useful in Excel/Figma/Timelines).
    public static func resolveAxes(
        deltaY: Double,
        deltaX: Double,
        shiftHeld: Bool,
        shiftHorizontalEnabled: Bool
    ) -> (deltaY: Double, deltaX: Double, consumedShift: Bool) {
        if shiftHeld && shiftHorizontalEnabled && deltaY != 0 && deltaX == 0 {
            return (0, deltaY, true)
        }
        return (deltaY, deltaX, false)
    }

    /// Advances a critically-damped spring (ζ = 1.0) chasing target displacement `0` from
    /// remaining distance `remaining` and current signed speed `velocity` (px/s).
    /// Closed-form analytical solution: unconditionally stable for any `dt`, C¹ continuous velocity
    /// (buttery Mac Mouse Fix motion without harsh frame-1 jerks), and mathematically ZERO overshoot.
    public static func stepCriticallyDampedSpring(
        remaining: Double,
        velocity: Double,
        omega: Double,
        dt: Double
    ) -> (remaining: Double, velocity: Double, stepDelta: Double) {
        let w = max(5.0, min(60.0, omega))
        // State variable d = position - target = -remaining; v = d(position)/dt = velocity
        let d = -remaining
        let expTerm = exp(-w * dt)
        let c = velocity + w * d
        let newD = (d + c * dt) * expTerm
        let newV = (velocity - w * c * dt) * expTerm
        let newRemaining = -newD
        let stepDelta = remaining - newRemaining
        return (newRemaining, newV, stepDelta)
    }

    /// Computes controlled, Mac Mouse Fix-style pixel impulse for a single discrete external mouse wheel notch.
    /// - Normalizes discrete wheel notches to ±1 so macOS HID's built-in acceleration (deltaAxis1 = 2..6)
    ///   NEVER double-multiplies with our own curve.
    /// - Gentle single clicks are crisp & controlled (~32px vertical / ~16px horizontal Shift+Scroll timeline).
    /// - Rapid sustained flicks smoothly build progressive momentum without sudden speed explosions.
    public static func computeSmoothPixelImpulse(
        rawNotchDelta: Double,
        reverse: Bool,
        multiplier: Double,
        secondsSincePreviousSameDirection: Double,
        consecutiveFastTicks: Int = 0,
        isHorizontalPrecision: Bool = false
    ) -> Double {
        guard rawNotchDelta != 0 else { return 0 }
        let sign = (rawNotchDelta > 0 ? 1.0 : -1.0) * (reverse ? -1.0 : 1.0)
        let clampedMult = max(0.2, min(4.0, multiplier))

        // Normalize discrete notches to unit magnitude (preserve sub-unit high-res fractions < 1.0)
        let absRaw = abs(rawNotchDelta)
        let normalizedNotch = absRaw < 1.0 ? absRaw : 1.0

        // Calibrated Mac Mouse Fix base step at 1.0x:
        // Vertical: 32px (~2 lines) | Horizontal / Shift+Scroll (editing timelines): 16px (precision damped)
        let basePixelsPerNotch = isHorizontalPrecision ? 16.0 : 32.0

        // Progressive acceleration: slow clicks (dt >= 0.16s) stay strictly 1.0x;
        // rapid multi-tick spins scale smoothly up to ~2.65x vertical / ~1.75x horizontal.
        let dt = max(0.0, secondsSincePreviousSameDirection)
        let maxExtraAccel = isHorizontalPrecision ? 0.75 : 1.65
        let accel: Double
        if dt >= 0.16 {
            accel = 1.0
        } else {
            let speedT = max(0.0, min(1.0, (0.16 - dt) / (0.16 - 0.025)))
            let streakFactor = consecutiveFastTicks <= 0
                ? 0.45
                : min(1.0, 0.45 + Double(consecutiveFastTicks) * 0.22)
            accel = 1.0 + maxExtraAccel * (speedT * speedT) * streakFactor
        }

        return sign * normalizedNotch * basePixelsPerNotch * clampedMult * accel
    }

    public static func apply(to event: CGEvent, reverseVertical: Bool, reverseHorizontal: Bool, multiplier: Double) {
        let isContinuous = event.getIntegerValueField(.scrollWheelEventIsContinuous) != 0
        guard !isContinuous else { return } // Never touch MacBook Trackpad!

        let scale = max(0.2, min(4.0, multiplier))
        if reverseVertical || abs(scale - 1.0) > 0.01 {
            let sign = reverseVertical ? -1.0 : 1.0
            let d1 = event.getIntegerValueField(.scrollWheelEventDeltaAxis1)
            let p1 = event.getIntegerValueField(.scrollWheelEventPointDeltaAxis1)
            let f1 = event.getIntegerValueField(.scrollWheelEventFixedPtDeltaAxis1)
            event.setIntegerValueField(.scrollWheelEventDeltaAxis1, value: Int64((Double(d1) * sign * scale).rounded()))
            event.setIntegerValueField(.scrollWheelEventPointDeltaAxis1, value: Int64((Double(p1) * sign * scale).rounded()))
            event.setIntegerValueField(.scrollWheelEventFixedPtDeltaAxis1, value: Int64((Double(f1) * sign * scale).rounded()))
        }

        if reverseHorizontal {
            let d2 = event.getIntegerValueField(.scrollWheelEventDeltaAxis2)
            let p2 = event.getIntegerValueField(.scrollWheelEventPointDeltaAxis2)
            let f2 = event.getIntegerValueField(.scrollWheelEventFixedPtDeltaAxis2)
            event.setIntegerValueField(.scrollWheelEventDeltaAxis2, value: -d2)
            event.setIntegerValueField(.scrollWheelEventPointDeltaAxis2, value: -p2)
            event.setIntegerValueField(.scrollWheelEventFixedPtDeltaAxis2, value: -f2)
        }
    }
}

/// High-frequency (120Hz) critically-damped spring smooth scroll engine inspired by Mac Mouse Fix.
/// Converts discrete external mouse wheel clicks (`isContinuous == 0`) into buttery C¹-continuous
/// pixel streams (`isContinuous == 1`) with optional elastic bounce (OFF by default so scrolling
/// stops cleanly at top/bottom edges with zero black overscroll gap) and 0% CPU when idle.
final class SmoothMouseScrollEngine: @unchecked Sendable {
    static let syntheticScrollMarker: Int64 = 0x534B59534352 // "SKYSCR"

    private let queue = DispatchQueue(label: "com.opensource.skymymac.smoothscroll", qos: .userInteractive)
    private var timer: DispatchSourceTimer?
    private var cachedEventSource: CGEventSource?

    private var remainingY: Double = 0
    private var velocityY: Double = 0
    private var remainingX: Double = 0
    private var velocityX: Double = 0
    private var fracY: Double = 0
    private var fracX: Double = 0

    private var lastTickTime: CFAbsoluteTime = 0
    private var lastNotchTimeY: CFAbsoluteTime = 0
    private var lastNotchSignY: Double = 0
    private var fastStreakY: Int = 0
    private var lastNotchTimeX: CFAbsoluteTime = 0
    private var lastNotchSignX: Double = 0
    private var fastStreakX: Int = 0
    private var activeFlags: CGEventFlags = []
    private var gestureActive: Bool = false

    private var springOmega: Double = MouseScrollSmoothness.standard.springOmega
    private var elasticBounceEnabled: Bool = false
    private let frameIntervalSeconds: Double = 1.0 / 120.0

    func updateConfig(springOmega: Double, elasticBounceEnabled: Bool) {
        queue.async { [weak self] in
            self?.springOmega = max(8.0, min(40.0, springOmega))
            self?.elasticBounceEnabled = elasticBounceEnabled
        }
    }

    func enqueueDiscreteNotch(
        deltaY: Double,
        deltaX: Double,
        reverseVertical: Bool,
        reverseHorizontal: Bool,
        multiplier: Double,
        flags: CGEventFlags,
        isHorizontalPrecision: Bool
    ) {
        let now = CFAbsoluteTimeGetCurrent()
        queue.async { [weak self] in
            guard let self else { return }
            self.activeFlags = flags

            if deltaY != 0 {
                let signNow = deltaY > 0 ? 1.0 : -1.0
                let dtSame = (signNow == self.lastNotchSignY) ? (now - self.lastNotchTimeY) : 999.0
                if dtSame < 0.16 {
                    self.fastStreakY = min(8, self.fastStreakY + 1)
                } else {
                    self.fastStreakY = 0
                }
                self.lastNotchTimeY = now
                self.lastNotchSignY = signNow

                let addedY = MouseScrollTransform.computeSmoothPixelImpulse(
                    rawNotchDelta: deltaY,
                    reverse: reverseVertical,
                    multiplier: multiplier,
                    secondsSincePreviousSameDirection: dtSame,
                    consecutiveFastTicks: self.fastStreakY,
                    isHorizontalPrecision: false
                )

                // Instant reversal: drop stale opposite momentum so direction change has 0ms lag
                if (self.remainingY > 0 && addedY < 0) || (self.remainingY < 0 && addedY > 0) {
                    self.remainingY = 0
                    self.velocityY = 0
                    self.fracY = 0
                }
                let wasResting = abs(self.remainingY) < 0.5 && abs(self.velocityY) < 2.0
                self.remainingY = max(-2400.0, min(2400.0, self.remainingY + addedY))
                if wasResting {
                    // Seed gentle initial velocity (0.25*ω*d) for immediate 0ms first-frame motion
                    // while still mathematically guaranteeing ZERO overshoot (0.25 < 1.0).
                    self.velocityY = self.remainingY * self.springOmega * 0.25
                }
            }

            if deltaX != 0 {
                let signNow = deltaX > 0 ? 1.0 : -1.0
                let dtSame = (signNow == self.lastNotchSignX) ? (now - self.lastNotchTimeX) : 999.0
                if dtSame < 0.16 {
                    self.fastStreakX = min(8, self.fastStreakX + 1)
                } else {
                    self.fastStreakX = 0
                }
                self.lastNotchTimeX = now
                self.lastNotchSignX = signNow

                let addedX = MouseScrollTransform.computeSmoothPixelImpulse(
                    rawNotchDelta: deltaX,
                    reverse: reverseHorizontal,
                    multiplier: multiplier,
                    secondsSincePreviousSameDirection: dtSame,
                    consecutiveFastTicks: self.fastStreakX,
                    isHorizontalPrecision: isHorizontalPrecision
                )

                if (self.remainingX > 0 && addedX < 0) || (self.remainingX < 0 && addedX > 0) {
                    self.remainingX = 0
                    self.velocityX = 0
                    self.fracX = 0
                }
                let wasResting = abs(self.remainingX) < 0.5 && abs(self.velocityX) < 2.0
                self.remainingX = max(-1800.0, min(1800.0, self.remainingX + addedX))
                if wasResting {
                    self.velocityX = self.remainingX * self.springOmega * 0.25
                }
            }

            // Emit an immediate first frame for zero perceived latency
            if !self.gestureActive {
                self.gestureActive = true
                self.lastTickTime = now
                self.stepFrame(dt: self.frameIntervalSeconds, phase: .began)
            }
            self.ensureTimerRunning()
        }
    }

    func reset() {
        queue.async { [weak self] in
            guard let self else { return }
            self.stopTimer()
            if self.gestureActive && self.elasticBounceEnabled {
                self.postPixelScroll(pxY: 0, pxX: 0, exactY: 0, exactX: 0, phase: .ended)
            }
            self.remainingY = 0
            self.velocityY = 0
            self.remainingX = 0
            self.velocityX = 0
            self.fracY = 0
            self.fracX = 0
            self.fastStreakY = 0
            self.fastStreakX = 0
            self.gestureActive = false
        }
    }

    private func ensureTimerRunning() {
        guard timer == nil else { return }
        let t = DispatchSource.makeTimerSource(flags: .strict, queue: queue)
        t.schedule(
            deadline: .now() + frameIntervalSeconds,
            repeating: frameIntervalSeconds,
            leeway: .microseconds(400)
        )
        t.setEventHandler { [weak self] in
            self?.tick()
        }
        timer = t
        t.resume()
    }

    private func stopTimer() {
        timer?.cancel()
        timer = nil
    }

    private enum PhaseKind: Int64 {
        case began = 1
        case changed = 2
        case ended = 4
    }

    private func tick() {
        let now = CFAbsoluteTimeGetCurrent()
        let dt = min(0.025, max(0.004, now - lastTickTime))
        lastTickTime = now

        let ySettled = abs(remainingY) < 0.25 && abs(velocityY) < 4.0
        let xSettled = abs(remainingX) < 0.25 && abs(velocityX) < 4.0
        if ySettled && xSettled {
            if gestureActive {
                if elasticBounceEnabled {
                    postPixelScroll(pxY: 0, pxX: 0, exactY: 0, exactX: 0, phase: .ended)
                }
                gestureActive = false
            }
            remainingY = 0
            velocityY = 0
            remainingX = 0
            velocityX = 0
            fracY = 0
            fracX = 0
            stopTimer()
            return
        }

        stepFrame(dt: dt, phase: .changed)
    }

    private func stepFrame(dt: Double, phase: PhaseKind) {
        let resY = MouseScrollTransform.stepCriticallyDampedSpring(
            remaining: remainingY,
            velocity: velocityY,
            omega: springOmega,
            dt: dt
        )
        remainingY = resY.remaining
        velocityY = resY.velocity

        let resX = MouseScrollTransform.stepCriticallyDampedSpring(
            remaining: remainingX,
            velocity: velocityX,
            omega: springOmega,
            dt: dt
        )
        remainingX = resX.remaining
        velocityX = resX.velocity

        fracY += resY.stepDelta
        fracX += resX.stepDelta
        let intY = Int32(fracY.rounded(.towardZero))
        let intX = Int32(fracX.rounded(.towardZero))
        fracY -= Double(intY)
        fracX -= Double(intX)

        if intY != 0 || intX != 0 || (elasticBounceEnabled && phase == .began) {
            postPixelScroll(pxY: intY, pxX: intX, exactY: resY.stepDelta, exactX: resX.stepDelta, phase: phase)
        }
    }

    private func postPixelScroll(pxY: Int32, pxX: Int32, exactY: Double, exactX: Double, phase: PhaseKind) {
        if cachedEventSource == nil {
            cachedEventSource = CGEventSource(stateID: .hidSystemState)
        }
        guard let ev = CGEvent(
            scrollWheelEvent2Source: cachedEventSource,
            units: .pixel,
            wheelCount: 2,
            wheel1: pxY,
            wheel2: pxX,
            wheel3: 0
        ) else { return }

        ev.flags = activeFlags
        ev.setIntegerValueField(.eventSourceUserData, value: Self.syntheticScrollMarker)
        ev.setIntegerValueField(.scrollWheelEventIsContinuous, value: 1)
        ev.setIntegerValueField(.scrollWheelEventPointDeltaAxis1, value: Int64(pxY))
        ev.setIntegerValueField(.scrollWheelEventPointDeltaAxis2, value: Int64(pxX))
        ev.setIntegerValueField(.scrollWheelEventFixedPtDeltaAxis1, value: Int64((exactY * 65536.0).rounded()))
        ev.setIntegerValueField(.scrollWheelEventFixedPtDeltaAxis2, value: Int64((exactX * 65536.0).rounded()))

        // When elasticBounceEnabled == false (default), scrollPhase = 0 & momentumPhase = 0:
        // macOS scrolls smoothly pixel-by-pixel at 120Hz and hard-stops cleanly at top/bottom bounds
        // without elastic rubber-banding (no black overscroll gap, no accidental browser swipe-back).
        let resolved = MouseScrollTransform.resolvedScrollPhases(
            phase: phase.rawValue,
            elasticBounceEnabled: elasticBounceEnabled
        )
        ev.setIntegerValueField(.scrollWheelEventScrollPhase, value: resolved.scrollPhase)
        ev.setIntegerValueField(.scrollWheelEventMomentumPhase, value: resolved.momentumPhase)

        ev.post(tap: .cgSessionEventTap)
    }
}

/// Mac Mouse Fix replacement: 120Hz critically-damped spring smooth scrolling for external mice
/// (hard-stop at page edges without rubber-band overscroll gap by default), unit-notch normalized
/// progressive acceleration, precision-damped Shift+Scroll horizontal timeline scrolling, per-app
/// exclusions, independent mouse wheel inversion, side Back/Forward buttons, and Mission Control chord.
@MainActor
public final class MouseFixManager: ObservableObject, SkyModule {
    public static let shared = MouseFixManager()
    public let moduleID = "mouse_fix"
    public nonisolated static let syntheticScrollMarker: Int64 = SmoothMouseScrollEngine.syntheticScrollMarker

    private enum Keys {
        static let reverseScroll = "skymymac_mouse_reverse_scroll"
        static let reverseHorizontal = "skymymac_mouse_reverse_horiz"
        static let smoothScroll = "skymymac_mouse_smooth_scroll"
        static let smoothness = "skymymac_mouse_smoothness"
        static let elasticBounce = "skymymac_mouse_elastic_bounce"
        static let shiftHorizontal = "skymymac_mouse_shift_horizontal"
        static let scrollMultiplierV2 = "skymymac_mouse_scroll_multiplier_v2"
        static let sideButtons = "skymymac_mouse_side_buttons"
        static let missionControlChord = "skymymac_mouse_mission_control_chord"
        static let excludedApps = "skymymac_mouse_excluded_apps"
    }

    private let smoothEngine = SmoothMouseScrollEngine()
    private var appObserver: NSObjectProtocol?
    private var frontmostBundleID: String = ""
    @Published public private(set) var lastExternalAppBundleID: String = ""
    @Published public private(set) var lastExternalAppName: String = ""

    @Published public var isReverseScrollEnabled: Bool {
        didSet {
            UserDefaults.standard.set(isReverseScrollEnabled, forKey: Keys.reverseScroll)
            syncInterceptorFlags()
        }
    }

    @Published public var isReverseHorizontalEnabled: Bool {
        didSet { UserDefaults.standard.set(isReverseHorizontalEnabled, forKey: Keys.reverseHorizontal) }
    }

    /// 120Hz Mac Mouse Fix-style smooth scrolling for macOS apps & creative timelines.
    @Published public var isSmoothScrollEnabled: Bool {
        didSet {
            UserDefaults.standard.set(isSmoothScrollEnabled, forKey: Keys.smoothScroll)
            if !isSmoothScrollEnabled { smoothEngine.reset() }
            syncInterceptorFlags()
        }
    }

    /// Smooth scroll feel: Crisp / Balanced / Silky.
    @Published public var smoothness: MouseScrollSmoothness {
        didSet {
            UserDefaults.standard.set(smoothness.rawValue, forKey: Keys.smoothness)
            syncSmoothEngineConfig()
        }
    }

    /// When OFF (default, matching Mac Mouse Fix), scroll stops flush at top/bottom page limits with zero black gap.
    @Published public var isElasticBounceEnabled: Bool {
        didSet {
            UserDefaults.standard.set(isElasticBounceEnabled, forKey: Keys.elasticBounce)
            syncSmoothEngineConfig()
        }
    }

    /// Hold Shift + Scroll wheel to smoothly scroll horizontally with precision damping (Excel/Figma/Timelines).
    @Published public var isShiftHorizontalScrollEnabled: Bool {
        didSet { UserDefaults.standard.set(isShiftHorizontalScrollEnabled, forKey: Keys.shiftHorizontal) }
    }

    /// Scroll wheel speed multiplier (0.20x – 4.00x; default 1.00x calibrated to Mac Mouse Fix).
    @Published public var scrollMultiplier: Double {
        didSet {
            let clamped = max(0.2, min(4.0, scrollMultiplier))
            if abs(clamped - scrollMultiplier) > 0.001 {
                scrollMultiplier = clamped
                return
            }
            UserDefaults.standard.set(clamped, forKey: Keys.scrollMultiplierV2)
            syncInterceptorFlags()
        }
    }

    @Published public var isSideButtonsEnabled: Bool {
        didSet {
            UserDefaults.standard.set(isSideButtonsEnabled, forKey: Keys.sideButtons)
            syncInterceptorFlags()
        }
    }

    /// Simultaneous Left + Right mouse button click triggers Mission Control (like 3-finger trackpad swipe up).
    @Published public var isMissionControlChordEnabled: Bool {
        didSet {
            UserDefaults.standard.set(isMissionControlChordEnabled, forKey: Keys.missionControlChord)
            syncInterceptorFlags()
        }
    }

    /// User-added apps where smooth scrolling is bypassed (merged with built-in remote desktop exclusions).
    @Published public var customExcludedBundleIDs: [String] {
        didSet {
            UserDefaults.standard.set(customExcludedBundleIDs, forKey: Keys.excludedApps)
            rebuildExcludedSet()
        }
    }

    private var effectiveExcludedSet: Set<String> = MouseScrollTransform.defaultExcludedBundleIDs

    private init() {
        self.isReverseScrollEnabled = UserDefaults.standard.bool(forKey: Keys.reverseScroll)
        self.isReverseHorizontalEnabled = UserDefaults.standard.bool(forKey: Keys.reverseHorizontal)
        if UserDefaults.standard.object(forKey: Keys.smoothScroll) != nil {
            self.isSmoothScrollEnabled = UserDefaults.standard.bool(forKey: Keys.smoothScroll)
        } else {
            self.isSmoothScrollEnabled = true
        }
        if let rawSmooth = UserDefaults.standard.string(forKey: Keys.smoothness),
           let parsed = MouseScrollSmoothness(rawValue: rawSmooth) {
            self.smoothness = parsed
        } else {
            self.smoothness = .standard
        }
        self.isElasticBounceEnabled = UserDefaults.standard.bool(forKey: Keys.elasticBounce)
        if UserDefaults.standard.object(forKey: Keys.shiftHorizontal) != nil {
            self.isShiftHorizontalScrollEnabled = UserDefaults.standard.bool(forKey: Keys.shiftHorizontal)
        } else {
            self.isShiftHorizontalScrollEnabled = true
        }
        let savedMult = UserDefaults.standard.double(forKey: Keys.scrollMultiplierV2)
        self.scrollMultiplier = savedMult >= 0.2 ? min(4.0, savedMult) : 1.0
        self.isSideButtonsEnabled = UserDefaults.standard.bool(forKey: Keys.sideButtons)
        if UserDefaults.standard.object(forKey: Keys.missionControlChord) != nil {
            self.isMissionControlChordEnabled = UserDefaults.standard.bool(forKey: Keys.missionControlChord)
        } else {
            self.isMissionControlChordEnabled = true
        }
        self.customExcludedBundleIDs = UserDefaults.standard.stringArray(forKey: Keys.excludedApps) ?? []
        rebuildExcludedSet()
        syncSmoothEngineConfig()
    }

    private func rebuildExcludedSet() {
        effectiveExcludedSet = MouseScrollTransform.defaultExcludedBundleIDs.union(customExcludedBundleIDs)
    }

    private func syncSmoothEngineConfig() {
        smoothEngine.updateConfig(springOmega: smoothness.springOmega, elasticBounceEnabled: isElasticBounceEnabled)
    }

    public func toggleExcludeApp(bundleID: String) {
        let trimmed = bundleID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if let idx = customExcludedBundleIDs.firstIndex(of: trimmed) {
            customExcludedBundleIDs.remove(at: idx)
        } else {
            customExcludedBundleIDs.append(trimmed)
        }
    }

    public func isAppExcluded(_ bundleID: String) -> Bool {
        effectiveExcludedSet.contains(bundleID)
    }

    public func start() {
        syncInterceptorFlags()
        syncSmoothEngineConfig()
        updateTrackedFrontApp(NSWorkspace.shared.frontmostApplication)
        if appObserver == nil {
            appObserver = NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.didActivateApplicationNotification,
                object: nil,
                queue: .main
            ) { [weak self] note in
                let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                Task { @MainActor [weak self] in
                    self?.smoothEngine.reset()
                    self?.updateTrackedFrontApp(app ?? NSWorkspace.shared.frontmostApplication)
                }
            }
        }
    }

    private func updateTrackedFrontApp(_ app: NSRunningApplication?) {
        guard let app, let bid = app.bundleIdentifier, !bid.isEmpty else { return }
        frontmostBundleID = bid
        if bid != Bundle.main.bundleIdentifier && bid != "com.opensource.skymymac" {
            lastExternalAppBundleID = bid
            lastExternalAppName = app.localizedName ?? bid
        }
    }

    private func syncInterceptorFlags() {
        let needScrollTap = isReverseScrollEnabled || isSmoothScrollEnabled || abs(scrollMultiplier - 1.0) > 0.01
        KeyInterceptor.shared.updateMouseFixFlags(
            reverseScroll: needScrollTap,
            sideButtons: isSideButtonsEnabled,
            missionControlChord: isMissionControlChordEnabled
        )
    }

    public func stop() {
        smoothEngine.reset()
        if let appObserver {
            NSWorkspace.shared.notificationCenter.removeObserver(appObserver)
            self.appObserver = nil
        }
    }

    public func willSleep() {
        smoothEngine.reset()
    }

    /// Returns `true` if the discrete wheel event was swallowed and replaced by the 120Hz smooth continuous stream.
    public func handleScrollEvent(_ event: CGEvent) -> Bool {
        let isContinuous = event.getIntegerValueField(.scrollWheelEventIsContinuous) != 0
        guard !isContinuous else { return false } // Never touch MacBook Trackpad!

        let needScrollTap = isReverseScrollEnabled || isSmoothScrollEnabled || abs(scrollMultiplier - 1.0) > 0.01
        guard needScrollTap else { return false }

        // Bypass smooth momentum when Cmd / Ctrl / Option is held (zoom in Premiere/CapCut/DaVinci/Photoshop/Figma/Browser)
        // or when the active app is in the smooth-scroll exclusion list (Remote Desktop / VMs / user-excluded).
        let zoomMods: CGEventFlags = [.maskCommand, .maskControl, .maskAlternate]
        let isZoomGesture = !event.flags.intersection(zoomMods).isEmpty
        let isExcludedApp = !frontmostBundleID.isEmpty && effectiveExcludedSet.contains(frontmostBundleID)

        if isSmoothScrollEnabled && !isZoomGesture && !isExcludedApp {
            var dY = Double(event.getIntegerValueField(.scrollWheelEventDeltaAxis1))
            var dX = Double(event.getIntegerValueField(.scrollWheelEventDeltaAxis2))
            // Fallback to point delta if a mouse driver reports 0 integer line delta
            if dY == 0 {
                let pY = Double(event.getIntegerValueField(.scrollWheelEventPointDeltaAxis1))
                if abs(pY) >= 1 { dY = pY > 0 ? 1.0 : -1.0 }
            }
            if dX == 0 {
                let pX = Double(event.getIntegerValueField(.scrollWheelEventPointDeltaAxis2))
                if abs(pX) >= 1 { dX = pX > 0 ? 1.0 : -1.0 }
            }
            guard dY != 0 || dX != 0 else { return false }

            let shiftHeld = event.flags.contains(.maskShift)
            let resolvedAxes = MouseScrollTransform.resolveAxes(
                deltaY: dY,
                deltaX: dX,
                shiftHeld: shiftHeld,
                shiftHorizontalEnabled: isShiftHorizontalScrollEnabled
            )

            // Strip Shift if we already remapped vertical wheel -> horizontal axis so target apps don't double-remap
            var passFlags = event.flags.intersection([.maskShift])
            if resolvedAxes.consumedShift {
                passFlags.remove(.maskShift)
            }

            smoothEngine.enqueueDiscreteNotch(
                deltaY: resolvedAxes.deltaY,
                deltaX: resolvedAxes.deltaX,
                reverseVertical: isReverseScrollEnabled,
                reverseHorizontal: resolvedAxes.consumedShift
                    ? isReverseScrollEnabled
                    : (isReverseScrollEnabled && isReverseHorizontalEnabled),
                multiplier: scrollMultiplier,
                flags: passFlags,
                isHorizontalPrecision: resolvedAxes.consumedShift || resolvedAxes.deltaX != 0
            )
            return true
        }

        MouseScrollTransform.apply(
            to: event,
            reverseVertical: isReverseScrollEnabled,
            reverseHorizontal: isReverseScrollEnabled && isReverseHorizontalEnabled,
            multiplier: scrollMultiplier
        )
        return false
    }

    public func handleOtherMouseDown(_ event: CGEvent) -> Bool {
        guard isSideButtonsEnabled else { return false }
        let buttonNumber = event.getIntegerValueField(.mouseEventButtonNumber)
        // Button 3 = Mouse Back, Button 4 = Mouse Forward -> Cmd+[ / Cmd+]
        let keyCode: CGKeyCode
        if buttonNumber == 3 {
            keyCode = 33 // '['
        } else if buttonNumber == 4 {
            keyCode = 30 // ']'
        } else {
            return false
        }
        DispatchQueue.main.async {
            let src = CGEventSource(stateID: .privateState)
            if let dn = CGEvent(keyboardEventSource: src, virtualKey: keyCode, keyDown: true),
               let up = CGEvent(keyboardEventSource: src, virtualKey: keyCode, keyDown: false) {
                dn.flags = .maskCommand
                up.flags = .maskCommand
                dn.setIntegerValueField(.eventSourceUserData, value: VietnameseInputManager.syntheticEventMarker)
                up.setIntegerValueField(.eventSourceUserData, value: VietnameseInputManager.syntheticEventMarker)
                dn.post(tap: .cgSessionEventTap)
                up.post(tap: .cgSessionEventTap)
            }
        }
        return true
    }
}
