import Foundation
import IOKit

/// Thread-safe, zero-process-spawn IOKit AppleSMC reader.
public final class SMCClient: @unchecked Sendable {
    public static let shared = SMCClient()

    private let lock = NSLock()
    private var conn: io_connect_t = 0

    private init() {
        connectIfNeeded()
    }

    deinit {
        if conn != 0 { IOServiceClose(conn) }
    }

    private func connectIfNeeded() {
        guard conn == 0 else { return }
        let svc = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"))
        guard svc != 0 else { return }
        defer { IOObjectRelease(svc) }
        if IOServiceOpen(svc, mach_task_self_, 0, &conn) != KERN_SUCCESS {
            conn = 0
        }
    }

    private static func fourCC(_ s: String) -> UInt32 {
        s.utf8.reduce(0) { ($0 << 8) | UInt32($1) }
    }

    public func readBytes(key: String, size: UInt32) -> [UInt8]? {
        lock.lock()
        defer { lock.unlock() }
        connectIfNeeded()
        guard conn != 0, size > 0, size <= 32 else { return nil }

        var inp = [UInt8](repeating: 0, count: 80)
        let code = Self.fourCC(key)
        withUnsafeBytes(of: code) { inp.replaceSubrange(0..<4, with: $0) }
        withUnsafeBytes(of: size) { inp.replaceSubrange(28..<32, with: $0) }
        inp[42] = 5 // kSMCReadKey

        var out = [UInt8](repeating: 0, count: 80)
        var outSize = 80
        let kr = IOConnectCallStructMethod(conn, 2, inp, 80, &out, &outSize)
        guard kr == KERN_SUCCESS && out[40] == 0 else { return nil }
        return Array(out[48..<(48 + Int(size))])
    }

    public func readFloat(key: String) -> Double? {
        guard let b = readBytes(key: key, size: 4), b.count == 4 else { return nil }
        let bits = b.withUnsafeBytes { $0.loadUnaligned(as: UInt32.self) }
        let val = Double(Float(bitPattern: bits))
        return val.isFinite ? val : nil
    }

    public func readUInt8(key: String) -> UInt8? {
        readBytes(key: key, size: 1)?.first
    }

    public func readFanCount() -> Int {
        Int(readUInt8(key: "FNum") ?? 0)
    }

    public func isChargingBypassedInSMC() -> Bool {
        if let chte = readBytes(key: "CHTE", size: 4), chte == [0x01, 0x00, 0x00, 0x00] {
            return true
        }
        if let ch0b = readUInt8(key: "CH0B"), ch0b == 0x02 {
            return true
        }
        if let bff0 = readUInt8(key: "bfF0"), bff0 == 0x01 || bff0 == 0x02 {
            return true
        }
        return false
    }

    public func isAdapterDisabledInSMC() -> Bool {
        if let ch0i = readUInt8(key: "CH0I"), ch0i == 0x01 {
            return true
        }
        if let ch0j = readUInt8(key: "CH0J"), ch0j == 0x01 {
            return true
        }
        if let chie = readUInt8(key: "CHIE"), chie != 0x00 {
            return true
        }
        return false
    }

    /// Reads valid Apple Silicon (M1 / M2 / M3 / M4) CPU/SoC temperature average (°C) from SMC sensor keys.
    public func readAverageCPUTemperature() -> Double? {
        let readings = readValidSoCTemperatures()
        guard !readings.isEmpty else { return nil }
        return readings.reduce(0, +) / Double(readings.count)
    }

    /// Reads the hottest valid CPU/GPU/SoC sensor reading (°C) for conservative thermal safety.
    public func readMaxTemperature() -> Double? {
        readValidSoCTemperatures().max()
    }

    private func readValidSoCTemperatures() -> [Double] {
        let candidateKeys = [
            // M1 / M1 Pro / Max / Ultra CPU & GPU
            "Tp09", "Tp0T", "Tp01", "Tp05", "Tp0D", "Tp0H", "Tp0L", "Tp0P", "Tp0X", "Tp0b", "Te05", "Te0L", "Te0P", "Te0S",
            "Tg05", "Tg0D", "Tg0L", "Tg0T",
            // M2 / M2 Pro / Max / Ultra CPU & GPU
            "Tp1h", "Tp1t", "Tp1p", "Tp1l", "Tp0f", "Tp0j", "Tg0f", "Tg0j",
            // M3 / M4 / Pro / Max
            "Tf04", "Tf09", "Tf0A", "Tf0B", "Tf0D", "Tf0E", "Tf44", "Tf49", "Tf4A", "Tf4B", "Tf4D", "Tf4E", "TW0P"
        ]
        var readings: [Double] = []
        for key in candidateKeys {
            if let temp = readFloat(key: key), temp > 10.0 && temp < 120.0 {
                readings.append(temp)
            }
        }
        return readings
    }
}
