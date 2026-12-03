import CoreGraphics

public struct WindowFrameHistory<Key: Hashable> {
    private var savedFrames: [Key: CGRect] = [:]
    private var lastAppliedFrames: [Key: CGRect] = [:]

    public init() {}

    public mutating func recordBeforeSnap(key: Key, currentFrame: CGRect) {
        if let applied = lastAppliedFrames[key], Self.approxEqual(applied, currentFrame) {
            return
        }
        savedFrames[key] = currentFrame
    }

    public mutating func recordAfterSnap(key: Key, appliedFrame: CGRect) {
        lastAppliedFrames[key] = appliedFrame
    }

    public mutating func popRestoreFrame(for key: Key) -> CGRect? {
        lastAppliedFrames.removeValue(forKey: key)
        return savedFrames.removeValue(forKey: key)
    }

    public static func scaledFrame(_ frame: CGRect, from sourceBounds: CGRect, to targetBounds: CGRect) -> CGRect {
        guard sourceBounds.width > 0, sourceBounds.height > 0 else { return frame }
        let widthRatio = targetBounds.width / sourceBounds.width
        let heightRatio = targetBounds.height / sourceBounds.height
        let newW = min(targetBounds.width, max(200, (frame.width * widthRatio).rounded()))
        let newH = min(targetBounds.height, max(150, (frame.height * heightRatio).rounded()))
        let relX = (frame.minX - sourceBounds.minX) / max(1, sourceBounds.width - frame.width)
        let relY = (frame.minY - sourceBounds.minY) / max(1, sourceBounds.height - frame.height)
        let newX = targetBounds.minX + max(0, min(1, relX)) * max(0, targetBounds.width - newW)
        let newY = targetBounds.minY + max(0, min(1, relY)) * max(0, targetBounds.height - newH)
        return CGRect(x: newX.rounded(), y: newY.rounded(), width: newW, height: newH)
    }

    private static func approxEqual(_ a: CGRect, _ b: CGRect, tolerance: CGFloat = 4) -> Bool {
        abs(a.minX - b.minX) <= tolerance &&
        abs(a.minY - b.minY) <= tolerance &&
        abs(a.width - b.width) <= tolerance &&
        abs(a.height - b.height) <= tolerance
    }
}
