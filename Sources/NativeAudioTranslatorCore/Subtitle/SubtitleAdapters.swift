import Foundation

public extension SubtitleSegment {
    init(transcript: TranscriptSegment, sourceKind: SubtitleSourceKind = .audioSpeech) {
        self.init(
            id: transcript.id,
            sourceKind: sourceKind,
            sourceText: transcript.sourceText,
            startedAt: transcript.startedAt,
            finalizedAt: transcript.finalizedAt,
            timeBucket: transcript.timeBucket,
            coveredTimeBuckets: transcript.coveredTimeBuckets,
            sourceLanguage: transcript.language,
            status: SubtitleSegmentStatus(transcript.status)
        )
    }

    init(transcript: TranscriptSegment, translation: TranslationSegment, sourceKind: SubtitleSourceKind = .audioSpeech) {
        self.init(
            id: transcript.id,
            sourceKind: sourceKind,
            sourceText: transcript.sourceText,
            translatedText: translation.translatedText,
            startedAt: transcript.startedAt,
            finalizedAt: transcript.finalizedAt,
            timeBucket: transcript.timeBucket ?? translation.sourceTimeBucket,
            coveredTimeBuckets: transcript.coveredTimeBuckets.isEmpty ? translation.coveredTimeBuckets : transcript.coveredTimeBuckets,
            sourceLanguage: transcript.language,
            targetLanguage: translation.targetLanguage,
            status: .translated
        )
    }
}

public extension SubtitleSegmentStatus {
    init(_ transcriptStatus: TranscriptSegmentStatus) {
        switch transcriptStatus {
        case .stabilizing:
            self = .stabilizing
        case .finalized:
            self = .finalized
        case .translated:
            self = .translated
        case .expired:
            self = .expired
        default:
            self = .partial
        }
    }
}

public extension TranscriptSegment {
    init(subtitle: SubtitleSegment) {
        self.init(
            id: subtitle.id,
            sourceText: subtitle.sourceText,
            startedAt: subtitle.startedAt,
            finalizedAt: subtitle.finalizedAt,
            timeBucket: subtitle.timeBucket,
            coveredTimeBuckets: subtitle.coveredTimeBuckets,
            language: subtitle.sourceLanguage,
            status: TranscriptSegmentStatus(subtitle.status)
        )
    }
}

public extension TranscriptSegmentStatus {
    init(_ subtitleStatus: SubtitleSegmentStatus) {
        switch subtitleStatus {
        case .stabilizing:
            self = .stabilizing
        case .finalized:
            self = .finalized
        case .translated:
            self = .translated
        case .expired:
            self = .expired
        default:
            self = .partial
        }
    }
}
