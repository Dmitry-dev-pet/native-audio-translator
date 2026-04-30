import AVFoundation
import Foundation
import Speech

public final class AppleSpeechEngine: SpeechRecognizing, @unchecked Sendable {
    private let queue = DispatchQueue(label: "NativeAudioTranslator.AppleSpeechEngine")

    private var recognizer: SFSpeechRecognizer?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var stream: AsyncStream<SpeechChunk>?
    private var continuation: AsyncStream<SpeechChunk>.Continuation?
    private var currentLanguage: LanguageCode?
    private var acceptedFrameCount = 0
    private var isStopping = false
    private var lastEnd: SpeechRecognitionSessionEnd?

    public init() {}

    public func start(language: LanguageCode, mode: ProcessingMode) async throws {
        RuntimeLog.append("appleSpeech.start.begin language=\(language.rawValue) mode=\(mode)")
        guard SFSpeechRecognizer.authorizationStatus() == .authorized else {
            RuntimeLog.append("appleSpeech.start.permissionMissing")
            throw SpeechRecognitionError.permissionMissing
        }

        guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: language.rawValue)) else {
            RuntimeLog.append("appleSpeech.start.unsupportedLanguage \(language.rawValue)")
            throw SpeechRecognitionError.unsupportedLanguage(language)
        }

        if mode == .offlineOnly, recognizer.supportsOnDeviceRecognition == false {
            RuntimeLog.append("appleSpeech.start.onDeviceUnavailable \(language.rawValue)")
            throw SpeechRecognitionError.onDeviceRecognitionUnavailable(language)
        }

        var continuation: AsyncStream<SpeechChunk>.Continuation?
        let stream = AsyncStream<SpeechChunk> { continuation = $0 }
        guard let continuation else {
            RuntimeLog.append("appleSpeech.start.streamCreationFailed")
            throw SpeechRecognitionError.backendUnavailable("Speech event stream was not created")
        }

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        if recognizer.supportsOnDeviceRecognition {
            request.requiresOnDeviceRecognition = mode != .allowNetworkFallback
        }

        let task = recognizer.recognitionTask(with: request) { [weak self, continuation] result, error in
            if let error {
                RuntimeLog.append("appleSpeech.task.error \(error)")
                let nsError = error as NSError
                let end = Self.sessionEnd(for: nsError)
                self?.finishCurrentSession(end)
                continuation.finish()
                return
            }

            guard let result else {
                return
            }

            RuntimeLog.append("appleSpeech.task.result isFinal=\(result.isFinal) chars=\(result.bestTranscription.formattedString.count)")
            continuation.yield(SpeechChunk(
                text: result.bestTranscription.formattedString,
                timestamp: Date(),
                status: result.isFinal ? .final : .partial,
                confidence: nil,
                language: language
            ))
        }

        queue.sync {
            self.recognizer = recognizer
            self.request = request
            self.task = task
            self.stream = stream
            self.continuation = continuation
            self.currentLanguage = language
            self.acceptedFrameCount = 0
            self.isStopping = false
            self.lastEnd = nil
        }
        RuntimeLog.append("appleSpeech.start.done supportsOnDevice=\(recognizer.supportsOnDeviceRecognition)")
    }

    public func accept(_ frame: AudioFrame) async {
        guard let buffer = AVAudioPCMBuffer(audioFrame: frame) else {
            RuntimeLog.append("appleSpeech.accept.bufferConversionFailed samples=\(frame.samples.count) sampleRate=\(frame.sampleRate) channels=\(frame.channelCount)")
            return
        }

        queue.sync {
            acceptedFrameCount += 1
            if acceptedFrameCount <= 5 || acceptedFrameCount % 50 == 0 {
                RuntimeLog.append("appleSpeech.accept.frame count=\(acceptedFrameCount) frameLength=\(buffer.frameLength)")
            }
            request?.append(buffer)
        }
    }

    public func events() -> AsyncStream<SpeechChunk> {
        queue.sync {
            if let stream {
                return stream
            }

            RuntimeLog.append("appleSpeech.events.missingStream")
            return AsyncStream { $0.finish() }
        }
    }

    public func lastSessionEnd() async -> SpeechRecognitionSessionEnd? {
        queue.sync {
            lastEnd
        }
    }

    public func stop() async {
        queue.sync {
            isStopping = true
            lastEnd = .stopped
            request?.endAudio()
            task?.finish()
            continuation?.finish()
            task = nil
            request = nil
            recognizer = nil
            stream = nil
            continuation = nil
            currentLanguage = nil
        }
        RuntimeLog.append("appleSpeech.stop.done")
    }

    private func finishCurrentSession(_ end: SpeechRecognitionSessionEnd) {
        queue.sync {
            if isStopping {
                lastEnd = .stopped
                return
            }

            lastEnd = end
            switch end {
            case .dictationDisabled:
                RuntimeLog.append("appleSpeech.issue.dictationDisabled")
            case .noSpeechDetected:
                RuntimeLog.append("appleSpeech.issue.noSpeechDetected")
            case let .failed(message):
                RuntimeLog.append("appleSpeech.issue.failed \(message)")
            case .stopped:
                break
            }
        }
    }

    private static func sessionEnd(for error: NSError) -> SpeechRecognitionSessionEnd {
        if error.domain == "kLSRErrorDomain", error.code == 201 {
            return .dictationDisabled
        }

        if error.domain == "kAFAssistantErrorDomain", error.code == 1110 {
            return .noSpeechDetected
        }

        return .failed("\(error.domain)#\(error.code)")
    }
}

private extension AVAudioPCMBuffer {
    convenience init?(audioFrame: AudioFrame) {
        guard audioFrame.channelCount > 0 else {
            return nil
        }

        let frameCount = audioFrame.samples.count / audioFrame.channelCount
        guard frameCount > 0 else {
            return nil
        }

        guard let format = AVAudioFormat(
            commonFormat: .pcmFormatFloat32,
            sampleRate: audioFrame.sampleRate,
            channels: AVAudioChannelCount(audioFrame.channelCount),
            interleaved: false
        ) else {
            return nil
        }

        self.init(pcmFormat: format, frameCapacity: AVAudioFrameCount(frameCount))
        self.frameLength = AVAudioFrameCount(frameCount)

        guard let channelData = floatChannelData else {
            return nil
        }

        for channel in 0..<audioFrame.channelCount {
            for frameIndex in 0..<frameCount {
                channelData[channel][frameIndex] = audioFrame.samples[frameIndex * audioFrame.channelCount + channel]
            }
        }
    }
}
