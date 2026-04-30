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

    public init() {
        var continuation: AsyncStream<SpeechChunk>.Continuation?
        self.stream = AsyncStream { continuation = $0 }
        self.continuation = continuation!
    }

    public func start(language: LanguageCode, mode: ProcessingMode) async throws {
        guard SFSpeechRecognizer.authorizationStatus() == .authorized else {
            throw SpeechRecognitionError.permissionMissing
        }

        guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: language.rawValue)) else {
            throw SpeechRecognitionError.unsupportedLanguage(language)
        }

        if mode == .offlineOnly, recognizer.supportsOnDeviceRecognition == false {
            throw SpeechRecognitionError.onDeviceRecognitionUnavailable(language)
        }

        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        if recognizer.supportsOnDeviceRecognition {
            request.requiresOnDeviceRecognition = mode != .allowNetworkFallback
        }

        let task = recognizer.recognitionTask(with: request) { [continuation] result, error in
            if error != nil {
                continuation.finish()
                return
            }

            guard let result else {
                return
            }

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
        }
    }

    public func accept(_ frame: AudioFrame) async {
        guard let buffer = AVAudioPCMBuffer(audioFrame: frame) else {
            return
        }

        queue.sync {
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
