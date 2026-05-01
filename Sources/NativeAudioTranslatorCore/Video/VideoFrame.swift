import Foundation
import CoreVideo

public struct VideoFrame: Equatable, @unchecked Sendable {
    public var sourceId: String
    public var timestamp: Date
    public var width: Int
    public var height: Int
    public var pixelBuffer: CVPixelBuffer?

    public init(
        sourceId: String,
        timestamp: Date,
        width: Int,
        height: Int,
        pixelBuffer: CVPixelBuffer? = nil
    ) {
        self.sourceId = sourceId
        self.timestamp = timestamp
        self.width = width
        self.height = height
        self.pixelBuffer = pixelBuffer
    }

    public static func == (lhs: VideoFrame, rhs: VideoFrame) -> Bool {
        lhs.sourceId == rhs.sourceId
            && lhs.timestamp == rhs.timestamp
            && lhs.width == rhs.width
            && lhs.height == rhs.height
    }
}
