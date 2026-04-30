import Foundation

public actor NativeAudioTranslationPipeline {
    private var runtime: NativeAudioTranslatorRuntime
    private var settings: UserSettings?
    private var audioTask: Task<Void, Never>?
    private var speechTask: Task<Void, Never>?

    public init(runtime: NativeAudioTranslatorRuntime) {
        self.runtime = runtime
    }

    public func prepare() async throws {
        settings = try await runtime.settingsStore.load()
        await runtime.sessionController.prepare()
    }

    public func start(source: AudioSourceDescriptor) async throws {
        let settings = try await runtime.settingsStore.load()
        self.settings = settings

        try await runtime.speechEngine.start(
            language: settings.sourceLanguage,
            mode: settings.processingMode
        )
        let frames = try await runtime.audioCapture.start(source: source)

        await runtime.sessionController.start()
        startAudioPump(frames: frames)
        startSpeechPump(settings: settings)
    }

    public func pause() async {
        audioTask?.cancel()
        speechTask?.cancel()
        audioTask = nil
        speechTask = nil
        await runtime.audioCapture.stop()
        await runtime.speechEngine.stop()
        await runtime.sessionController.pause()
    }

    public func stop() async {
        audioTask?.cancel()
        speechTask?.cancel()
        audioTask = nil
        speechTask = nil
        await runtime.audioCapture.stop()
        await runtime.speechEngine.stop()
        await runtime.overlayWindowController.hide()
        await runtime.sessionController.stop()
    }

    private func startAudioPump(frames: AsyncStream<AudioFrame>) {
        audioTask = Task { [runtime] in
            for await frame in frames {
                do {
                    let converted = try runtime.audioFrameConverter.convert(frame, to: .speechMono16k)
                    await runtime.speechEngine.accept(converted)
                } catch {
                    await runtime.sessionStore.append(SessionEvent(
                        timestamp: .now,
                        kind: .engineError,
                        message: "Audio frame conversion failed: \(error.localizedDescription)"
                    ))
                }
            }
        }
    }

    private func startSpeechPump(settings: UserSettings) {
        speechTask = Task { [weak self, runtime] in
            for await chunk in runtime.speechEngine.events() {
                await self?.handleSpeechChunk(chunk, settings: settings)
            }
        }
    }

    private func handleSpeechChunk(_ chunk: SpeechChunk, settings: UserSettings) async {
        let inputEvent: TranscriptInputEvent = chunk.status == .final
            ? .speechFinal(chunk)
            : .speechPartial(chunk)
        let events = runtime.transcriptStabilizer.accept(inputEvent)

        for event in events {
            await handleTranscriptEvent(event, settings: settings)
        }
    }

    private func handleTranscriptEvent(_ event: TranscriptOutputEvent, settings: UserSettings) async {
        switch event {
        case let .segmentUpdated(segment):
            let entries = runtime.overlayPresenter.accept(.transcriptUpdated(segment))
            await runtime.overlayWindowController.render(entries: entries)
            await runtime.overlayWindowController.show()

        case let .segmentFinalized(segment):
            var entries = runtime.overlayPresenter.accept(.transcriptFinalized(segment))
            await runtime.overlayWindowController.render(entries: entries)
            await runtime.overlayWindowController.show()
            await runtime.sessionStore.append(segment: segment, translation: nil)

            if let cached = runtime.translationCache.value(
                sourceText: segment.sourceText,
                targetLanguage: settings.targetLanguage
            ) {
                entries = runtime.overlayPresenter.accept(.translationCompleted(cached, source: segment))
                await runtime.overlayWindowController.render(entries: entries)
                await runtime.sessionStore.append(segment: segment, translation: cached)
                return
            }

            do {
                let translation = try await runtime.translationEngine.translate(
                    segment,
                    target: settings.targetLanguage
                )
                runtime.translationCache.insert(translation, sourceText: segment.sourceText)
                entries = runtime.overlayPresenter.accept(.translationCompleted(translation, source: segment))
                await runtime.overlayWindowController.render(entries: entries)
                await runtime.sessionStore.append(segment: segment, translation: translation)
            } catch {
                await runtime.sessionStore.append(SessionEvent(
                    timestamp: .now,
                    kind: .engineError,
                    message: "Translation failed: \(error.localizedDescription)"
                ))
            }

        case let .segmentDropped(reason):
            await runtime.sessionStore.append(SessionEvent(
                timestamp: .now,
                kind: .engineError,
                message: "Transcript segment dropped: \(reason)"
            ))
        }
    }
}
