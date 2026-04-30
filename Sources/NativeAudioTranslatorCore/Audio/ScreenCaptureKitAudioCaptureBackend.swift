import Foundation
import ScreenCaptureKit

public actor ScreenCaptureKitAudioCaptureBackend: AudioCaptureBackend {
    private var stream: SCStream?
    private var output: ScreenCaptureKitAudioOutput?

    public init() {}

    public func availableSources() async throws -> [AudioSourceDescriptor] {
        let content = try await SCShareableContent.current

        return content.displays.map { display in
            AudioSourceDescriptor(
                id: Self.sourceID(for: display.displayID),
                displayName: "Display \(display.displayID)"
            )
        }
    }

    public func start(source: AudioSourceDescriptor) async throws -> AsyncStream<AudioFrame> {
        let content = try await SCShareableContent.current
        guard let display = content.displays.first(where: { Self.sourceID(for: $0.displayID) == source.id }) else {
            throw AudioCaptureError.sourceUnavailable(source)
        }

        let filter = SCContentFilter(display: display, excludingWindows: [])
        let configuration = SCStreamConfiguration()
        configuration.width = max(display.width, 2)
        configuration.height = max(display.height, 2)
        configuration.minimumFrameInterval = CMTime(value: 1, timescale: 1)
        configuration.queueDepth = 3
        configuration.showsCursor = false
        configuration.capturesAudio = true
        configuration.excludesCurrentProcessAudio = true
        configuration.sampleRate = Int(AudioFrameFormat.speechMono16k.sampleRate)
        configuration.channelCount = AudioFrameFormat.speechMono16k.channelCount

        let output = ScreenCaptureKitAudioOutput()
        let stream = SCStream(filter: filter, configuration: configuration, delegate: nil)
        try stream.addStreamOutput(output, type: .audio, sampleHandlerQueue: output.queue)
        try await stream.startCapture()

        RuntimeLog.append("screenCaptureKit.startCapture.done displayID=\(display.displayID)")
        self.output = output
        self.stream = stream
        return output.frames
    }

    public func stop() async {
        guard let stream else {
            return
        }

        try? await stream.stopCapture()
        output?.finish()
        output = nil
        self.stream = nil
    }

    private static func sourceID(for displayID: CGDirectDisplayID) -> String {
        "screen-capture-kit.display.\(displayID)"
    }
}

private final class ScreenCaptureKitAudioOutput: NSObject, SCStreamOutput, @unchecked Sendable {
    let queue = DispatchQueue(label: "NativeAudioTranslator.ScreenCaptureKitAudioOutput")

    private let continuation: AsyncStream<AudioFrame>.Continuation
    let frames: AsyncStream<AudioFrame>
    private var sampleBufferCount = 0

    override init() {
        var continuation: AsyncStream<AudioFrame>.Continuation?
        self.frames = AsyncStream { continuation = $0 }
        self.continuation = continuation!
        super.init()
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .audio, sampleBuffer.isValid else {
            RuntimeLog.append("screenCaptureKit.sampleBuffer.ignored type=\(type) valid=\(sampleBuffer.isValid)")
            return
        }

        guard let frame = AudioFrame(sampleBuffer: sampleBuffer) else {
            RuntimeLog.append("screenCaptureKit.sampleBuffer.decodeFailed")
            return
        }

        sampleBufferCount += 1
        if sampleBufferCount <= 5 || sampleBufferCount % 50 == 0 {
            RuntimeLog.append("screenCaptureKit.sampleBuffer.audio count=\(sampleBufferCount) samples=\(frame.samples.count)")
        }
        continuation.yield(frame)
    }

    func finish() {
        continuation.finish()
    }
}

private extension AudioFrame {
    init?(sampleBuffer: CMSampleBuffer) {
        guard let formatDescription = CMSampleBufferGetFormatDescription(sampleBuffer),
              let streamDescription = CMAudioFormatDescriptionGetStreamBasicDescription(formatDescription)?.pointee else {
            return nil
        }

        var audioBufferList = AudioBufferList()
        var blockBuffer: CMBlockBuffer?
        let status = CMSampleBufferGetAudioBufferListWithRetainedBlockBuffer(
            sampleBuffer,
            bufferListSizeNeededOut: nil,
            bufferListOut: &audioBufferList,
            bufferListSize: MemoryLayout<AudioBufferList>.size,
            blockBufferAllocator: kCFAllocatorDefault,
            blockBufferMemoryAllocator: kCFAllocatorDefault,
            flags: kCMSampleBufferFlag_AudioBufferList_Assure16ByteAlignment,
            blockBufferOut: &blockBuffer
        )

        guard status == noErr else {
            return nil
        }

        let buffer = audioBufferList.mBuffers
        guard let data = buffer.mData else {
            return nil
        }

        let sampleCount = Int(buffer.mDataByteSize) / MemoryLayout<Float>.size
        let samples = data
            .assumingMemoryBound(to: Float.self)
            .withMemoryRebound(to: Float.self, capacity: sampleCount) { pointer in
                Array(UnsafeBufferPointer(start: pointer, count: sampleCount))
            }

        self.init(
            samples: samples,
            sampleRate: streamDescription.mSampleRate,
            channelCount: Int(streamDescription.mChannelsPerFrame),
            timestamp: CMSampleBufferGetPresentationTimeStamp(sampleBuffer).seconds.dateFromMediaTime
        )
    }
}

private extension Double {
    var dateFromMediaTime: Date {
        Date(timeIntervalSince1970: self)
    }
}
