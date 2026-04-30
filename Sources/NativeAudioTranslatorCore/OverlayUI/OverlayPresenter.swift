import Foundation

public struct OverlayPresenter: OverlayPresenting {
    public var config: OverlayPresentationConfig

    private var entries: [OverlayEntry]
    private var lastTranslation: String?

    public init(
        config: OverlayPresentationConfig = OverlayPresentationConfig(),
        entries: [OverlayEntry] = [],
        lastTranslation: String? = nil
    ) {
        self.config = config
        self.entries = entries
        self.lastTranslation = lastTranslation
    }

    public mutating func accept(_ event: OverlayInputEvent) -> [OverlayEntry] {
        switch event {
        case let .transcriptUpdated(segment):
            upsertEntry(for: segment, state: displayState(for: segment), expiresAt: nil)
        case let .transcriptFinalized(segment):
            let finalizedAt = segment.finalizedAt ?? segment.startedAt
            upsertEntry(
                for: segment,
                state: .finalized,
                expiresAt: finalizedAt.addingMilliseconds(config.subtitleExpiryMs)
            )
        case let .translationCompleted(translation, source):
            upsertTranslation(translation, source: source)
        case let .warning(message):
            appendWarning(message)
        }

        trimToVisibleLimit()
        return entries
    }

    public mutating func expire(now: Date) -> [OverlayEntry] {
        entries.removeAll { entry in
            guard let expiresAt = entry.expiresAt else {
                return false
            }

            return expiresAt <= now
        }

        return entries
    }

    private mutating func upsertEntry(
        for segment: TranscriptSegment,
        state: OverlayDisplayState,
        expiresAt: Date?
    ) {
        let now = segment.finalizedAt ?? segment.startedAt
        let existingIndex = indexForSegment(segment)

        if let existingIndex {
            var entry = entries[existingIndex]
            entry.source = segment.sourceText
            entry.timeBucket = segment.timeBucket
            entry.displayState = state
            entry.updatedAt = now
            entry.expiresAt = expiresAt ?? entry.expiresAt
            entries[existingIndex] = entry
        } else {
            entries.append(OverlayEntry(
                id: segment.id,
                source: segment.sourceText,
                translation: nil,
                timeBucket: segment.timeBucket,
                displayState: state,
                createdAt: segment.startedAt,
                updatedAt: now,
                expiresAt: expiresAt
            ))
        }
    }

    private mutating func upsertTranslation(_ translation: TranslationSegment, source: TranscriptSegment) {
        let baseExpiry = source.finalizedAt?
            .addingMilliseconds(config.subtitleExpiryMs)
            .addingMilliseconds(config.translationGraceMs)
        let existingIndex = indexForTranslation(translation, source: source)

        if let existingIndex {
            var entry = entries[existingIndex]
            entry.source = source.sourceText
            entry.timeBucket = source.timeBucket ?? translation.sourceTimeBucket
            entry.translation = translation.translatedText
            entry.displayState = .translated
            entry.updatedAt = translation.createdAt
            entry.expiresAt = maxDate(entry.expiresAt, baseExpiry)
            entries[existingIndex] = entry
        } else {
            entries.append(OverlayEntry(
                id: translation.sourceSegmentId,
                source: source.sourceText,
                translation: translation.translatedText,
                timeBucket: source.timeBucket ?? translation.sourceTimeBucket,
                displayState: .translated,
                createdAt: source.startedAt,
                updatedAt: translation.createdAt,
                expiresAt: baseExpiry
            ))
        }

        lastTranslation = translation.translatedText
    }

    private func indexForSegment(_ segment: TranscriptSegment) -> Int? {
        if let timeBucket = segment.timeBucket,
           let index = entries.firstIndex(where: { $0.timeBucket == timeBucket }) {
            return index
        }

        return entries.firstIndex { $0.id == segment.id }
    }

    private func indexForTranslation(_ translation: TranslationSegment, source: TranscriptSegment) -> Int? {
        if let timeBucket = source.timeBucket ?? translation.sourceTimeBucket,
           let index = entries.firstIndex(where: { $0.timeBucket == timeBucket }) {
            return index
        }

        return entries.firstIndex { $0.id == translation.sourceSegmentId }
    }

    private mutating func appendWarning(_ message: String) {
        let now = Date()
        entries.append(OverlayEntry(
            source: message,
            displayState: .warning,
            createdAt: now,
            updatedAt: now,
            expiresAt: now.addingMilliseconds(config.subtitleExpiryMs)
        ))
    }

    private mutating func trimToVisibleLimit() {
        guard config.maxVisibleEntries > 0 else {
            return
        }

        if entries.count > config.maxVisibleEntries {
            entries.removeFirst(entries.count - config.maxVisibleEntries)
        }
    }

    private func displayState(for segment: TranscriptSegment) -> OverlayDisplayState {
        switch segment.status {
        case .stabilizing:
            return .stabilizing
        case .finalized:
            return .finalized
        case .translated:
            return .translated
        case .expired:
            return .expired
        default:
            return .partial
        }
    }

    private func maxDate(_ lhs: Date?, _ rhs: Date?) -> Date? {
        switch (lhs, rhs) {
        case let (lhs?, rhs?):
            return max(lhs, rhs)
        case let (lhs?, nil):
            return lhs
        case let (nil, rhs?):
            return rhs
        case (nil, nil):
            return nil
        }
    }
}

private extension Date {
    func addingMilliseconds(_ milliseconds: Int) -> Date {
        addingTimeInterval(Double(milliseconds) / 1_000)
    }
}
