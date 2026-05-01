import CoreGraphics

public struct VideoOCRRegion: Equatable, Sendable {
    public var sourceId: String
    public var normalizedRect: CGRect

    public init(sourceId: String, normalizedRect: CGRect) {
        self.sourceId = sourceId
        self.normalizedRect = Self.clamped(normalizedRect)
    }

    public func applies(to frame: VideoFrame) -> Bool {
        sourceId == frame.sourceId
    }

    private static func clamped(_ rect: CGRect) -> CGRect {
        let x = min(max(rect.origin.x, 0), 1)
        let y = min(max(rect.origin.y, 0), 1)
        let maxWidth = max(1 - x, 0)
        let maxHeight = max(1 - y, 0)
        let width = min(max(rect.width, 0), maxWidth)
        let height = min(max(rect.height, 0), maxHeight)

        return CGRect(x: x, y: y, width: width, height: height)
    }
}
