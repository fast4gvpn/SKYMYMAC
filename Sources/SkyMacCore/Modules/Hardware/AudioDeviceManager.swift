import Foundation
import CoreAudio
import AudioToolbox
import Combine

public struct AudioEndpointItem: Identifiable, Equatable, Sendable {
    public let id: AudioDeviceID
    public let name: String
    public let transportSymbol: String
    public let isInput: Bool
}

/// Native CoreAudio Output/Input switcher + Global Hardware Microphone Mute.
@MainActor
public final class AudioDeviceManager: ObservableObject, SkyModule {
    public static let shared = AudioDeviceManager()
    public let moduleID = "audio_devices"

    @Published public private(set) var outputDevices: [AudioEndpointItem] = []
    @Published public private(set) var inputDevices: [AudioEndpointItem] = []
    @Published public private(set) var currentOutputID: AudioDeviceID = 0
    @Published public private(set) var currentInputID: AudioDeviceID = 0
    @Published public private(set) var isMicMuted: Bool = false
    @Published public private(set) var outputVolume: Float = 0.5

    private var savedPremuteInputVolume: Float = 0.8
    private var listenersRegistered = false

    private init() {}

    public func start() {
        refresh()
        registerSystemListeners()
    }

    public func stop() {
        if isMicMuted {
            setMicMuted(false)
        }
    }

    public func setPopoverVisible(_ visible: Bool) {
        if visible {
            refresh()
        }
    }

    public func refresh() {
        let allIDs = Self.fetchAllDeviceIDs()
        var outs: [AudioEndpointItem] = []
        var ins: [AudioEndpointItem] = []

        for devID in allIDs {
            guard let name = Self.deviceName(devID), !name.isEmpty else { continue }
            // Hide internal aggregate helper devices created transiently by apps
            if name.hasPrefix("CADefaultDeviceAggregate") { continue }
            let symbol = Self.transportIcon(devID)
            if Self.channelCount(devID, scope: kAudioObjectPropertyScopeOutput) > 0 {
                outs.append(AudioEndpointItem(id: devID, name: name, transportSymbol: symbol, isInput: false))
            }
            if Self.channelCount(devID, scope: kAudioObjectPropertyScopeInput) > 0 {
                ins.append(AudioEndpointItem(id: devID, name: name, transportSymbol: symbol, isInput: true))
            }
        }

        outputDevices = outs
        inputDevices = ins
        currentOutputID = Self.defaultDevice(selector: kAudioHardwarePropertyDefaultOutputDevice)
        currentInputID = Self.defaultDevice(selector: kAudioHardwarePropertyDefaultInputDevice)
        if currentInputID != 0 {
            isMicMuted = Self.readMuteState(deviceID: currentInputID, scope: kAudioObjectPropertyScopeInput)
        }
        if currentOutputID != 0 {
            outputVolume = Self.readVolume(deviceID: currentOutputID, scope: kAudioObjectPropertyScopeOutput) ?? outputVolume
        }
    }

    public func selectOutput(_ deviceID: AudioDeviceID) {
        var id = deviceID
        let size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var outAddr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        AudioObjectSetPropertyData(AudioObjectID(kAudioObjectSystemObject), &outAddr, 0, nil, size, &id)

        var sysAddr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultSystemOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        AudioObjectSetPropertyData(AudioObjectID(kAudioObjectSystemObject), &sysAddr, 0, nil, size, &id)
        refresh()
    }

    public func selectInput(_ deviceID: AudioDeviceID) {
        var id = deviceID
        let size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var inAddr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultInputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        AudioObjectSetPropertyData(AudioObjectID(kAudioObjectSystemObject), &inAddr, 0, nil, size, &id)
        refresh()
    }

    public func setOutputVolume(_ level: Float) {
        let clamped = max(0.0, min(1.0, level))
        let dev = currentOutputID != 0 ? currentOutputID : Self.defaultDevice(selector: kAudioHardwarePropertyDefaultOutputDevice)
        guard dev != 0 else { return }
        Self.writeVolume(deviceID: dev, scope: kAudioObjectPropertyScopeOutput, volume: clamped)
        outputVolume = clamped
    }

    public func toggleMicMute() {
        setMicMuted(!isMicMuted)
        HUDToastManager.shared.show(
            icon: isMicMuted ? "mic.slash.fill" : "mic.fill",
            title: isMicMuted ? tr("Đã TẮT Micro toàn cục", "Microphone MUTED") : tr("Đã BẬT Micro", "Microphone ON"),
            tint: isMicMuted ? Tone.bad : Tone.good,
            duration: 1.0
        )
    }

    public func setMicMuted(_ muted: Bool) {
        let dev = currentInputID != 0 ? currentInputID : Self.defaultDevice(selector: kAudioHardwarePropertyDefaultInputDevice)
        guard dev != 0 else { return }

        var appliedHardwareMute = false
        var muteVal: UInt32 = muted ? 1 : 0
        let size = UInt32(MemoryLayout<UInt32>.size)

        for element: UInt32 in [kAudioObjectPropertyElementMain, 1, 2] {
            var addr = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyMute,
                mScope: kAudioObjectPropertyScopeInput,
                mElement: element
            )
            if AudioObjectHasProperty(dev, &addr) {
                var settable: DarwinBoolean = false
                if AudioObjectIsPropertySettable(dev, &addr, &settable) == noErr, settable.boolValue {
                    if AudioObjectSetPropertyData(dev, &addr, 0, nil, size, &muteVal) == noErr {
                        appliedHardwareMute = true
                    }
                }
            }
        }

        // Fallback for USB mics without a dedicated mute control: zero/restore input gain scalar
        if !appliedHardwareMute {
            if muted {
                if let curVol = Self.readVolume(deviceID: dev, scope: kAudioObjectPropertyScopeInput), curVol > 0.02 {
                    savedPremuteInputVolume = curVol
                }
                Self.writeVolume(deviceID: dev, scope: kAudioObjectPropertyScopeInput, volume: 0.0)
            } else {
                Self.writeVolume(deviceID: dev, scope: kAudioObjectPropertyScopeInput, volume: max(0.5, savedPremuteInputVolume))
            }
        }

        isMicMuted = muted
    }

    private func registerSystemListeners() {
        guard !listenersRegistered else { return }
        listenersRegistered = true
        let sysObj = AudioObjectID(kAudioObjectSystemObject)
        let selectors: [AudioObjectPropertySelector] = [
            kAudioHardwarePropertyDevices,
            kAudioHardwarePropertyDefaultOutputDevice,
            kAudioHardwarePropertyDefaultInputDevice
        ]
        for sel in selectors {
            var addr = AudioObjectPropertyAddress(
                mSelector: sel,
                mScope: kAudioObjectPropertyScopeGlobal,
                mElement: kAudioObjectPropertyElementMain
            )
            AudioObjectAddPropertyListenerBlock(sysObj, &addr, DispatchQueue.main) { [weak self] _, _ in
                Task { @MainActor [weak self] in
                    self?.refresh()
                }
            }
        }
    }

    // MARK: - CoreAudio Helpers

    private nonisolated static func fetchAllDeviceIDs() -> [AudioDeviceID] {
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size) == noErr,
              size > 0 else { return [] }
        let count = Int(size) / MemoryLayout<AudioDeviceID>.size
        var ids = [AudioDeviceID](repeating: 0, count: count)
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &ids) == noErr else {
            return []
        }
        return ids
    }

    private nonisolated static func defaultDevice(selector: AudioObjectPropertySelector) -> AudioDeviceID {
        var addr = AudioObjectPropertyAddress(
            mSelector: selector,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var devID: AudioDeviceID = 0
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, 0, nil, &size, &devID)
        return devID
    }

    private nonisolated static func deviceName(_ id: AudioDeviceID) -> String? {
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioObjectPropertyName,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var nameRef: CFString?
        var size = UInt32(MemoryLayout<CFString?>.size)
        let status = withUnsafeMutablePointer(to: &nameRef) { ptr in
            AudioObjectGetPropertyData(id, &addr, 0, nil, &size, ptr)
        }
        guard status == noErr, let name = nameRef as String? else { return nil }
        return name
    }

    private nonisolated static func channelCount(_ id: AudioDeviceID, scope: AudioObjectPropertyScope) -> Int {
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyStreamConfiguration,
            mScope: scope,
            mElement: kAudioObjectPropertyElementMain
        )
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(id, &addr, 0, nil, &size) == noErr, size > 0 else { return 0 }
        let rawPtr = UnsafeMutableRawPointer.allocate(byteCount: Int(size), alignment: MemoryLayout<AudioBufferList>.alignment)
        defer { rawPtr.deallocate() }
        guard AudioObjectGetPropertyData(id, &addr, 0, nil, &size, rawPtr) == noErr else { return 0 }
        let bufferList = UnsafeMutableAudioBufferListPointer(rawPtr.assumingMemoryBound(to: AudioBufferList.self))
        return bufferList.reduce(0) { $0 + Int($1.mNumberChannels) }
    }

    private nonisolated static func transportIcon(_ id: AudioDeviceID) -> String {
        var addr = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyTransportType,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var transport: UInt32 = 0
        var size = UInt32(MemoryLayout<UInt32>.size)
        AudioObjectGetPropertyData(id, &addr, 0, nil, &size, &transport)
        switch transport {
        case kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE:
            return "airpodspro"
        case kAudioDeviceTransportTypeHDMI, kAudioDeviceTransportTypeDisplayPort:
            return "display"
        case kAudioDeviceTransportTypeUSB:
            return "cable.connector"
        case kAudioDeviceTransportTypeAirPlay:
            return "airplayaudio"
        default:
            return "speaker.wave.2.fill"
        }
    }

    private nonisolated static func readMuteState(deviceID: AudioDeviceID, scope: AudioObjectPropertyScope) -> Bool {
        for element: UInt32 in [kAudioObjectPropertyElementMain, 1, 2] {
            var addr = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyMute,
                mScope: scope,
                mElement: element
            )
            if AudioObjectHasProperty(deviceID, &addr) {
                var muted: UInt32 = 0
                var size = UInt32(MemoryLayout<UInt32>.size)
                if AudioObjectGetPropertyData(deviceID, &addr, 0, nil, &size, &muted) == noErr {
                    return muted != 0
                }
            }
        }
        if let vol = readVolume(deviceID: deviceID, scope: scope) {
            return vol <= 0.001
        }
        return false
    }

    private nonisolated static func readVolume(deviceID: AudioDeviceID, scope: AudioObjectPropertyScope) -> Float? {
        for element: UInt32 in [kAudioObjectPropertyElementMain, 1, 2] {
            var addr = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyVolumeScalar,
                mScope: scope,
                mElement: element
            )
            if AudioObjectHasProperty(deviceID, &addr) {
                var vol: Float32 = 0
                var size = UInt32(MemoryLayout<Float32>.size)
                if AudioObjectGetPropertyData(deviceID, &addr, 0, nil, &size, &vol) == noErr {
                    return vol
                }
            }
        }
        return nil
    }

    private nonisolated static func writeVolume(deviceID: AudioDeviceID, scope: AudioObjectPropertyScope, volume: Float) {
        var v = max(0, min(1, volume))
        let size = UInt32(MemoryLayout<Float32>.size)
        for element: UInt32 in [kAudioObjectPropertyElementMain, 1, 2] {
            var addr = AudioObjectPropertyAddress(
                mSelector: kAudioDevicePropertyVolumeScalar,
                mScope: scope,
                mElement: element
            )
            if AudioObjectHasProperty(deviceID, &addr) {
                AudioObjectSetPropertyData(deviceID, &addr, 0, nil, size, &v)
            }
        }
    }
}
