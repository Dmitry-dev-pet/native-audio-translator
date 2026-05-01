import Foundation

public struct VideoFrame: Equatable, Sendable {
    public var sourceId: String
    public var timestamp: Date
    public var width: Int
    public var height: Int

    public init(
        sourceId: String,
        timestamp: Date,
        width: Int,
        height: Int
    ) {
        self.sourceId = sourceId
        self.timestamp = timestamp
        self.width = width
        self.height = height
    }
}
