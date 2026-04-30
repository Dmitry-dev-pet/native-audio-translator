import Foundation

public struct AudioFrame: Equatable, Sendable {
    public var samples: [Float]
    public var sampleRate: Double
    public var channelCount: Int
    public var timestamp: Date

    public init(
        samples: [Float],
        sampleRate: Double,
        channelCount: Int,
        timestamp: Date
    ) {
        self.samples = samples
        self.sampleRate = sampleRate
        self.channelCount = channelCount
        self.timestamp = timestamp
    }
}

public struct AudioSourceDescriptor: Equatable, Identifiable, Sendable {
    public var id: String
    public var displayName: String

    public init(id: String, displayName: String) {
        self.id = id
        self.displayName = displayName
    }
}
