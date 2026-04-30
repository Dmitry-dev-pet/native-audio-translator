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

func testInterSegmentDuplicateDrop() {
    var stabilizer = TranscriptStabilizer()
    _ = stabilizer.accept(.speechFinal(chunk("hello world", status: .final, timestamp: Date(timeIntervalSince1970: 1))))

    let duplicate = stabilizer.accept(.speechFinal(chunk("hello world", status: .final, timestamp: Date(timeIntervalSince1970: 2))))
    expect(duplicate == [.segmentDropped(reason: .duplicate)], "duplicate finalized segment should be dropped")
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

testOverlapStripping()
testImmediateDedupe()
testPauseHoldFinalization()
testInterSegmentDuplicateDrop()
await testSessionControllerPrepareAndStart()

print("NativeAudioTranslatorValidation: smoke, transcript stabilization, and session checks passed")
