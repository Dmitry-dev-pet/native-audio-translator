import Foundation
import CoreGraphics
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
        configuration.minimumFrameInterval = CMTime(value: 1, timescale: 1)
        configuration.queueDepth = 1
        configuration.showsCursor = false
        configuration.capturesAudio = false

        let output = ScreenCaptureKitVideoOutput(
            sourceId: source.id,
            filter: filter,
            configuration: configuration,
            width: max(display.width, 2),
            height: max(display.height, 2)
        )
        output.startPolling()

        RuntimeLog.append("screenCaptureKit.video.polling.start displayID=\(display.displayID) intervalSeconds=1")
        self.output = output
        return output.frames
    }

    public func stop() async {
        try? await stream?.stopCapture()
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
    private let filter: SCContentFilter
    private let configuration: SCStreamConfiguration
    private let width: Int
    private let height: Int
    private let continuation: AsyncStream<VideoFrame>.Continuation
    let frames: AsyncStream<VideoFrame>
    private var sampleBufferCount = 0
    private var pollingTimer: DispatchSourceTimer?
    private var pollingFrameCount = 0

    init(
        sourceId: String,
        filter: SCContentFilter,
        configuration: SCStreamConfiguration,
        width: Int,
        height: Int
    ) {
        self.sourceId = sourceId
        self.filter = filter
        self.configuration = configuration
        self.width = width
        self.height = height

        var continuation: AsyncStream<VideoFrame>.Continuation?
        self.frames = AsyncStream { continuation = $0 }
        self.continuation = continuation!
        super.init()
    }

    func startPolling() {
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now(), repeating: .seconds(1), leeway: .milliseconds(120))
        timer.setEventHandler { [weak self] in
            self?.captureDisplaySnapshot()
        }
        pollingTimer = timer
        timer.resume()
    }

    private func captureDisplaySnapshot() {
        pollingFrameCount += 1
        RuntimeLog.append("screenCaptureKit.video.polling.frame count=\(pollingFrameCount)")
        SCScreenshotManager.captureImage(
            contentFilter: filter,
            configuration: configuration
        ) { [sourceId, width, height, continuation] image, error in
            if let error {
                RuntimeLog.append("screenCaptureKit.video.polling.error \(error.localizedDescription)")
                return
            }

            guard let image else {
                RuntimeLog.append("screenCaptureKit.video.polling.emptyImage")
                return
            }

            continuation.yield(VideoFrame(
                sourceId: sourceId,
                timestamp: Date(),
                width: image.width == 0 ? width : image.width,
                height: image.height == 0 ? height : image.height,
                cgImage: image
            ))
        }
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
        pollingTimer?.cancel()
        pollingTimer = nil
        continuation.finish()
    }
}

private extension Double {
    var dateFromMediaTime: Date {
        Date(timeIntervalSince1970: self)
    }
}
