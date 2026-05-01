import Foundation
import ScreenCaptureKit

public actor ScreenCaptureKitVideoCaptureBackend: VideoCapturing {
    private var stream: SCStream?
    private var output: ScreenCaptureKitVideoOutput?

    public init() {}

    public func availableSources() async throws -> [VideoSourceDescriptor] {
        let content = try await SCShareableContent.current

        return content.displays.map { display in
            VideoSourceDescriptor(
                id: Self.sourceID(for: display.displayID),
                name: "Display \(display.displayID)"
            )
        }
    }

    public func start(source: VideoSourceDescriptor) async throws -> AsyncStream<VideoFrame> {
        let content = try await SCShareableContent.current
        guard let display = content.displays.first(where: { Self.sourceID(for: $0.displayID) == source.id }) else {
            throw VideoCaptureError.sourceUnavailable(source)
        }

        let filter = SCContentFilter(display: display, excludingWindows: [])
        let configuration = SCStreamConfiguration()
        configuration.width = max(display.width, 2)
        configuration.height = max(display.height, 2)
        configuration.minimumFrameInterval = CMTime(value: 1, timescale: 2)
        configuration.queueDepth = 2
        configuration.showsCursor = false
        configuration.capturesAudio = false

        let output = ScreenCaptureKitVideoOutput(sourceId: source.id)
        let stream = SCStream(filter: filter, configuration: configuration, delegate: nil)
        try stream.addStreamOutput(output, type: .screen, sampleHandlerQueue: output.queue)
        try await stream.startCapture()

        RuntimeLog.append("screenCaptureKit.video.startCapture.done displayID=\(display.displayID)")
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

private final class ScreenCaptureKitVideoOutput: NSObject, SCStreamOutput, @unchecked Sendable {
    let queue = DispatchQueue(label: "NativeAudioTranslator.ScreenCaptureKitVideoOutput")

    private let sourceId: String
    private let continuation: AsyncStream<VideoFrame>.Continuation
    let frames: AsyncStream<VideoFrame>
    private var sampleBufferCount = 0

    init(sourceId: String) {
        self.sourceId = sourceId

        var continuation: AsyncStream<VideoFrame>.Continuation?
        self.frames = AsyncStream { continuation = $0 }
        self.continuation = continuation!
        super.init()
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .screen, sampleBuffer.isValid else {
            RuntimeLog.append("screenCaptureKit.video.sampleBuffer.ignored type=\(type) valid=\(sampleBuffer.isValid)")
            return
        }

        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else {
            RuntimeLog.append("screenCaptureKit.video.sampleBuffer.decodeFailed")
            return
        }

        sampleBufferCount += 1
        if sampleBufferCount <= 5 || sampleBufferCount % 30 == 0 {
            RuntimeLog.append("screenCaptureKit.video.sampleBuffer count=\(sampleBufferCount)")
        }

        continuation.yield(VideoFrame(
            sourceId: sourceId,
            timestamp: CMSampleBufferGetPresentationTimeStamp(sampleBuffer).seconds.dateFromMediaTime,
            width: CVPixelBufferGetWidth(pixelBuffer),
            height: CVPixelBufferGetHeight(pixelBuffer),
            pixelBuffer: pixelBuffer
        ))
    }

    func finish() {
        continuation.finish()
    }
}

private extension Double {
    var dateFromMediaTime: Date {
        Date(timeIntervalSince1970: self)
    }
}
