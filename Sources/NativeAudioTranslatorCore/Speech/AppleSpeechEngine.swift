import AVFoundation
import Foundation
import Speech

public final class AppleSpeechEngine: SpeechRecognizing, @unchecked Sendable {
    private let queue = DispatchQueue(label: "NativeAudioTranslator.AppleSpeechEngine")
    private let stream: AsyncStream<SpeechChunk>
    private let continuation: AsyncStream<SpeechChunk>.Continuation

    private var recognizer: SFSpeechRecognizer?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var currentLanguage: LanguageCode?
    private var acceptedFrameCount = 0

    public init() {
        var continuation: AsyncStream<SpeechChunk>.Continuation?
        self.stream = AsyncStream { continuation = $0 }
        self.continuation = continuation!
    }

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

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        if recognizer.supportsOnDeviceRecognition {
            request.requiresOnDeviceRecognition = mode != .allowNetworkFallback
        }

        let task = recognizer.recognitionTask(with: request) { [continuation] result, error in
            if let error {
                RuntimeLog.append("appleSpeech.task.error \(error)")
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
            self.currentLanguage = language
            self.acceptedFrameCount = 0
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
        stream
    }

    public func stop() async {
        queue.sync {
            request?.endAudio()
            task?.finish()
            task = nil
            request = nil
            recognizer = nil
            currentLanguage = nil
        }
        RuntimeLog.append("appleSpeech.stop.done")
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
