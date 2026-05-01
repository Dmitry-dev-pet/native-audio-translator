import Foundation

public actor VideoOCRTranslationPipeline {
    private var runtime: VideoOCRTranslationRuntime
    private var settings: UserSettings?
    private var videoTask: Task<Void, Never>?
    private var frameCount = 0
    private var lastRenderedPartialText = ""
    private var lastPartialRenderedAt: Date?
    private var liveTranslationTask: Task<Void, Never>?
    private var pendingLiveTranslationSegment: TranscriptSegment?
    private var lastLiveTranslationSource = ""
    private var lastLiveTranslationAt: Date?

    public init(runtime: VideoOCRTranslationRuntime) {
        self.runtime = runtime
    }

    public func prepare() async throws {
        settings = try await runtime.settingsStore.load()
        await runtime.sessionController.prepare()
    }

    public func start(source: VideoSourceDescriptor) async throws {
        let settings = try await runtime.settingsStore.load()
        guard settings.subtitleSourceKind == .videoOCR else {
            RuntimeLog.append("videoOCR.start.unsupportedMode mode=\(settings.subtitleSourceKind.rawValue)")
            throw NativeAudioTranslationPipelineError.unsupportedSubtitleSourceKind(settings.subtitleSourceKind)
        }

        self.settings = settings
        if videoTask != nil {
            RuntimeLog.append("videoOCR.start.replacingExistingSession")
            await stop()
        }

        frameCount = 0
        lastRenderedPartialText = ""
        lastPartialRenderedAt = nil
        pendingLiveTranslationSegment = nil
        lastLiveTranslationSource = ""
        lastLiveTranslationAt = nil
        liveTranslationTask?.cancel()
        liveTranslationTask = nil
        runtime.overlayPresenter = OverlayPresenter(config: runtime.overlayPresenter.config)
        RuntimeLog.append("videoOCR.start.begin source=\(source.id)")

        let frames = try await runtime.videoCapture.start(source: source)
        await runtime.sessionController.start()
        startVideoPump(frames: frames, settings: settings)
        RuntimeLog.append("videoOCR.start.done")
    }

    public func stop() async {
        videoTask?.cancel()
        liveTranslationTask?.cancel()
        videoTask = nil
        liveTranslationTask = nil
        pendingLiveTranslationSegment = nil
        await runtime.videoCapture.stop()
        await runtime.overlayWindowController.hide()
        await runtime.sessionController.stop()
        RuntimeLog.append("videoOCR.stop.done")
    }

    private func startVideoPump(frames: AsyncStream<VideoFrame>, settings: UserSettings) {
        videoTask = Task { [weak self] in
            RuntimeLog.append("videoOCR.videoPump.started")
            for await frame in frames {
                await self?.handleFrame(frame, settings: settings)
            }
            RuntimeLog.append("videoOCR.videoPump.finished")
        }
    }

    private func handleFrame(_ frame: VideoFrame, settings: UserSettings) async {
        frameCount += 1

        if frameCount <= 5 || frameCount % 30 == 0 {
            RuntimeLog.append(
                "videoOCR.frame count=\(frameCount) source=\(frame.sourceId) size=\(frame.width)x\(frame.height)"
            )
        }

        do {
            let chunks = try await runtime.ocrEngine.recognize(
                frame,
                language: settings.sourceLanguage,
                region: settings.videoOCRRegion
            )
            RuntimeLog.append("videoOCR.ocr.chunks count=\(chunks.count)")
            if chunks.isEmpty {
                RuntimeLog.append("videoOCR.ocr.empty frame=\(frameCount)")
            }

            for chunk in chunks {
                let segments = runtime.ocrStabilizer.accept(chunk)
                for segment in segments {
                    await handleSubtitleSegment(segment, settings: settings)
                }
            }
        } catch is CancellationError {
            RuntimeLog.append("videoOCR.ocr.cancelled")
        } catch {
            RuntimeLog.append("videoOCR.ocr.error \(error)")
            await runtime.sessionStore.append(SessionEvent(
                timestamp: .now,
                kind: .engineError,
                message: "OCR failed: \(error.localizedDescription)"
            ))
        }
    }

    private func handleSubtitleSegment(_ segment: SubtitleSegment, settings: UserSettings) async {
        let transcript = TranscriptSegment(subtitle: segment)

        switch segment.status {
        case .finalized:
            liveTranslationTask?.cancel()
            liveTranslationTask = nil
            pendingLiveTranslationSegment = nil
            let finalizedEntries = runtime.overlayPresenter.accept(.transcriptFinalized(transcript))
            await render(entries: finalizedEntries, reason: "videoOCR.finalized")
            LiveStatusLog.write(state: .finalized, source: transcript.sourceText)
            await runtime.sessionStore.append(segment: transcript, translation: nil)
            await translateSegment(transcript, settings: settings, kind: "video.final")

        default:
            guard shouldRenderPartial(segment) else {
                RuntimeLog.append("videoOCR.overlay.skipPartial chars=\(segment.sourceText.count)")
                return
            }

            let entries = runtime.overlayPresenter.accept(.transcriptUpdated(transcript))
            await render(entries: entries, reason: "videoOCR.partial")
            LiveStatusLog.write(state: .partial, source: transcript.sourceText)
            scheduleLiveTranslation(for: transcript, settings: settings)
        }
    }

    private func shouldRenderPartial(_ segment: SubtitleSegment) -> Bool {
        let normalizedText = TextNormalization.normalized(segment.sourceText)
        guard normalizedText.isEmpty == false else {
            return false
        }

        if segment.status == .stabilizing {
            lastRenderedPartialText = normalizedText
            lastPartialRenderedAt = Date()
            return true
        }

        guard normalizedText != lastRenderedPartialText else {
            return false
        }

        let now = Date()
        if let lastPartialRenderedAt,
           now.timeIntervalSince(lastPartialRenderedAt) < 0.75 {
            return false
        }

        lastRenderedPartialText = normalizedText
        lastPartialRenderedAt = now
        return true
    }

    private func scheduleLiveTranslation(for segment: TranscriptSegment, settings: UserSettings) {
        let source = TextNormalization.normalized(segment.sourceText)
        guard source.count >= 4 else {
            return
        }

        guard source != lastLiveTranslationSource else {
            return
        }

        if let lastLiveTranslationAt,
           Date().timeIntervalSince(lastLiveTranslationAt) < 2.0 {
            pendingLiveTranslationSegment = segment
            RuntimeLog.append("videoOCR.liveTranslation.defer chars=\(segment.sourceText.count)")
            return
        }

        pendingLiveTranslationSegment = segment

        guard liveTranslationTask == nil else {
            return
        }

        liveTranslationTask = Task { [weak self] in
            do {
                try await Task.sleep(nanoseconds: 450_000_000)
            } catch {
                return
            }

            await self?.flushLiveTranslation(settings: settings)
        }
    }

    private func flushLiveTranslation(settings: UserSettings) async {
        liveTranslationTask = nil

        guard let segment = pendingLiveTranslationSegment else {
            return
        }

        pendingLiveTranslationSegment = nil
        lastLiveTranslationSource = TextNormalization.normalized(segment.sourceText)
        lastLiveTranslationAt = Date()
        await translateSegment(segment, settings: settings, kind: "video.live")
    }

    private func translateSegment(_ segment: TranscriptSegment, settings: UserSettings, kind: String) async {
        if let cached = runtime.translationCache.value(
            sourceText: segment.sourceText,
            targetLanguage: settings.targetLanguage
        ) {
            RuntimeLog.append("videoOCR.translation.cache.hit kind=\(kind)")
            let entries = runtime.overlayPresenter.accept(.translationCompleted(cached, source: segment))
            await render(entries: entries, reason: "videoOCR.translation.cache")
            LiveStatusLog.write(state: .translated, source: segment.sourceText, translation: cached.translatedText)
            TranslationHistoryLog.upsert(
                sourceSegmentId: segment.id,
                sourceTimeBucket: segment.timeBucket,
                coveredTimeBuckets: segment.coveredTimeBuckets,
                source: segment.sourceText,
                translation: cached.translatedText,
                kind: "\(kind).cache"
            )
            await runtime.sessionStore.append(segment: segment, translation: cached)
            return
        }

        do {
            RuntimeLog.append("videoOCR.translation.begin kind=\(kind) chars=\(segment.sourceText.count)")
            let translation = try await runtime.translationEngine.translate(
                segment,
                target: settings.targetLanguage
            )
            RuntimeLog.append("videoOCR.translation.done kind=\(kind) chars=\(translation.translatedText.count)")
            runtime.translationCache.insert(translation, sourceText: segment.sourceText)
            let entries = runtime.overlayPresenter.accept(.translationCompleted(translation, source: segment))
            await render(entries: entries, reason: "videoOCR.translation")
            LiveStatusLog.write(state: .translated, source: segment.sourceText, translation: translation.translatedText)
            TranslationHistoryLog.upsert(
                sourceSegmentId: segment.id,
                sourceTimeBucket: segment.timeBucket,
                coveredTimeBuckets: segment.coveredTimeBuckets,
                source: segment.sourceText,
                translation: translation.translatedText,
                kind: kind
            )
            await runtime.sessionStore.append(segment: segment, translation: translation)
        } catch is CancellationError {
            RuntimeLog.append("videoOCR.translation.cancelled")
        } catch {
            RuntimeLog.append("videoOCR.translation.error \(error)")
            await runtime.sessionStore.append(SessionEvent(
                timestamp: .now,
                kind: .engineError,
                message: "Video OCR translation failed: \(error.localizedDescription)"
            ))
        }
    }

    private func render(entries: [OverlayEntry], reason: String) async {
        await runtime.overlayWindowController.render(entries: entries)
        await runtime.overlayWindowController.show()
        RuntimeLog.append("videoOCR.overlay.render reason=\(reason) entries=\(entries.count)")
    }
}

public struct VideoOCRTranslationRuntime: Sendable {
    public var sessionController: SessionController
    public var videoCapture: any VideoCapturing
    public var ocrEngine: any OCRRecognizing
    public var ocrStabilizer: OCRStabilizer
    public var translationEngine: any Translating
    public var translationCache: TranslationCache
    public var overlayPresenter: OverlayPresenter
    public var overlayWindowController: any OverlayWindowControlling
    public var settingsStore: InMemorySettingsStore
    public var sessionStore: InMemorySessionStore

    public init(
        sessionController: SessionController,
        videoCapture: any VideoCapturing,
        ocrEngine: any OCRRecognizing,
        ocrStabilizer: OCRStabilizer = OCRStabilizer(),
        translationEngine: any Translating,
        translationCache: TranslationCache = TranslationCache(),
        overlayPresenter: OverlayPresenter = OverlayPresenter(),
        overlayWindowController: any OverlayWindowControlling,
        settingsStore: InMemorySettingsStore,
        sessionStore: InMemorySessionStore
    ) {
        self.sessionController = sessionController
        self.videoCapture = videoCapture
        self.ocrEngine = ocrEngine
        self.ocrStabilizer = ocrStabilizer
        self.translationEngine = translationEngine
        self.translationCache = translationCache
        self.overlayPresenter = overlayPresenter
        self.overlayWindowController = overlayWindowController
        self.settingsStore = settingsStore
        self.sessionStore = sessionStore
    }
}
