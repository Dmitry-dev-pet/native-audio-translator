import Foundation

private struct PendingLiveTranslation: Sendable {
    var segment: TranscriptSegment
    var settings: UserSettings
    var normalizedSource: String
}

public actor NativeAudioTranslationPipeline {
    private var runtime: NativeAudioTranslatorRuntime
    private var settings: UserSettings?
    private var audioTask: Task<Void, Never>?
    private var speechTask: Task<Void, Never>?
    private var silenceTask: Task<Void, Never>?
    private var liveTranslationTask: Task<Void, Never>?
    private var overlayRenderTask: Task<Void, Never>?
    private var stableSubtitleRenderTask: Task<Void, Never>?
    private var pendingFinalTranslationTask: Task<Void, Never>?
    private var pendingOverlayEntries: [OverlayEntry]?
    private var pendingStableSubtitleEntries: [OverlayEntry]?
    private var pendingLiveTranslation: PendingLiveTranslation?
    private var pendingFinalizedSegment: TranscriptSegment?
    private var lastSubtitleBlockCandidate: TranscriptSegment?
    private var lastStableSubtitleRenderedAt: Date?
    private var audioFrameCount = 0
    private var speechChunkCount = 0
    private var speechRestartCount = 0
    private var lastLiveTranslationSource = ""
    private var lastLiveTranslationText = ""
    private var lastLiveTranslationSegmentId: UUID?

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
        if audioTask != nil || speechTask != nil {
            RuntimeLog.append("pipeline.start.replacingExistingSession")
            await stop()
        }

        audioFrameCount = 0
        speechChunkCount = 0
        speechRestartCount = 0
        lastLiveTranslationSource = ""
        lastLiveTranslationText = ""
        lastLiveTranslationSegmentId = nil
        lastStableSubtitleRenderedAt = nil
        pendingLiveTranslation = nil
        pendingFinalizedSegment = nil
        lastSubtitleBlockCandidate = nil
        pendingFinalTranslationTask?.cancel()
        pendingFinalTranslationTask = nil
        runtime.overlayPresenter = OverlayPresenter(config: runtime.overlayPresenter.config)
        TranslationHistoryLog.clear()
        RuntimeLog.append("pipeline.start.begin source=\(source.id)")

        let frames = try await runtime.audioCapture.start(source: source)
        RuntimeLog.append("pipeline.audio.start.done source=\(source.id)")

        try await runtime.speechEngine.start(
            language: settings.sourceLanguage,
            mode: settings.processingMode
        )
        RuntimeLog.append("pipeline.speech.start.done language=\(settings.sourceLanguage.rawValue)")

        await runtime.sessionController.start()
        startAudioPump(frames: frames)
        startSpeechPump(settings: settings)
        RuntimeLog.append("pipeline.start.done")
    }

    public func pause() async {
        pendingFinalTranslationTask?.cancel()
        pendingFinalTranslationTask = nil

        if let settings {
            await flushPendingFinalizedSegment(settings: settings)
        }

        audioTask?.cancel()
        speechTask?.cancel()
        silenceTask?.cancel()
        liveTranslationTask?.cancel()
        overlayRenderTask?.cancel()
        stableSubtitleRenderTask?.cancel()
        audioTask = nil
        speechTask = nil
        silenceTask = nil
        liveTranslationTask = nil
        overlayRenderTask = nil
        stableSubtitleRenderTask = nil
        pendingOverlayEntries = nil
        pendingStableSubtitleEntries = nil
        pendingLiveTranslation = nil
        pendingFinalizedSegment = nil
        lastSubtitleBlockCandidate = nil
        await runtime.audioCapture.stop()
        await runtime.speechEngine.stop()
        await runtime.sessionController.pause()
    }

    public func stop() async {
        pendingFinalTranslationTask?.cancel()
        pendingFinalTranslationTask = nil

        if let settings {
            await flushPendingFinalizedSegment(settings: settings)
        }

        audioTask?.cancel()
        speechTask?.cancel()
        silenceTask?.cancel()
        liveTranslationTask?.cancel()
        overlayRenderTask?.cancel()
        stableSubtitleRenderTask?.cancel()
        audioTask = nil
        speechTask = nil
        silenceTask = nil
        liveTranslationTask = nil
        overlayRenderTask = nil
        stableSubtitleRenderTask = nil
        pendingOverlayEntries = nil
        pendingStableSubtitleEntries = nil
        pendingLiveTranslation = nil
        pendingFinalizedSegment = nil
        lastSubtitleBlockCandidate = nil
        await runtime.audioCapture.stop()
        await runtime.speechEngine.stop()
        await runtime.overlayWindowController.hide()
        await runtime.sessionController.stop()
        LiveStatusLog.clear()
        RuntimeLog.append("pipeline.stop.done")
    }

    private func startAudioPump(frames: AsyncStream<AudioFrame>) {
        audioTask = Task { [weak self, runtime] in
            RuntimeLog.append("pipeline.audioPump.started")
            for await frame in frames {
                await self?.recordAudioFrame(frame)
                do {
                    let converted = try runtime.audioFrameConverter.convert(frame, to: .speechMono16k)
                    await runtime.speechEngine.accept(converted)
                } catch {
                    RuntimeLog.append("pipeline.audioFrame.convert.error \(error)")
                    await runtime.sessionStore.append(SessionEvent(
                        timestamp: .now,
                        kind: .engineError,
                        message: "Audio frame conversion failed: \(error.localizedDescription)"
                    ))
                }
            }
            RuntimeLog.append("pipeline.audioPump.finished")
        }
    }

    private func startSpeechPump(settings: UserSettings) {
        speechTask = Task { [weak self, runtime] in
            RuntimeLog.append("pipeline.speechPump.started")
            for await chunk in runtime.speechEngine.events() {
                await self?.handleSpeechChunk(chunk, settings: settings)
            }
            await self?.handleSpeechPumpFinished(settings: settings)
        }
    }

    private func handleSpeechPumpFinished(settings: UserSettings) async {
        let end = await runtime.speechEngine.lastSessionEnd()
        RuntimeLog.append("pipeline.speechPump.finished end=\(String(describing: end))")

        guard audioTask != nil else {
            return
        }

        guard end?.isRecoverable == true else {
            return
        }

        speechRestartCount += 1
        RuntimeLog.append("pipeline.speech.restart.begin reason=\(String(describing: end)) count=\(speechRestartCount)")
        await runtime.speechEngine.stop()

        do {
            try await runtime.speechEngine.start(
                language: settings.sourceLanguage,
                mode: settings.processingMode
            )
            RuntimeLog.append("pipeline.speech.restart.done count=\(speechRestartCount)")
            startSpeechPump(settings: settings)
        } catch {
            RuntimeLog.append("pipeline.speech.restart.error \(error)")
            await runtime.sessionStore.append(SessionEvent(
                timestamp: .now,
                kind: .engineError,
                message: "Speech restart failed: \(error.localizedDescription)"
            ))
        }
    }

    private func handleSpeechChunk(_ chunk: SpeechChunk, settings: UserSettings) async {
        speechChunkCount += 1
        RuntimeLog.append("pipeline.speechChunk count=\(speechChunkCount) status=\(chunk.status) textChars=\(chunk.text.count)")
        let inputEvent: TranscriptInputEvent = chunk.status == .final
            ? .speechFinal(chunk)
            : .speechPartial(chunk)
        let events = runtime.transcriptStabilizer.accept(inputEvent)
        RuntimeLog.append("pipeline.transcript.events count=\(events.count)")

        for event in events {
            await handleTranscriptEvent(event, settings: settings)
        }

        scheduleSilenceFinalization(settings: settings)
    }

    private func scheduleSilenceFinalization(settings: UserSettings) {
        silenceTask?.cancel()

        let holdMs = runtime.transcriptStabilizer.config.finalizationHoldMs
        let durationMs = settings.pauseThresholdMs + holdMs
        silenceTask = Task { [weak self] in
            do {
                try await Task.sleep(nanoseconds: UInt64(durationMs) * 1_000_000)
            } catch {
                return
            }

            await self?.handleSpeechSilence(durationMs: durationMs, settings: settings)
        }
    }

    private func handleSpeechSilence(durationMs: Int, settings: UserSettings) async {
        guard audioTask != nil, speechTask != nil else {
            return
        }

        RuntimeLog.append("pipeline.silence.window durationMs=\(durationMs)")
        let events = runtime.transcriptStabilizer.accept(.audioSilenceWindow(durationMs: durationMs, timestamp: .now))

        for event in events {
            await handleTranscriptEvent(event, settings: settings)
        }
    }

    private func handleTranscriptEvent(_ event: TranscriptOutputEvent, settings: UserSettings) async {
        switch event {
        case let .segmentUpdated(segment):
            RuntimeLog.append("pipeline.segment.updated chars=\(segment.sourceText.count) status=\(segment.status)")
            let entries = runtime.overlayPresenter.accept(.transcriptUpdated(segment))
            if lastLiveTranslationText.isEmpty == false {
                LiveStatusLog.write(state: .translated, source: segment.sourceText, translation: lastLiveTranslationText)
            } else {
                LiveStatusLog.write(state: .partial, source: segment.sourceText)
            }
            if lastLiveTranslationText.isEmpty {
                scheduleOverlayRender(entries: entries)
            } else {
                scheduleOverlayRender(entries: entries)
                RuntimeLog.append("pipeline.overlay.renderPartialWhileTranslationPending entries=\(entries.count)")
            }
            scheduleLiveTranslation(for: segment, settings: settings)

        case let .segmentFinalized(segment):
            RuntimeLog.append("pipeline.segment.finalized chars=\(segment.sourceText.count)")
            liveTranslationTask?.cancel()
            liveTranslationTask = nil
            pendingLiveTranslation = nil
            let entries = runtime.overlayPresenter.accept(.transcriptFinalized(segment))
            LiveStatusLog.write(state: .finalized, source: segment.sourceText)
            if lastLiveTranslationText.isEmpty {
                await renderOverlay(entries: entries, reason: "finalized")
            } else {
                RuntimeLog.append("pipeline.overlay.deferFinalizedUntilTranslation entries=\(entries.count)")
            }
            await runtime.sessionStore.append(segment: segment, translation: nil)
            await handleFinalizedSegmentForTranslation(segment, settings: settings)

        case let .segmentDropped(reason):
            RuntimeLog.append("pipeline.segment.dropped reason=\(reason)")
            await runtime.sessionStore.append(SessionEvent(
                timestamp: .now,
                kind: .engineError,
                message: "Transcript segment dropped: \(reason)"
            ))
        }
    }

    private func handleFinalizedSegmentForTranslation(_ segment: TranscriptSegment, settings: UserSettings) async {
        pendingFinalTranslationTask?.cancel()
        pendingFinalTranslationTask = nil

        guard let pending = pendingFinalizedSegment else {
            if let candidate = lastSubtitleBlockCandidate,
               let block = subtitleBlock(first: candidate, second: segment) {
                lastSubtitleBlockCandidate = nil
                let bucketList = block.coveredTimeBuckets.map(String.init).joined(separator: ",")
                RuntimeLog.append(
                    "pipeline.subtitleBlock.mergedLate buckets=\(bucketList) chars=\(block.sourceText.count)"
                )
                await translateFinalizedSegment(block, settings: settings, kind: "final.block")
                return
            }

            lastSubtitleBlockCandidate = nil
            pendingFinalizedSegment = segment
            schedulePendingFinalTranslation(settings: settings)
            return
        }

        pendingFinalizedSegment = nil

        if let block = subtitleBlock(first: pending, second: segment) {
            let bucketList = block.coveredTimeBuckets.map(String.init).joined(separator: ",")
            RuntimeLog.append(
                "pipeline.subtitleBlock.merged buckets=\(bucketList) chars=\(block.sourceText.count)"
            )
            lastSubtitleBlockCandidate = nil
            await translateFinalizedSegment(block, settings: settings, kind: "final.block")
            return
        }

        await translateFinalizedSegment(pending, settings: settings, kind: "final")
        pendingFinalizedSegment = segment
        schedulePendingFinalTranslation(settings: settings)
    }

    private func schedulePendingFinalTranslation(settings: UserSettings) {
        guard pendingFinalTranslationTask == nil else {
            return
        }

        pendingFinalTranslationTask = Task { [weak self] in
            do {
                try await Task.sleep(nanoseconds: 1_200_000_000)
            } catch {
                return
            }

            await self?.flushPendingFinalizedSegment(settings: settings)
        }
    }

    private func flushPendingFinalizedSegment(settings: UserSettings) async {
        pendingFinalTranslationTask = nil

        guard let segment = pendingFinalizedSegment else {
            return
        }

        pendingFinalizedSegment = nil
        await translateFinalizedSegment(segment, settings: settings, kind: "final")
    }

    private func translateFinalizedSegment(
        _ segment: TranscriptSegment,
        settings: UserSettings,
        kind: String
    ) async {
        if let cached = runtime.translationCache.value(
            sourceText: segment.sourceText,
            targetLanguage: settings.targetLanguage
        ) {
            RuntimeLog.append("pipeline.translation.cache.hit kind=\(kind)")
            let entries = runtime.overlayPresenter.accept(.translationCompleted(cached, source: segment))
            lastLiveTranslationSegmentId = segment.id
            lastLiveTranslationText = cached.translatedText
            LiveStatusLog.write(state: .translated, source: segment.sourceText, translation: cached.translatedText)
            TranslationHistoryLog.upsert(
                sourceSegmentId: segment.id,
                sourceTimeBucket: segment.timeBucket,
                coveredTimeBuckets: coverage(for: segment),
                source: segment.sourceText,
                translation: cached.translatedText,
                kind: "\(kind).cache"
            )
            await renderStableSubtitle(entries: entries, reason: "translation.cache")
            await runtime.sessionStore.append(segment: segment, translation: cached)
            rememberSubtitleBlockCandidate(segment, kind: kind)
            return
        }

        do {
            RuntimeLog.append("pipeline.translation.begin kind=\(kind) chars=\(segment.sourceText.count)")
            let translation = try await runtime.translationEngine.translate(
                segment,
                target: settings.targetLanguage
            )
            RuntimeLog.append("pipeline.translation.done chars=\(translation.translatedText.count)")
            runtime.translationCache.insert(translation, sourceText: segment.sourceText)
            let entries = runtime.overlayPresenter.accept(.translationCompleted(translation, source: segment))
            lastLiveTranslationSegmentId = segment.id
            lastLiveTranslationText = translation.translatedText
            LiveStatusLog.write(state: .translated, source: segment.sourceText, translation: translation.translatedText)
            TranslationHistoryLog.upsert(
                sourceSegmentId: segment.id,
                sourceTimeBucket: segment.timeBucket,
                coveredTimeBuckets: coverage(for: segment),
                source: segment.sourceText,
                translation: translation.translatedText,
                kind: kind
            )
            await renderStableSubtitle(entries: entries, reason: "translation")
            await runtime.sessionStore.append(segment: segment, translation: translation)
            rememberSubtitleBlockCandidate(segment, kind: kind)
        } catch is CancellationError {
            RuntimeLog.append("pipeline.translation.cancelled")
            rememberSubtitleBlockCandidate(nil, kind: kind)
        } catch {
            if Task.isCancelled {
                RuntimeLog.append("pipeline.translation.cancelled")
                rememberSubtitleBlockCandidate(nil, kind: kind)
                return
            }

            RuntimeLog.append("pipeline.translation.error \(error)")
            LiveStatusLog.write(state: .warning, source: "Translation failed: \(error.localizedDescription)")
            await runtime.sessionStore.append(SessionEvent(
                timestamp: .now,
                kind: .engineError,
                message: "Translation failed: \(error.localizedDescription)"
            ))
            rememberSubtitleBlockCandidate(nil, kind: kind)
        }
    }

    private func rememberSubtitleBlockCandidate(_ segment: TranscriptSegment?, kind: String) {
        guard kind == "final" || kind == "final.cache" else {
            lastSubtitleBlockCandidate = nil
            return
        }

        guard let segment,
              coverage(for: segment).count == 1,
              segment.sourceText.count <= 160,
              wordCount(in: segment.sourceText) <= 26
        else {
            lastSubtitleBlockCandidate = nil
            return
        }

        lastSubtitleBlockCandidate = segment
    }

    private func subtitleBlock(first: TranscriptSegment, second: TranscriptSegment) -> TranscriptSegment? {
        let firstBuckets = coverage(for: first)
        let secondBuckets = coverage(for: second)

        guard let firstLastBucket = firstBuckets.last,
              let secondFirstBucket = secondBuckets.first,
              secondFirstBucket == firstLastBucket + 1
        else {
            return nil
        }

        let secondText = trimBlockOverlap(second.sourceText, previous: first.sourceText)
        let combinedText = [first.sourceText, secondText]
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { $0.isEmpty == false }
            .joined(separator: " ")

        guard combinedText.isEmpty == false,
              combinedText.count <= 220,
              wordCount(in: combinedText) <= 36
        else {
            return nil
        }

        var block = first
        block.sourceText = combinedText
        block.finalizedAt = second.finalizedAt ?? first.finalizedAt
        block.status = .finalized
        block.coveredTimeBuckets = Array(Set(firstBuckets + secondBuckets)).sorted()
        return block
    }

    private func coverage(for segment: TranscriptSegment) -> [Int] {
        if segment.coveredTimeBuckets.isEmpty == false {
            return segment.coveredTimeBuckets
        }

        return segment.timeBucket.map { [$0] } ?? []
    }

    private func trimBlockOverlap(_ text: String, previous: String) -> String {
        let words = text.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        let previousWords = previous.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        let normalizedPrevious = previousWords.map(normalized)
        let maxOverlap = min(words.count, previousWords.count, 12)

        guard maxOverlap > 0 else {
            return text
        }

        for overlapSize in stride(from: maxOverlap, through: 2, by: -1) {
            let currentHead = words.prefix(overlapSize).map(normalized)
            let previousTail = Array(normalizedPrevious.suffix(overlapSize))

            if currentHead == previousTail {
                return words.dropFirst(overlapSize).joined(separator: " ")
            }
        }

        return text
    }

    private func wordCount(in text: String) -> Int {
        text.split(whereSeparator: { $0.isWhitespace }).count
    }

    private func scheduleOverlayRender(entries: [OverlayEntry]) {
        pendingOverlayEntries = entries

        guard overlayRenderTask == nil else {
            return
        }

        overlayRenderTask = Task { [weak self] in
            do {
                try await Task.sleep(nanoseconds: 300_000_000)
            } catch {
                return
            }

            await self?.flushPendingOverlayRender()
        }
    }

    private func flushPendingOverlayRender() async {
        overlayRenderTask = nil

        guard let entries = pendingOverlayEntries else {
            return
        }

        pendingOverlayEntries = nil
        await renderOverlay(entries: entries, reason: "partial.coalesced")
    }

    private func renderOverlay(entries: [OverlayEntry], reason: String) async {
        overlayRenderTask?.cancel()
        overlayRenderTask = nil
        pendingOverlayEntries = nil
        await runtime.overlayWindowController.render(entries: entries)
        await runtime.overlayWindowController.show()
        RuntimeLog.append("pipeline.overlay.render reason=\(reason) entries=\(entries.count)")
    }

    private func renderStableSubtitle(entries: [OverlayEntry], reason: String) async {
        let now = Date()
        let minimumDisplaySeconds: TimeInterval = 1.2

        if let lastStableSubtitleRenderedAt {
            let elapsed = now.timeIntervalSince(lastStableSubtitleRenderedAt)
            if elapsed < minimumDisplaySeconds {
                pendingStableSubtitleEntries = entries

                if stableSubtitleRenderTask == nil {
                    let delay = UInt64((minimumDisplaySeconds - elapsed) * 1_000_000_000)
                    stableSubtitleRenderTask = Task { [weak self] in
                        do {
                            try await Task.sleep(nanoseconds: delay)
                        } catch {
                            return
                        }

                        await self?.flushPendingStableSubtitleRender()
                    }
                }

                RuntimeLog.append("pipeline.overlay.throttleStable reason=\(reason)")
                return
            }
        }

        stableSubtitleRenderTask?.cancel()
        stableSubtitleRenderTask = nil
        pendingStableSubtitleEntries = nil
        lastStableSubtitleRenderedAt = now
        await renderOverlay(entries: entries, reason: reason)
    }

    private func flushPendingStableSubtitleRender() async {
        stableSubtitleRenderTask = nil

        guard let entries = pendingStableSubtitleEntries else {
            return
        }

        pendingStableSubtitleEntries = nil
        lastStableSubtitleRenderedAt = Date()
        await renderOverlay(entries: entries, reason: "translation.throttled")
    }

    private func scheduleLiveTranslation(for segment: TranscriptSegment, settings: UserSettings) {
        let liveSegment = liveTranslationSegment(from: segment)
        let normalizedSource = normalized(liveSegment.sourceText)
        guard normalizedSource.count >= 24 else {
            return
        }

        guard normalizedSource != lastLiveTranslationSource else {
            return
        }

        if abs(normalizedSource.count - lastLiveTranslationSource.count) < 18,
           normalizedSource.hasPrefix(lastLiveTranslationSource),
           liveSegment.sourceText.last?.isPunctuation != true {
            return
        }

        pendingLiveTranslation = PendingLiveTranslation(
            segment: liveSegment,
            settings: settings,
            normalizedSource: normalizedSource
        )

        guard liveTranslationTask == nil else {
            return
        }

        liveTranslationTask = Task { [weak self] in
            do {
                try await Task.sleep(nanoseconds: 850_000_000)
            } catch {
                return
            }

            await self?.flushPendingLiveTranslation()
        }
    }

    private func flushPendingLiveTranslation() async {
        liveTranslationTask = nil

        guard let request = pendingLiveTranslation else {
            return
        }

        pendingLiveTranslation = nil
        await translateLive(
            segment: request.segment,
            settings: request.settings,
            normalizedSource: request.normalizedSource
        )
    }

    private func translateLive(
        segment: TranscriptSegment,
        settings: UserSettings,
        normalizedSource: String
    ) async {
        guard audioTask != nil, speechTask != nil else {
            return
        }

        guard normalizedSource != lastLiveTranslationSource else {
            return
        }

        lastLiveTranslationSource = normalizedSource

        if let cached = runtime.translationCache.value(
            sourceText: segment.sourceText,
            targetLanguage: settings.targetLanguage
        ) {
            RuntimeLog.append("pipeline.liveTranslation.cache.hit chars=\(cached.translatedText.count)")
            let entries = runtime.overlayPresenter.accept(.translationCompleted(cached, source: segment))
            lastLiveTranslationSegmentId = segment.id
            lastLiveTranslationText = cached.translatedText
            LiveStatusLog.write(state: .translated, source: segment.sourceText, translation: cached.translatedText)
            TranslationHistoryLog.upsert(
                sourceSegmentId: segment.id,
                sourceTimeBucket: segment.timeBucket,
                coveredTimeBuckets: coverage(for: segment),
                source: segment.sourceText,
                translation: cached.translatedText,
                kind: "live.cache"
            )
            await renderStableSubtitle(entries: entries, reason: "liveTranslation.cache")
            return
        }

        do {
            RuntimeLog.append("pipeline.liveTranslation.begin chars=\(segment.sourceText.count)")
            let translation = try await runtime.translationEngine.translate(
                segment,
                target: settings.targetLanguage
            )
            RuntimeLog.append("pipeline.liveTranslation.done chars=\(translation.translatedText.count)")
            runtime.translationCache.insert(translation, sourceText: segment.sourceText)
            let entries = runtime.overlayPresenter.accept(.translationCompleted(translation, source: segment))
            lastLiveTranslationSegmentId = segment.id
            lastLiveTranslationText = translation.translatedText
            LiveStatusLog.write(state: .translated, source: segment.sourceText, translation: translation.translatedText)
            TranslationHistoryLog.upsert(
                sourceSegmentId: segment.id,
                sourceTimeBucket: segment.timeBucket,
                coveredTimeBuckets: coverage(for: segment),
                source: segment.sourceText,
                translation: translation.translatedText,
                kind: "live"
            )
            await renderStableSubtitle(entries: entries, reason: "liveTranslation")
        } catch is CancellationError {
            RuntimeLog.append("pipeline.liveTranslation.cancelled")
        } catch {
            if Task.isCancelled {
                RuntimeLog.append("pipeline.liveTranslation.cancelled")
                return
            }

            RuntimeLog.append("pipeline.liveTranslation.error \(error)")
        }
    }

    private func recordAudioFrame(_ frame: AudioFrame) {
        audioFrameCount += 1

        if audioFrameCount <= 5 || audioFrameCount % 50 == 0 {
            RuntimeLog.append(
                "pipeline.audioFrame count=\(audioFrameCount) samples=\(frame.samples.count) sampleRate=\(frame.sampleRate) channels=\(frame.channelCount)"
            )
        }
    }

    private func normalized(_ text: String) -> String {
        text
            .lowercased()
            .split(whereSeparator: { $0.isWhitespace })
            .joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func liveTranslationSegment(from segment: TranscriptSegment) -> TranscriptSegment {
        let maxCharacters = 220
        let source = segment.sourceText.trimmingCharacters(in: .whitespacesAndNewlines)

        guard source.count > maxCharacters else {
            return segment
        }

        let words = source.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        var selected: [String] = []
        var selectedLength = 0

        for word in words.reversed() {
            let nextLength = selectedLength + word.count + (selected.isEmpty ? 0 : 1)
            if nextLength > maxCharacters, selected.isEmpty == false {
                break
            }

            selected.append(word)
            selectedLength = nextLength
        }

        let text = selected.reversed().joined(separator: " ")
        guard text.isEmpty == false else {
            return segment
        }

        var liveSegment = segment
        liveSegment.sourceText = text
        return liveSegment
    }
}
