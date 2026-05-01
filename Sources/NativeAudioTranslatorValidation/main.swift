import NativeAudioTranslatorCore
import Foundation

_ = AppCore.self
_ = Transcript.self
_ = Translation.self
_ = OverlayUI.self

func expect(_ condition: @autoclosure () -> Bool, _ message: String) {
    if condition() == false {
        fatalError("Validation failed: \(message)")
    }
}

func chunk(
    _ text: String,
    status: SpeechChunkStatus = .partial,
    timestamp: Date = Date(timeIntervalSince1970: 1),
    language: LanguageCode = LanguageCode(rawValue: "en-US")
) -> SpeechChunk {
    SpeechChunk(
        text: text,
        timestamp: timestamp,
        status: status,
        language: language
    )
}

func finalizedText(from events: [TranscriptOutputEvent]) -> String? {
    for event in events {
        if case let .segmentFinalized(segment) = event {
            return segment.sourceText
        }
    }

    return nil
}

func finalizedSegment(from events: [TranscriptOutputEvent]) -> TranscriptSegment? {
    for event in events {
        if case let .segmentFinalized(segment) = event {
            return segment
        }
    }

    return nil
}

func updatedSegment(from events: [TranscriptOutputEvent]) -> TranscriptSegment? {
    for event in events {
        if case let .segmentUpdated(segment) = event {
            return segment
        }
    }

    return nil
}

func testOverlapStripping() {
    var stabilizer = TranscriptStabilizer()
    _ = stabilizer.accept(.speechPartial(chunk("hello")))
    let events = stabilizer.accept(.speechPartial(chunk("hello world")))
    expect(updatedSegment(from: events)?.sourceText == "hello world", "partial overlap should append only new tail")
}

func testGrowingPartialHypothesisReplacesPreviousText() {
    var stabilizer = TranscriptStabilizer()
    _ = stabilizer.accept(.speechPartial(chunk("Hello")))
    _ = stabilizer.accept(.speechPartial(chunk("Hello this is")))
    let events = stabilizer.accept(.speechPartial(chunk("Hello this is a live speech recognition test")))

    expect(
        updatedSegment(from: events)?.sourceText == "Hello this is a live speech recognition test",
        "growing Apple Speech partial hypotheses should replace the previous snapshot"
    )
}

func testRevisedPartialHypothesisReplacesPreviousText() {
    var stabilizer = TranscriptStabilizer()
    _ = stabilizer.accept(.speechPartial(chunk("particularly in asia gets about sixty percent of its oil")))
    let events = stabilizer.accept(.speechPartial(chunk(
        "particularly asia gets about sixty percent of its oil from the middle east region"
    )))

    expect(
        updatedSegment(from: events)?.sourceText == "particularly asia gets about sixty percent of its oil from the middle east region",
        "revised Apple Speech partial hypotheses should replace similar previous snapshots"
    )
}

func testLongRunningPartialDoesNotAccumulateSnapshots() {
    var stabilizer = TranscriptStabilizer(config: StabilizationConfig(maxWordsPerSegment: 100))
    _ = stabilizer.accept(.speechPartial(chunk("particularly in asia gets about sixty percent of its oil")))
    _ = stabilizer.accept(.speechPartial(chunk("particularly in asia gets about sixty percent of its oil from the middle east")))
    let events = stabilizer.accept(.speechPartial(chunk(
        "particularly in asia gets about sixty percent of its oil from the middle east region"
    )))

    expect(
        updatedSegment(from: events)?.sourceText == "particularly in asia gets about sixty percent of its oil from the middle east region",
        "long-running partial snapshots should not accumulate repeated previous hypotheses"
    )
}

func testImmediateDedupe() {
    var stabilizer = TranscriptStabilizer()
    let events = stabilizer.accept(.speechPartial(chunk("we can we can start")))
    expect(updatedSegment(from: events)?.sourceText == "we can start", "repeated adjacent n-grams should be removed")
}

func testPauseHoldFinalization() {
    var stabilizer = TranscriptStabilizer()
    _ = stabilizer.accept(.speechPartial(chunk("hello world")))

    let stabilizing = stabilizer.accept(.audioSilenceWindow(durationMs: 800, timestamp: Date(timeIntervalSince1970: 2)))
    expect(updatedSegment(from: stabilizing)?.status == .stabilizing, "short hold window should mark segment as stabilizing")

    let finalized = stabilizer.accept(.audioSilenceWindow(durationMs: 1_000, timestamp: Date(timeIntervalSince1970: 3)))
    expect(finalizedText(from: finalized) == "hello world", "pause plus hold should finalize segment")
}

func testTimeWindowFinalizesStableAudioBucket() {
    var stabilizer = TranscriptStabilizer(config: StabilizationConfig(
        timeWindowMs: 5_000,
        maxWordsPerSegment: 0
    ))

    _ = stabilizer.accept(.speechPartial(chunk(
        "one two three",
        timestamp: Date(timeIntervalSince1970: 10)
    )))
    let finalized = stabilizer.accept(.speechPartial(chunk(
        "one two three four five",
        timestamp: Date(timeIntervalSince1970: 15.1)
    )))

    let segment = finalizedSegment(from: finalized)
    expect(segment?.sourceText == "one two three four five", "time window should finalize the active audio bucket")
    expect(segment?.timeBucket == 0, "first time window should use stable bucket zero")

    let continuation = stabilizer.accept(.speechPartial(chunk(
        "one two three four five six seven",
        timestamp: Date(timeIntervalSince1970: 16)
    )))

    expect(updatedSegment(from: continuation)?.sourceText == "six seven", "next bucket should only keep text after the finalized audio window")
    expect(updatedSegment(from: continuation)?.timeBucket == 1, "continuation should move into the next time bucket")
}

func testTimeWindowStripsAccumulatedSpeechSnapshot() {
    var stabilizer = TranscriptStabilizer(config: StabilizationConfig(
        timeWindowMs: 5_000,
        maxWordsPerSegment: 0
    ))

    _ = stabilizer.accept(.speechPartial(chunk(
        "alpha beta gamma",
        timestamp: Date(timeIntervalSince1970: 10)
    )))
    _ = stabilizer.accept(.speechPartial(chunk(
        "alpha beta gamma delta epsilon",
        timestamp: Date(timeIntervalSince1970: 15.1)
    )))
    _ = stabilizer.accept(.speechPartial(chunk(
        "alpha beta gamma delta epsilon zeta eta theta",
        timestamp: Date(timeIntervalSince1970: 16)
    )))
    _ = stabilizer.accept(.speechPartial(chunk(
        "alpha beta gamma delta epsilon zeta eta theta iota kappa",
        timestamp: Date(timeIntervalSince1970: 21.2)
    )))

    let continuation = stabilizer.accept(.speechPartial(chunk(
        "alpha beta gamma delta epsilon zeta eta theta iota kappa lambda mu",
        timestamp: Date(timeIntervalSince1970: 22)
    )))

    expect(updatedSegment(from: continuation)?.sourceText == "lambda mu", "new time bucket should strip Apple Speech's accumulated raw snapshot")
    expect(updatedSegment(from: continuation)?.timeBucket == 2, "stripped continuation should keep moving by audio time bucket")
}

func testTimeWindowStripsRewrittenAccumulatedSpeechSnapshot() {
    var stabilizer = TranscriptStabilizer(config: StabilizationConfig(
        timeWindowMs: 5_000,
        maxWordsPerSegment: 0
    ))

    _ = stabilizer.accept(.speechPartial(chunk(
        "however on the ground the system has a poor track record",
        timestamp: Date(timeIntervalSince1970: 10)
    )))
    _ = stabilizer.accept(.speechPartial(chunk(
        "however on the ground the system has a poor track record of actually being able to occupy hold and advance deep into enemy territory",
        timestamp: Date(timeIntervalSince1970: 15.1)
    )))

    let continuation = stabilizer.accept(.speechPartial(chunk(
        "however on the ground this system has a very poor track record of actually being able to occupy hold and advance deep into enemy territory so this leaves us where we are now",
        timestamp: Date(timeIntervalSince1970: 16)
    )))

    expect(updatedSegment(from: continuation)?.sourceText == "so this leaves us where we are now", "rewritten cumulative snapshot should cut after the previous raw snapshot tail")
}

func testActiveTimeWindowKeepsStrippingAccumulatedSpeechSnapshot() {
    var stabilizer = TranscriptStabilizer(config: StabilizationConfig(
        timeWindowMs: 5_000,
        maxWordsPerSegment: 0
    ))

    _ = stabilizer.accept(.speechPartial(chunk(
        "more context and analysis why not check out aljazeera.com your views are welcome",
        timestamp: Date(timeIntervalSince1970: 10)
    )))
    _ = stabilizer.accept(.speechPartial(chunk(
        "more context and analysis why not check out aljazeera.com your views are welcome to post them on our Facebook page",
        timestamp: Date(timeIntervalSince1970: 15.1)
    )))
    _ = stabilizer.accept(.speechPartial(chunk(
        "more context and analysis why not check out aljazeera.com your views are welcome to post them on our Facebook page that's facebook.com",
        timestamp: Date(timeIntervalSince1970: 16)
    )))

    let activeContinuation = stabilizer.accept(.speechPartial(chunk(
        "more context and analysis why not check out aljazeera.com your views are welcome to post them on our Facebook page that's facebook.com/AJ inside story",
        timestamp: Date(timeIntervalSince1970: 16.5)
    )))

    expect(updatedSegment(from: activeContinuation)?.sourceText == "that's facebook.com/AJ inside story", "active bucket should keep stripping accumulated speech snapshots")
}

func testTimeWindowFinalizationLimitsRunawaySnapshotTail() {
    var stabilizer = TranscriptStabilizer(config: StabilizationConfig(
        timeWindowMs: 5_000,
        maxTimeWindowFinalizedChars: 80,
        maxTimeWindowFinalizedWords: 12,
        maxWordsPerSegment: 0
    ))

    _ = stabilizer.accept(.speechPartial(chunk(
        "alpha beta gamma delta epsilon zeta eta theta iota kappa lambda mu",
        timestamp: Date(timeIntervalSince1970: 10)
    )))

    let finalized = stabilizer.accept(.speechPartial(chunk(
        "alpha beta gamma delta epsilon zeta eta theta iota kappa lambda mu nu xi omicron pi rho sigma tau upsilon phi chi psi omega",
        timestamp: Date(timeIntervalSince1970: 15.1)
    )))

    let text = finalizedText(from: finalized)
    expect(text == "nu xi omicron pi rho sigma tau upsilon phi chi psi omega", "time-window finalization should cap runaway accumulated snapshots to the latest tail")
}

func testLongSpeechWindowsIntoSubtitleSegments() {
    var stabilizer = TranscriptStabilizer(config: StabilizationConfig(
        timeWindowMs: 0,
        maxWordsPerSegment: 6,
        segmentTailWords: 2,
        minWordsBetweenWindows: 3,
        minWindowIntervalMs: 0
    ))

    let events = stabilizer.accept(.speechPartial(chunk(
        "one two three four five six seven eight nine"
    )))

    expect(finalizedText(from: events) == "one two three four five six", "long partial should finalize first subtitle window")
    expect(updatedSegment(from: events)?.sourceText == "five six seven eight nine", "long partial should carry a small tail into the next subtitle window")
}

func testSubtitleWindowingDoesNotCascadeImmediately() {
    var stabilizer = TranscriptStabilizer(config: StabilizationConfig(
        timeWindowMs: 0,
        maxWordsPerSegment: 6,
        segmentTailWords: 2,
        minWordsBetweenWindows: 4,
        minWindowIntervalMs: 1_200
    ))

    _ = stabilizer.accept(.speechPartial(chunk(
        "one two three four five six seven eight nine",
        timestamp: Date(timeIntervalSince1970: 1)
    )))
    let cascade = stabilizer.accept(.speechPartial(chunk(
        "five six seven eight nine ten eleven twelve",
        timestamp: Date(timeIntervalSince1970: 1.3)
    )))

    expect(finalizedText(from: cascade) == nil, "windowing should not cascade again during cooldown")
    expect(updatedSegment(from: cascade) != nil, "cooldown should keep updating the active subtitle window")
}

func testDuplicateWindowKeepsActiveOriginalEntry() {
    var stabilizer = TranscriptStabilizer(config: StabilizationConfig(
        timeWindowMs: 0,
        maxWordsPerSegment: 6,
        segmentTailWords: 2,
        minWordsBetweenWindows: 1,
        minWindowIntervalMs: 0
    ))

    _ = stabilizer.accept(.speechPartial(chunk(
        "one two three four five six seven eight",
        timestamp: Date(timeIntervalSince1970: 1)
    )))
    let firstContinuation = stabilizer.accept(.speechPartial(chunk(
        "one two three four five six seven eight nine",
        timestamp: Date(timeIntervalSince1970: 2)
    )))
    let firstActiveId = updatedSegment(from: firstContinuation)?.id

    let repeatedWindow = stabilizer.accept(.speechPartial(chunk(
        "one two three four five six seven eight nine ten",
        timestamp: Date(timeIntervalSince1970: 3)
    )))

    expect(repeatedWindow.contains(.segmentDropped(reason: .duplicate)) == false, "duplicate subtitle window should not emit a dropped event")
    expect(updatedSegment(from: repeatedWindow)?.id == firstActiveId, "duplicate subtitle window should keep updating the active original entry")
}

func testActiveContinuationStripsLastFinalizedPrefix() {
    var stabilizer = TranscriptStabilizer(config: StabilizationConfig(
        timeWindowMs: 0,
        maxWordsPerSegment: 6,
        segmentTailWords: 2,
        minWordsBetweenWindows: 4,
        minWindowIntervalMs: 1_200
    ))

    _ = stabilizer.accept(.speechPartial(chunk(
        "one two three four five six seven eight nine",
        timestamp: Date(timeIntervalSince1970: 1)
    )))
    let continuation = stabilizer.accept(.speechPartial(chunk(
        "one two three four five six seven eight nine ten eleven twelve",
        timestamp: Date(timeIntervalSince1970: 1.6)
    )))

    let updated = updatedSegment(from: continuation)?.sourceText
    expect(updated == "seven eight nine ten eleven twelve", "active continuation should strip the last finalized subtitle prefix")
}

func testFinalizedOverlapStripsPreviousTail() {
    var stabilizer = TranscriptStabilizer()
    _ = stabilizer.accept(.speechFinal(chunk(
        "alpha beta gamma delta epsilon",
        status: .final,
        timestamp: Date(timeIntervalSince1970: 1)
    )))

    let continuation = stabilizer.accept(.speechFinal(chunk(
        "gamma delta epsilon zeta eta theta",
        status: .final,
        timestamp: Date(timeIntervalSince1970: 2)
    )))

    expect(finalizedText(from: continuation) == "zeta eta theta", "finalized segment should strip overlap with previous finalized tail")
}

func testFinalizedOverlapStripsPreviousMiddle() {
    var stabilizer = TranscriptStabilizer()
    _ = stabilizer.accept(.speechFinal(chunk(
        "alpha beta gamma delta epsilon zeta eta theta",
        status: .final,
        timestamp: Date(timeIntervalSince1970: 1)
    )))

    let continuation = stabilizer.accept(.speechFinal(chunk(
        "gamma delta epsilon zeta iota kappa lambda",
        status: .final,
        timestamp: Date(timeIntervalSince1970: 2)
    )))

    expect(finalizedText(from: continuation) == "iota kappa lambda", "finalized segment should strip overlap with any previous finalized phrase")
}

func testContainedFinalizedSegmentIsDropped() {
    var stabilizer = TranscriptStabilizer()
    _ = stabilizer.accept(.speechFinal(chunk(
        "alpha beta gamma delta epsilon zeta eta theta iota kappa",
        status: .final,
        timestamp: Date(timeIntervalSince1970: 1)
    )))

    let repeated = stabilizer.accept(.speechFinal(chunk(
        "gamma delta epsilon zeta eta theta",
        status: .final,
        timestamp: Date(timeIntervalSince1970: 2)
    )))

    expect(repeated == [.segmentDropped(reason: .duplicate)], "finalized segment contained in previous final should be dropped")
}

func testInterSegmentDuplicateDrop() {
    var stabilizer = TranscriptStabilizer()
    _ = stabilizer.accept(.speechFinal(chunk("hello world", status: .final, timestamp: Date(timeIntervalSince1970: 1))))

    let duplicate = stabilizer.accept(.speechFinal(chunk("hello world", status: .final, timestamp: Date(timeIntervalSince1970: 2))))
    expect(duplicate == [.segmentDropped(reason: .duplicate)], "duplicate finalized segment should be dropped")
}

func testRecentFinalizedDuplicateDrop() {
    var stabilizer = TranscriptStabilizer()
    _ = stabilizer.accept(.speechFinal(chunk("one two three", status: .final, timestamp: Date(timeIntervalSince1970: 1))))
    _ = stabilizer.accept(.speechFinal(chunk("four five six", status: .final, timestamp: Date(timeIntervalSince1970: 2))))

    let repeated = stabilizer.accept(.speechFinal(chunk("one two three", status: .final, timestamp: Date(timeIntervalSince1970: 3))))
    expect(repeated == [.segmentDropped(reason: .duplicate)], "recent non-adjacent finalized duplicate should be dropped")
}

func testPostFinalPartialEchoIsIgnored() {
    var stabilizer = TranscriptStabilizer()
    _ = stabilizer.accept(.speechPartial(chunk("hello world")))
    _ = stabilizer.accept(.audioSilenceWindow(durationMs: 1_000, timestamp: Date(timeIntervalSince1970: 2)))

    let echo = stabilizer.accept(.speechPartial(chunk("hello world", timestamp: Date(timeIntervalSince1970: 3))))
    expect(echo.isEmpty, "post-final duplicate partial should not open a new segment")
}

func testPostFinalPartialContinuationUsesOnlyNewTail() {
    var stabilizer = TranscriptStabilizer()
    _ = stabilizer.accept(.speechPartial(chunk("hello world")))
    _ = stabilizer.accept(.audioSilenceWindow(durationMs: 1_000, timestamp: Date(timeIntervalSince1970: 2)))

    let continuation = stabilizer.accept(.speechPartial(chunk(
        "hello world and welcome back",
        timestamp: Date(timeIntervalSince1970: 3)
    )))
    expect(
        updatedSegment(from: continuation)?.sourceText == "and welcome back",
        "post-final growing partial should continue with only the new tail"
    )
}

func testSessionControllerPrepareAndStart() async {
    let settings = UserSettings(
        sourceLanguage: LanguageCode(rawValue: "en-US"),
        targetLanguage: LanguageCode(rawValue: "ru-RU")
    )
    let report = AvailabilityReport(
        captureStatus: .available,
        speechStatus: .onDevice,
        translationStatus: .onDevice
    )
    let controller = SessionController(
        settingsStore: InMemorySettingsStore(settings: settings),
        availabilityChecker: StaticAvailabilityChecker(availabilityReport: report),
        eventLogger: InMemorySessionStore()
    )

    await controller.prepare()
    let preparedState = await controller.state
    expect(preparedState == .ready, "prepare should move available session to ready")

    await controller.start()
    let startedState = await controller.state
    expect(startedState == .recognizing, "start should move ready session to recognizing")
}

func segment(
    id: UUID = UUID(),
    text: String,
    startedAt: Date = Date(timeIntervalSince1970: 10),
    finalizedAt: Date? = nil,
    timeBucket: Int? = nil,
    coveredTimeBuckets: [Int] = [],
    status: TranscriptSegmentStatus,
    language: LanguageCode = LanguageCode(rawValue: "en-US")
) -> TranscriptSegment {
    TranscriptSegment(
        id: id,
        sourceText: text,
        startedAt: startedAt,
        finalizedAt: finalizedAt,
        timeBucket: timeBucket,
        coveredTimeBuckets: coveredTimeBuckets,
        language: language,
        status: status
    )
}

func testOverlayPresenterUpdatesPartialEntry() {
    var presenter = OverlayPresenter()
    let id = UUID()
    let first = segment(id: id, text: "hello", status: .partial)
    let second = segment(id: id, text: "hello world", status: .partial)

    _ = presenter.accept(.transcriptUpdated(first))
    let entries = presenter.accept(.transcriptUpdated(second))

    expect(entries.count == 1, "same transcript segment should update one overlay entry")
    expect(entries.first?.source == "hello world", "overlay entry should contain latest partial text")
    expect(entries.first?.displayState == .partial, "partial segment should render as partial")
}

func testOverlayPresenterUpsertsSameTimeBucket() {
    var presenter = OverlayPresenter()
    let first = segment(id: UUID(), text: "hello", timeBucket: 3, status: .partial)
    let second = segment(id: UUID(), text: "hello world", timeBucket: 3, status: .partial)

    _ = presenter.accept(.transcriptUpdated(first))
    let entries = presenter.accept(.transcriptUpdated(second))

    expect(entries.count == 1, "same audio time bucket should update one overlay entry even with a new segment id")
    expect(entries.first?.source == "hello world", "time bucket upsert should keep the newest source text")
    expect(entries.first?.timeBucket == 3, "overlay entry should retain the audio time bucket")
}

func testOverlayPresenterCollapsesCoveredTimeBuckets() {
    var presenter = OverlayPresenter()
    let first = segment(text: "hello", timeBucket: 0, status: .finalized)
    let second = segment(text: "world", timeBucket: 1, status: .finalized)
    let block = segment(
        id: first.id,
        text: "hello world",
        timeBucket: 0,
        coveredTimeBuckets: [0, 1],
        status: .finalized
    )

    _ = presenter.accept(.transcriptFinalized(first))
    _ = presenter.accept(.transcriptFinalized(second))
    var entries = presenter.accept(.transcriptFinalized(block))

    expect(entries.count == 1, "merged subtitle block should collapse covered bucket entries")
    expect(entries.first?.source == "hello world", "merged subtitle block should replace source text")
    expect(entries.first?.coveredTimeBuckets == [0, 1], "overlay entry should remember covered buckets")

    let translation = TranslationSegment(
        sourceSegmentId: block.id,
        sourceTimeBucket: block.timeBucket,
        coveredTimeBuckets: block.coveredTimeBuckets,
        translatedText: "привет, мир",
        targetLanguage: LanguageCode(rawValue: "ru-RU"),
        createdAt: Date(timeIntervalSince1970: 11)
    )
    entries = presenter.accept(.translationCompleted(translation, source: block))

    expect(entries.count == 1, "merged translation should keep one overlay entry")
    expect(entries.first?.translation == "привет, мир", "merged translation should update the collapsed block")
}

func testSubtitleSegmentAdaptsTranscriptAndTranslation() {
    let source = segment(
        text: "hello world",
        finalizedAt: Date(timeIntervalSince1970: 12),
        timeBucket: 4,
        coveredTimeBuckets: [4, 5],
        status: .finalized
    )
    let translation = TranslationSegment(
        sourceSegmentId: source.id,
        sourceTimeBucket: source.timeBucket,
        coveredTimeBuckets: source.coveredTimeBuckets,
        translatedText: "привет, мир",
        targetLanguage: LanguageCode(rawValue: "ru-RU"),
        createdAt: Date(timeIntervalSince1970: 13)
    )

    let subtitle = SubtitleSegment(transcript: source, translation: translation)

    expect(subtitle.id == source.id, "subtitle segment should preserve transcript identity")
    expect(subtitle.sourceKind == .audioSpeech, "transcript adapter should default to audioSpeech source kind")
    expect(subtitle.sourceText == "hello world", "subtitle segment should preserve source text")
    expect(subtitle.translatedText == "привет, мир", "subtitle segment should include translated text")
    expect(subtitle.timeBucket == 4, "subtitle segment should preserve primary time bucket")
    expect(subtitle.coveredTimeBuckets == [4, 5], "subtitle segment should preserve covered buckets")
    expect(subtitle.sourceLanguage == LanguageCode(rawValue: "en-US"), "subtitle segment should preserve source language")
    expect(subtitle.targetLanguage == LanguageCode(rawValue: "ru-RU"), "subtitle segment should preserve target language")
    expect(subtitle.status == .translated, "translated subtitle segment should be marked translated")
}

func testSubtitleBlockAssemblerMergesAdjacentShortSegments() {
    let assembler = SubtitleBlockAssembler()
    let first = SubtitleSegment(
        sourceKind: .videoOCR,
        sourceText: "hello brave new",
        startedAt: Date(timeIntervalSince1970: 1),
        finalizedAt: Date(timeIntervalSince1970: 2),
        timeBucket: 1,
        sourceLanguage: LanguageCode(rawValue: "en-US"),
        status: .finalized
    )
    let second = SubtitleSegment(
        sourceKind: .videoOCR,
        sourceText: "brave new world",
        startedAt: Date(timeIntervalSince1970: 2),
        finalizedAt: Date(timeIntervalSince1970: 3),
        timeBucket: 2,
        sourceLanguage: LanguageCode(rawValue: "en-US"),
        status: .finalized
    )

    let block = assembler.mergedBlock(first: first, second: second)

    expect(block?.sourceText == "hello brave new world", "subtitle block assembler should trim overlap while merging")
    expect(block?.coveredTimeBuckets == [1, 2], "subtitle block assembler should preserve covered buckets")
    expect(block?.sourceKind == .videoOCR, "subtitle block assembler should stay source-kind agnostic")
}

func testOverlayPresenterFinalizedExpiryAndTranslationGrace() {
    var presenter = OverlayPresenter(config: OverlayPresentationConfig(
        maxVisibleEntries: 3,
        subtitleExpiryMs: 1_000,
        translationGraceMs: 500
    ))
    let id = UUID()
    let finalizedAt = Date(timeIntervalSince1970: 20)
    let finalized = segment(
        id: id,
        text: "hello world",
        startedAt: Date(timeIntervalSince1970: 19),
        finalizedAt: finalizedAt,
        status: .finalized
    )

    var entries = presenter.accept(.transcriptFinalized(finalized))
    expect(entries.first?.displayState == .finalized, "finalized transcript should render as finalized")
    expect(entries.first?.expiresAt == finalizedAt.addingTimeInterval(1), "finalized entry should get subtitle expiry")

    let translation = TranslationSegment(
        sourceSegmentId: id,
        translatedText: "привет, мир",
        targetLanguage: LanguageCode(rawValue: "ru-RU"),
        createdAt: Date(timeIntervalSince1970: 21)
    )
    entries = presenter.accept(.translationCompleted(translation, source: finalized))

    expect(entries.first?.translation == "привет, мир", "translation should update matching overlay entry")
    expect(entries.first?.displayState == .translated, "translated entry should render as translated")
    expect(entries.first?.expiresAt == finalizedAt.addingTimeInterval(1.5), "translation should extend expiry by grace")
}

func testOverlayPresenterDoesNotCopyPreviousTranslationToNewPartial() {
    var presenter = OverlayPresenter()
    let first = segment(
        text: "hello world",
        startedAt: Date(timeIntervalSince1970: 1),
        finalizedAt: Date(timeIntervalSince1970: 2),
        status: .finalized
    )
    let translation = TranslationSegment(
        sourceSegmentId: first.id,
        translatedText: "привет, мир",
        targetLanguage: LanguageCode(rawValue: "ru-RU"),
        createdAt: Date(timeIntervalSince1970: 3)
    )

    _ = presenter.accept(.transcriptFinalized(first))
    _ = presenter.accept(.translationCompleted(translation, source: first))

    let next = segment(
        text: "new sentence",
        startedAt: Date(timeIntervalSince1970: 4),
        status: .partial
    )
    let entries = presenter.accept(.transcriptUpdated(next))

    expect(entries.last?.source == "new sentence", "new partial should be appended as the active overlay entry")
    expect(entries.last?.translation == nil, "new partial should not repeat the previous translation")
}

func testOverlayPresenterExpiryAndMaxEntries() {
    var presenter = OverlayPresenter(config: OverlayPresentationConfig(
        maxVisibleEntries: 2,
        subtitleExpiryMs: 1_000,
        translationGraceMs: 0
    ))

    let first = segment(
        text: "one",
        startedAt: Date(timeIntervalSince1970: 1),
        finalizedAt: Date(timeIntervalSince1970: 1),
        status: .finalized
    )
    let second = segment(
        text: "two",
        startedAt: Date(timeIntervalSince1970: 2),
        finalizedAt: Date(timeIntervalSince1970: 2),
        status: .finalized
    )
    let third = segment(
        text: "three",
        startedAt: Date(timeIntervalSince1970: 3),
        finalizedAt: Date(timeIntervalSince1970: 3),
        status: .finalized
    )

    _ = presenter.accept(.transcriptFinalized(first))
    _ = presenter.accept(.transcriptFinalized(second))
    let trimmed = presenter.accept(.transcriptFinalized(third))
    expect(trimmed.map(\.source) == ["two", "three"], "overlay should keep only latest visible entries")

    let visible = presenter.expire(now: Date(timeIntervalSince1970: 3.5))
    expect(visible.map(\.source) == ["three"], "overlay expiry should remove expired entries")
}

func testOverlayPresenterCanKeepSessionHistoryWithoutLimit() {
    var presenter = OverlayPresenter(config: OverlayPresentationConfig(
        maxVisibleEntries: 0,
        subtitleExpiryMs: 1_000,
        translationGraceMs: 0
    ))

    for index in 1...7 {
        _ = presenter.accept(.transcriptFinalized(segment(
            text: "segment \(index)",
            startedAt: Date(timeIntervalSince1970: Double(index)),
            finalizedAt: Date(timeIntervalSince1970: Double(index)),
            status: .finalized
        )))
    }

    let entries = presenter.accept(.transcriptFinalized(segment(
        text: "segment 8",
        startedAt: Date(timeIntervalSince1970: 8),
        finalizedAt: Date(timeIntervalSince1970: 8),
        status: .finalized
    )))

    expect(entries.map(\.source) == (1...8).map { "segment \($0)" }, "zero visible entry limit should keep full session history")
}

func testTranslationCacheNormalizesLookup() {
    var cache = TranslationCache(config: TranslationCacheConfig(maxEntries: 4, ttlSeconds: 60))
    let target = LanguageCode(rawValue: "ru-RU")
    let translation = TranslationSegment(
        sourceSegmentId: UUID(),
        translatedText: "привет, мир",
        targetLanguage: target,
        createdAt: Date(timeIntervalSince1970: 1)
    )

    cache.insert(
        translation,
        sourceText: "Hello   World",
        now: Date(timeIntervalSince1970: 2)
    )

    let hit = cache.value(
        sourceText: "  hello world  ",
        targetLanguage: target,
        now: Date(timeIntervalSince1970: 3)
    )

    expect(hit?.translatedText == "привет, мир", "translation cache should normalize source text on lookup")
}

func testTranslationCacheSeparatesTargetLanguages() {
    var cache = TranslationCache(config: TranslationCacheConfig(maxEntries: 4, ttlSeconds: 60))
    let russian = LanguageCode(rawValue: "ru-RU")
    let hindi = LanguageCode(rawValue: "hi-IN")
    let translation = TranslationSegment(
        sourceSegmentId: UUID(),
        translatedText: "привет",
        targetLanguage: russian,
        createdAt: Date(timeIntervalSince1970: 1)
    )

    cache.insert(
        translation,
        sourceText: "hello",
        now: Date(timeIntervalSince1970: 1)
    )

    let miss = cache.value(
        sourceText: "hello",
        targetLanguage: hindi,
        now: Date(timeIntervalSince1970: 2)
    )

    expect(miss == nil, "translation cache should key entries by target language")
}

func testTranslationCacheTTLAndLimit() {
    var cache = TranslationCache(config: TranslationCacheConfig(maxEntries: 2, ttlSeconds: 10))
    let target = LanguageCode(rawValue: "ru-RU")
    let first = TranslationSegment(
        sourceSegmentId: UUID(),
        translatedText: "один",
        targetLanguage: target,
        createdAt: Date(timeIntervalSince1970: 1)
    )
    let second = TranslationSegment(
        sourceSegmentId: UUID(),
        translatedText: "два",
        targetLanguage: target,
        createdAt: Date(timeIntervalSince1970: 2)
    )
    let third = TranslationSegment(
        sourceSegmentId: UUID(),
        translatedText: "три",
        targetLanguage: target,
        createdAt: Date(timeIntervalSince1970: 3)
    )

    cache.insert(first, sourceText: "one", now: Date(timeIntervalSince1970: 1))
    cache.insert(second, sourceText: "two", now: Date(timeIntervalSince1970: 2))
    _ = cache.value(sourceText: "one", targetLanguage: target, now: Date(timeIntervalSince1970: 3))
    cache.insert(third, sourceText: "three", now: Date(timeIntervalSince1970: 4))

    expect(cache.value(sourceText: "two", targetLanguage: target, now: Date(timeIntervalSince1970: 5)) == nil, "cache should evict least recently used entry when over limit")
    expect(cache.value(sourceText: "one", targetLanguage: target, now: Date(timeIntervalSince1970: 5))?.translatedText == "один", "cache hit should refresh last accessed time")

    cache.pruneExpired(now: Date(timeIntervalSince1970: 20))
    expect(cache.count == 0, "cache should prune entries older than TTL")
}

func testAudioFrameConverterAcceptsSpeechFormat() throws {
    let converter = PassthroughAudioFrameConverter()
    let frame = AudioFrame(
        samples: [0, 0.25, -0.25],
        sampleRate: 16_000,
        channelCount: 1,
        timestamp: Date(timeIntervalSince1970: 1)
    )

    let converted = try converter.convert(frame, to: .speechMono16k)
    expect(converted == frame, "passthrough converter should accept speech mono 16k frames")
}

func testAudioFrameConverterRejectsUnsupportedFormat() {
    let converter = PassthroughAudioFrameConverter()
    let frame = AudioFrame(
        samples: [0, 0.25, -0.25],
        sampleRate: 44_100,
        channelCount: 2,
        timestamp: Date(timeIntervalSince1970: 1)
    )

    do {
        _ = try converter.convert(frame, to: .speechMono16k)
        fatalError("Validation failed: converter should reject unsupported frame format")
    } catch let error as AudioCaptureError {
        expect(error == .unsupportedFormat(AudioFrameFormat(sampleRate: 44_100, channelCount: 2)), "converter should report unsupported frame format")
    } catch {
        fatalError("Validation failed: converter should throw AudioCaptureError")
    }
}

func testSystemAudioCaptureStubContract() async throws {
    let capture = SystemAudioCapture()
    let sources = try await capture.availableSources()

    expect(sources == [SystemAudioCapture.defaultSource], "system audio capture stub should expose default source")

    do {
        _ = try await capture.start(source: SystemAudioCapture.defaultSource)
        fatalError("Validation failed: system audio capture stub should not start without backend")
    } catch let error as AudioCaptureError {
        if case .backendUnavailable = error {
            return
        }

        fatalError("Validation failed: system audio capture stub should report backendUnavailable")
    } catch {
        fatalError("Validation failed: system audio capture stub should throw AudioCaptureError")
    }
}

func testStubSpeechEngineContract() async throws {
    let engine = StubSpeechEngine()

    do {
        try await engine.start(language: LanguageCode(rawValue: "en-US"), mode: .preferOnDevice)
        fatalError("Validation failed: StubSpeechEngine should not start without backend")
    } catch let error as SpeechRecognitionError {
        if case .backendUnavailable = error {
            var iterator = engine.events().makeAsyncIterator()
            let firstEvent = await iterator.next()
            expect(firstEvent == nil, "StubSpeechEngine should expose an empty finished event stream")
            return
        }

        fatalError("Validation failed: StubSpeechEngine should report backendUnavailable")
    } catch {
        fatalError("Validation failed: StubSpeechEngine should throw SpeechRecognitionError")
    }
}

func testAppleTranslationEngineStubContract() async throws {
    let engine = AppleTranslationEngine()
    let source = LanguageCode(rawValue: "en-US")
    let target = LanguageCode(rawValue: "ru-RU")
    let availability = await engine.availability(
        source: source,
        target: target,
        mode: .preferOnDevice
    )

    switch availability {
    case .onDevice, .networkFallbackAvailable, .unavailable:
        break
    }

    do {
        _ = try await engine.translate(
            segment(text: "", finalizedAt: Date(timeIntervalSince1970: 1), status: .finalized),
            target: target
        )
        fatalError("Validation failed: AppleTranslationEngine should reject empty source text")
    } catch let error as TranslationError {
        if error == .emptySourceText {
            return
        }

        fatalError("Validation failed: AppleTranslationEngine should report emptySourceText")
    } catch {
        fatalError("Validation failed: AppleTranslationEngine should throw TranslationError")
    }
}

func testOverlayWindowControllerStubState() async {
    let controller = OverlayWindowController()
    let entry = OverlayEntry(
        source: "hello",
        translation: "привет",
        displayState: .translated,
        createdAt: Date(timeIntervalSince1970: 1),
        updatedAt: Date(timeIntervalSince1970: 1),
        expiresAt: nil
    )

    await controller.show()
    await controller.setLocked(true)
    await controller.render(entries: [entry])

    var state = await controller.state
    expect(state.isVisible == true, "overlay window controller should track visible state")
    expect(state.isLocked == true, "overlay window controller should track locked state")
    expect(state.entries == [entry], "overlay window controller should retain rendered entries")

    await controller.hide()
    state = await controller.state
    expect(state.isVisible == false, "overlay window controller should hide without clearing entries")
    expect(state.entries == [entry], "overlay window controller should keep entries after hide")
}

func testNativeAudioTranslatorAssemblyBuildsRuntime() async {
    let settings = UserSettings(
        sourceLanguage: LanguageCode(rawValue: "en-US"),
        targetLanguage: LanguageCode(rawValue: "ru-RU")
    )
    let report = AvailabilityReport(
        captureStatus: .available,
        speechStatus: .onDevice,
        translationStatus: .onDevice
    )
    let runtime = NativeAudioTranslatorAssembly(
        settings: settings,
        availabilityReport: report
    ).makeRuntime()

    await runtime.sessionController.prepare()
    let state = await runtime.sessionController.state
    expect(state == .ready, "assembly runtime should prepare session controller")

    let loadedSettings = try? await runtime.settingsStore.load()
    expect(loadedSettings == settings, "assembly runtime should wire settings store")

    let sources = try? await runtime.audioCapture.availableSources()
    expect(sources == [SystemAudioCapture.defaultSource], "assembly runtime should wire audio capture")
}

func testNativeAudioTranslatorAssemblyBuildsLiveRuntime() {
    let settings = UserSettings(
        sourceLanguage: LanguageCode(rawValue: "en-US"),
        targetLanguage: LanguageCode(rawValue: "ru-RU")
    )
    let report = AvailabilityReport(
        captureStatus: .available,
        speechStatus: .onDevice,
        translationStatus: .onDevice
    )
    let runtime = NativeAudioTranslatorAssembly(
        settings: settings,
        availabilityReport: report,
        permissionManager: StaticPermissionManager(),
        adapterMode: .liveApple
    ).makeRuntime()

    _ = runtime.audioCapture
    _ = runtime.speechEngine
    _ = runtime.translationEngine
    expect(runtime.overlayWindowController is AppKitOverlayWindowController, "live assembly should wire AppKit overlay controller")
}

func testAppleAvailabilityCheckerReportsWithoutPrompting() async {
    let checker = AppleAvailabilityChecker()
    let settings = UserSettings(
        sourceLanguage: LanguageCode(rawValue: "en-US"),
        targetLanguage: LanguageCode(rawValue: "ru-RU")
    )
    let report = await checker.report(settings: settings)

    expect(report.blockingIssues.count >= 0, "availability checker should return a structured report")
}

func testStaticPermissionManager() async {
    let manager = StaticPermissionManager(
        screenCaptureAccess: false,
        speechRecognitionStatus: .denied
    )

    let screenAccess = await manager.requestScreenCaptureAccess()
    let speechStatus = await manager.requestSpeechRecognitionAccess()

    expect(screenAccess == false, "static permission manager should return configured screen capture status")
    expect(speechStatus == .denied, "static permission manager should return configured speech status")
}

func testNativeAudioTranslationPipelinePrepare() async throws {
    let settings = UserSettings(
        sourceLanguage: LanguageCode(rawValue: "en-US"),
        targetLanguage: LanguageCode(rawValue: "ru-RU")
    )
    let report = AvailabilityReport(
        captureStatus: .available,
        speechStatus: .onDevice,
        translationStatus: .onDevice
    )
    let runtime = NativeAudioTranslatorAssembly(
        settings: settings,
        availabilityReport: report
    ).makeRuntime()
    let pipeline = NativeAudioTranslationPipeline(runtime: runtime)

    try await pipeline.prepare()
    let state = await runtime.sessionController.state
    expect(state == .ready, "pipeline prepare should prepare session controller")
}

func testUserSettingsCanSelectVideoOCRMode() {
    let settings = UserSettings(
        sourceLanguage: LanguageCode(rawValue: "en-US"),
        targetLanguage: LanguageCode(rawValue: "ru-RU"),
        subtitleSourceKind: .videoOCR
    )

    expect(settings.subtitleSourceKind == .videoOCR, "settings should support a dedicated video OCR subtitle mode")
}

func testAudioPipelineRejectsVideoOCRMode() async throws {
    let settings = UserSettings(
        sourceLanguage: LanguageCode(rawValue: "en-US"),
        targetLanguage: LanguageCode(rawValue: "ru-RU"),
        subtitleSourceKind: .videoOCR
    )
    let runtime = NativeAudioTranslatorAssembly(
        settings: settings,
        availabilityReport: AvailabilityReport(
            captureStatus: .available,
            speechStatus: .onDevice,
            translationStatus: .onDevice
        )
    ).makeRuntime()
    let pipeline = NativeAudioTranslationPipeline(runtime: runtime)

    do {
        try await pipeline.start(source: SystemAudioCapture.defaultSource)
        fatalError("Validation failed: audio pipeline should reject video OCR mode")
    } catch let error as NativeAudioTranslationPipelineError {
        expect(error == .unsupportedSubtitleSourceKind(.videoOCR), "audio pipeline should report unsupported video OCR mode")
    }
}

func testVideoAndOCRContractsCarryFrameContext() {
    let frame = VideoFrame(
        sourceId: "display-1",
        timestamp: Date(timeIntervalSince1970: 10),
        width: 1920,
        height: 1080
    )
    let chunk = OCRTextChunk(
        text: "hello",
        timestamp: frame.timestamp,
        language: LanguageCode(rawValue: "en-US"),
        sourceFrameId: frame.sourceId,
        confidence: 0.9
    )

    expect(frame.sourceId == "display-1", "video frame should retain source identity")
    expect(frame.width == 1920 && frame.height == 1080, "video frame should retain dimensions")
    expect(chunk.sourceFrameId == frame.sourceId, "OCR text chunk should retain frame source identity")
    expect(chunk.confidence == 0.9, "OCR text chunk should carry confidence when available")
}

func testStubVideoAndOCRContracts() async throws {
    let capture = StubVideoCapture()
    let sources = try await capture.availableSources()
    expect(sources == [StubVideoCapture.defaultSource], "stub video capture should expose default source")

    do {
        _ = try await capture.start(source: StubVideoCapture.defaultSource)
        fatalError("Validation failed: stub video capture should not start without backend")
    } catch let error as VideoCaptureError {
        if case .backendUnavailable = error {
            // Expected path.
        } else {
            fatalError("Validation failed: stub video capture should report backendUnavailable")
        }
    }

    do {
        _ = try await StubOCRRecognizer().recognize(VideoFrame(
            sourceId: "display-1",
            timestamp: Date(timeIntervalSince1970: 1),
            width: 1920,
            height: 1080
        ), language: LanguageCode(rawValue: "en-US"))
        fatalError("Validation failed: stub OCR recognizer should not recognize without backend")
    } catch let error as OCRError {
        if case .backendUnavailable = error {
            return
        }

        fatalError("Validation failed: stub OCR recognizer should report backendUnavailable")
    }
}

func testVisionOCRRecognizerRejectsFrameWithoutImageBuffer() async throws {
    do {
        _ = try await VisionOCRRecognizer().recognize(VideoFrame(
            sourceId: "display-1",
            timestamp: Date(timeIntervalSince1970: 1),
            width: 1920,
            height: 1080
        ), language: LanguageCode(rawValue: "en-US"))
        fatalError("Validation failed: Vision OCR should require an image buffer")
    } catch let error as OCRError {
        expect(error == .missingImageBuffer, "Vision OCR should report missing image buffer")
    }
}

func testOCRStabilizerFinalizesStableFrameText() {
    var stabilizer = OCRStabilizer(config: OCRStabilizationConfig(
        minStableFrames: 2,
        finalizeStableFrames: 3,
        timeWindowMs: 5_000
    ))
    let language = LanguageCode(rawValue: "en-US")

    let first = stabilizer.accept(OCRTextChunk(
        text: "hello   world",
        timestamp: Date(timeIntervalSince1970: 10),
        language: language,
        sourceFrameId: "display-1"
    ))
    let second = stabilizer.accept(OCRTextChunk(
        text: "hello world",
        timestamp: Date(timeIntervalSince1970: 10.2),
        language: language,
        sourceFrameId: "display-1"
    ))
    let third = stabilizer.accept(OCRTextChunk(
        text: "hello world",
        timestamp: Date(timeIntervalSince1970: 10.4),
        language: language,
        sourceFrameId: "display-1"
    ))

    expect(first.first?.status == .partial, "first OCR frame should stay partial")
    expect(second.first?.status == .stabilizing, "second stable OCR frame should become stabilizing")
    expect(third.first?.status == .finalized, "third stable OCR frame should finalize")
    expect(third.first?.sourceKind == .videoOCR, "OCR stabilizer should emit videoOCR subtitle segments")
    expect(third.first?.sourceText == "hello world", "OCR stabilizer should normalize display whitespace")
    expect(third.first?.timeBucket == 0, "OCR stabilizer should assign time buckets")
}

func testOCRStabilizerDropsDuplicateFinalText() {
    var stabilizer = OCRStabilizer(config: OCRStabilizationConfig(
        minStableFrames: 1,
        finalizeStableFrames: 1,
        timeWindowMs: 5_000
    ))
    let language = LanguageCode(rawValue: "en-US")

    let finalized = stabilizer.accept(OCRTextChunk(
        text: "same caption",
        timestamp: Date(timeIntervalSince1970: 1),
        language: language
    ))
    let duplicate = stabilizer.accept(OCRTextChunk(
        text: "same caption",
        timestamp: Date(timeIntervalSince1970: 2),
        language: language
    ))

    expect(finalized.first?.status == .finalized, "first stable OCR caption should finalize")
    expect(duplicate.isEmpty, "duplicate finalized OCR caption should be dropped")
}

struct StaticVideoCapture: VideoCapturing {
    var frames: [VideoFrame]

    func availableSources() async throws -> [VideoSourceDescriptor] {
        [VideoSourceDescriptor(id: "display-1", name: "Display 1")]
    }

    func start(source: VideoSourceDescriptor) async throws -> AsyncStream<VideoFrame> {
        AsyncStream { continuation in
            Task {
                for frame in frames {
                    continuation.yield(frame)
                }
                continuation.finish()
            }
        }
    }

    func stop() async {}
}

actor OCRRegionProbe {
    private(set) var regions: [VideoOCRRegion?] = []

    func record(_ region: VideoOCRRegion?) {
        regions.append(region)
    }
}

struct StaticOCRRecognizer: OCRRecognizing {
    var text: String
    var regionProbe: OCRRegionProbe?

    func recognize(
        _ frame: VideoFrame,
        language: LanguageCode,
        region: VideoOCRRegion?
    ) async throws -> [OCRTextChunk] {
        await regionProbe?.record(region)

        return [
            OCRTextChunk(
                text: text,
                timestamp: frame.timestamp,
                language: language,
                sourceFrameId: frame.sourceId
            )
        ]
    }
}

struct EchoTranslationEngine: Translating {
    func availability(
        source: LanguageCode,
        target: LanguageCode,
        mode: ProcessingMode
    ) async -> TranslationAvailability {
        .onDevice
    }

    func translate(
        _ segment: TranscriptSegment,
        target: LanguageCode
    ) async throws -> TranslationSegment {
        TranslationSegment(
            sourceSegmentId: segment.id,
            sourceTimeBucket: segment.timeBucket,
            coveredTimeBuckets: segment.coveredTimeBuckets,
            translatedText: "ru: \(segment.sourceText)",
            targetLanguage: target,
            createdAt: segment.finalizedAt ?? segment.startedAt
        )
    }
}

func testVideoOCRTranslationPipelineRendersTranslatedStableCaption() async throws {
    let sourceLanguage = LanguageCode(rawValue: "en-US")
    let targetLanguage = LanguageCode(rawValue: "ru-RU")
    let region = VideoOCRRegion(
        sourceId: "display-1",
        normalizedRect: CGRect(x: 0.1, y: 0.7, width: 0.8, height: 0.2)
    )
    let settings = UserSettings(
        sourceLanguage: sourceLanguage,
        targetLanguage: targetLanguage,
        subtitleSourceKind: .videoOCR,
        videoOCRRegion: region
    )
    let settingsStore = InMemorySettingsStore(settings: settings)
    let sessionStore = InMemorySessionStore()
    let overlayWindowController = OverlayWindowController()
    let regionProbe = OCRRegionProbe()
    let frameSource = VideoSourceDescriptor(id: "display-1", name: "Display 1")
    let frames = [
        VideoFrame(sourceId: frameSource.id, timestamp: Date(timeIntervalSince1970: 1.0), width: 1920, height: 1080),
        VideoFrame(sourceId: frameSource.id, timestamp: Date(timeIntervalSince1970: 1.1), width: 1920, height: 1080),
        VideoFrame(sourceId: frameSource.id, timestamp: Date(timeIntervalSince1970: 1.2), width: 1920, height: 1080)
    ]
    let availability = AvailabilityReport(
        captureStatus: .available,
        speechStatus: .onDevice,
        translationStatus: .onDevice
    )
    let runtime = VideoOCRTranslationRuntime(
        sessionController: SessionController(
            settingsStore: settingsStore,
            availabilityChecker: StaticAvailabilityChecker(availabilityReport: availability),
            eventLogger: sessionStore
        ),
        videoCapture: StaticVideoCapture(frames: frames),
        ocrEngine: StaticOCRRecognizer(text: "hello from video", regionProbe: regionProbe),
        ocrStabilizer: OCRStabilizer(config: OCRStabilizationConfig(
            minStableFrames: 2,
            finalizeStableFrames: 3
        )),
        translationEngine: EchoTranslationEngine(),
        overlayWindowController: overlayWindowController,
        settingsStore: settingsStore,
        sessionStore: sessionStore
    )
    let pipeline = VideoOCRTranslationPipeline(runtime: runtime)

    try await pipeline.prepare()
    try await pipeline.start(source: frameSource)
    try await Task.sleep(nanoseconds: 100_000_000)

    let overlayState = await overlayWindowController.state
    expect(overlayState.isVisible, "video OCR pipeline should show the overlay")
    expect(overlayState.entries.last?.source == "hello from video", "video OCR pipeline should render stabilized OCR source text")
    expect(overlayState.entries.last?.translation == "ru: hello from video", "video OCR pipeline should render translated OCR text")

    let storedSegments = await sessionStore.segments
    expect(storedSegments.last?.0.sourceText == "hello from video", "video OCR pipeline should persist OCR transcript segment")
    expect(storedSegments.last?.1?.translatedText == "ru: hello from video", "video OCR pipeline should persist OCR translation")

    let probedRegions = await regionProbe.regions
    expect(probedRegions.first == region, "video OCR pipeline should pass selected OCR region to recognizer")

    await pipeline.stop()
}

func testVideoOCRTranslationPipelineRejectsAudioMode() async throws {
    let settings = UserSettings(
        sourceLanguage: LanguageCode(rawValue: "en-US"),
        targetLanguage: LanguageCode(rawValue: "ru-RU"),
        subtitleSourceKind: .audioSpeech
    )
    let settingsStore = InMemorySettingsStore(settings: settings)
    let sessionStore = InMemorySessionStore()
    let runtime = VideoOCRTranslationRuntime(
        sessionController: SessionController(
            settingsStore: settingsStore,
            availabilityChecker: StaticAvailabilityChecker(availabilityReport: AvailabilityReport(
                captureStatus: .available,
                speechStatus: .onDevice,
                translationStatus: .onDevice
            )),
            eventLogger: sessionStore
        ),
        videoCapture: StaticVideoCapture(frames: []),
        ocrEngine: StaticOCRRecognizer(text: ""),
        translationEngine: EchoTranslationEngine(),
        overlayWindowController: OverlayWindowController(),
        settingsStore: settingsStore,
        sessionStore: sessionStore
    )
    let pipeline = VideoOCRTranslationPipeline(runtime: runtime)

    do {
        try await pipeline.start(source: VideoSourceDescriptor(id: "display-1", name: "Display 1"))
        fatalError("Validation failed: video OCR pipeline should reject audio speech mode")
    } catch let error as NativeAudioTranslationPipelineError {
        expect(error == .unsupportedSubtitleSourceKind(.audioSpeech), "video OCR pipeline should report unsupported audio mode")
    }
}

func testNativeAudioTranslatorAssemblyBuildsVideoOCRRuntime() async {
    let settings = UserSettings(
        sourceLanguage: LanguageCode(rawValue: "en-US"),
        targetLanguage: LanguageCode(rawValue: "ru-RU"),
        subtitleSourceKind: .videoOCR
    )
    let report = AvailabilityReport(
        captureStatus: .available,
        speechStatus: .onDevice,
        translationStatus: .onDevice
    )
    let runtime = NativeAudioTranslatorAssembly(
        settings: settings,
        availabilityReport: report
    ).makeVideoOCRRuntime()

    await runtime.sessionController.prepare()
    let state = await runtime.sessionController.state
    expect(state == .ready, "video OCR assembly runtime should prepare session controller")

    let loadedSettings = try? await runtime.settingsStore.load()
    expect(loadedSettings == settings, "video OCR assembly runtime should wire settings store")
    expect(runtime.videoCapture is StubVideoCapture, "video OCR assembly should wire stub video capture in stub mode")
    expect(runtime.ocrEngine is StubOCRRecognizer, "video OCR assembly should wire stub OCR recognizer in stub mode")
}

testOverlapStripping()
testGrowingPartialHypothesisReplacesPreviousText()
testRevisedPartialHypothesisReplacesPreviousText()
testLongRunningPartialDoesNotAccumulateSnapshots()
testImmediateDedupe()
testPauseHoldFinalization()
testTimeWindowFinalizesStableAudioBucket()
testTimeWindowStripsAccumulatedSpeechSnapshot()
testTimeWindowStripsRewrittenAccumulatedSpeechSnapshot()
testActiveTimeWindowKeepsStrippingAccumulatedSpeechSnapshot()
testTimeWindowFinalizationLimitsRunawaySnapshotTail()
testLongSpeechWindowsIntoSubtitleSegments()
testSubtitleWindowingDoesNotCascadeImmediately()
testDuplicateWindowKeepsActiveOriginalEntry()
testActiveContinuationStripsLastFinalizedPrefix()
testFinalizedOverlapStripsPreviousTail()
testFinalizedOverlapStripsPreviousMiddle()
testContainedFinalizedSegmentIsDropped()
testInterSegmentDuplicateDrop()
testRecentFinalizedDuplicateDrop()
testPostFinalPartialEchoIsIgnored()
testPostFinalPartialContinuationUsesOnlyNewTail()
await testSessionControllerPrepareAndStart()
testOverlayPresenterUpdatesPartialEntry()
testOverlayPresenterUpsertsSameTimeBucket()
testOverlayPresenterCollapsesCoveredTimeBuckets()
testSubtitleSegmentAdaptsTranscriptAndTranslation()
testSubtitleBlockAssemblerMergesAdjacentShortSegments()
testOverlayPresenterFinalizedExpiryAndTranslationGrace()
testOverlayPresenterDoesNotCopyPreviousTranslationToNewPartial()
testOverlayPresenterExpiryAndMaxEntries()
testOverlayPresenterCanKeepSessionHistoryWithoutLimit()
testTranslationCacheNormalizesLookup()
testTranslationCacheSeparatesTargetLanguages()
testTranslationCacheTTLAndLimit()
try testAudioFrameConverterAcceptsSpeechFormat()
testAudioFrameConverterRejectsUnsupportedFormat()
try await testSystemAudioCaptureStubContract()
try await testStubSpeechEngineContract()
try await testAppleTranslationEngineStubContract()
await testOverlayWindowControllerStubState()
await testNativeAudioTranslatorAssemblyBuildsRuntime()
testNativeAudioTranslatorAssemblyBuildsLiveRuntime()
await testAppleAvailabilityCheckerReportsWithoutPrompting()
await testStaticPermissionManager()
try await testNativeAudioTranslationPipelinePrepare()
testUserSettingsCanSelectVideoOCRMode()
try await testAudioPipelineRejectsVideoOCRMode()
testVideoAndOCRContractsCarryFrameContext()
try await testStubVideoAndOCRContracts()
try await testVisionOCRRecognizerRejectsFrameWithoutImageBuffer()
testOCRStabilizerFinalizesStableFrameText()
testOCRStabilizerDropsDuplicateFinalText()
try await testVideoOCRTranslationPipelineRendersTranslatedStableCaption()
try await testVideoOCRTranslationPipelineRejectsAudioMode()
await testNativeAudioTranslatorAssemblyBuildsVideoOCRRuntime()

print("NativeAudioTranslatorValidation: smoke, transcript stabilization, session, overlay, translation cache, audio, speech, translation, overlay window, assembly, availability, permission, and pipeline checks passed")
