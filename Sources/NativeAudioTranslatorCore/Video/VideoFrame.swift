import Foundation
import CoreVideo
import CoreGraphics

public struct VideoFrame: Equatable, @unchecked Sendable {
    public var sourceId: String
    public var timestamp: Date
    public var width: Int
    public var height: Int
    public var pixelBuffer: CVPixelBuffer?
    public var cgImage: CGImage?

    public init(
        sourceId: String,
        timestamp: Date,
        width: Int,
        height: Int,
        pixelBuffer: CVPixelBuffer? = nil,
        cgImage: CGImage? = nil
    ) {
        self.sourceId = sourceId
        self.timestamp = timestamp
        self.width = width
        self.height = height
        self.pixelBuffer = pixelBuffer
        self.cgImage = cgImage
    }

    public static func == (lhs: VideoFrame, rhs: VideoFrame) -> Bool {
        lhs.sourceId == rhs.sourceId
            && lhs.timestamp == rhs.timestamp
            && lhs.width == rhs.width
            && lhs.height == rhs.height
    }
}
