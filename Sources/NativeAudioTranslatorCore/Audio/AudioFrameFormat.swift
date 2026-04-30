public struct AudioFrameFormat: Equatable, Sendable {
    public var sampleRate: Double
    public var channelCount: Int

    public init(sampleRate: Double, channelCount: Int) {
        self.sampleRate = sampleRate
        self.channelCount = channelCount
    }

    public static let speechMono16k = AudioFrameFormat(sampleRate: 16_000, channelCount: 1)
}

public protocol AudioFrameConverting: Sendable {
    func convert(_ frame: AudioFrame, to format: AudioFrameFormat) throws -> AudioFrame
}

public struct PassthroughAudioFrameConverter: AudioFrameConverting {
    public init() {}

    public func convert(_ frame: AudioFrame, to format: AudioFrameFormat) throws -> AudioFrame {
        guard frame.sampleRate == format.sampleRate, frame.channelCount == format.channelCount else {
            throw AudioCaptureError.unsupportedFormat(AudioFrameFormat(
                sampleRate: frame.sampleRate,
                channelCount: frame.channelCount
            ))
        }

        return frame
    }
}
