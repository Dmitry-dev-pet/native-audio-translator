import Foundation

public struct SubtitleBlockAssembler: Sendable {
    public var config: SubtitleBlockAssemblerConfig

    public init(config: SubtitleBlockAssemblerConfig = SubtitleBlockAssemblerConfig()) {
        self.config = config
    }

    public func mergedBlock(first: SubtitleSegment, second: SubtitleSegment) -> SubtitleSegment? {
        let firstBuckets = coverage(for: first)
        let secondBuckets = coverage(for: second)

        guard let firstLastBucket = firstBuckets.last,
              let secondFirstBucket = secondBuckets.first,
              secondFirstBucket == firstLastBucket + 1
        else {
            return nil
        }

        let secondText = trimOverlap(second.sourceText, previous: first.sourceText)
        let combinedText = [first.sourceText, secondText]
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { $0.isEmpty == false }
            .joined(separator: " ")

        guard combinedText.isEmpty == false,
              combinedText.count <= config.maxMergedCharacters,
              wordCount(in: combinedText) <= config.maxMergedWords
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

    public func isMergeCandidate(_ segment: SubtitleSegment) -> Bool {
        coverage(for: segment).count == 1
            && segment.sourceText.count <= config.maxCandidateCharacters
            && wordCount(in: segment.sourceText) <= config.maxCandidateWords
    }

    public func coverage(for segment: SubtitleSegment) -> [Int] {
        if segment.coveredTimeBuckets.isEmpty == false {
            return segment.coveredTimeBuckets
        }

        return segment.timeBucket.map { [$0] } ?? []
    }

    private func trimOverlap(_ text: String, previous: String) -> String {
        let words = text.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        let previousWords = previous.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        let normalizedPrevious = previousWords.map(normalize)
        let maxOverlap = min(words.count, previousWords.count, config.maxOverlapWords)

        guard maxOverlap > 0 else {
            return text
        }

        for overlapSize in stride(from: maxOverlap, through: 2, by: -1) {
            let currentHead = words.prefix(overlapSize).map(normalize)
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

    private func normalize(_ text: String) -> String {
        text
            .lowercased()
            .split(whereSeparator: { $0.isWhitespace })
            .joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

public struct SubtitleBlockAssemblerConfig: Equatable, Sendable {
    public var maxMergedCharacters: Int
    public var maxMergedWords: Int
    public var maxCandidateCharacters: Int
    public var maxCandidateWords: Int
    public var maxOverlapWords: Int

    public init(
        maxMergedCharacters: Int = 220,
        maxMergedWords: Int = 36,
        maxCandidateCharacters: Int = 160,
        maxCandidateWords: Int = 26,
        maxOverlapWords: Int = 12
    ) {
        self.maxMergedCharacters = maxMergedCharacters
        self.maxMergedWords = maxMergedWords
        self.maxCandidateCharacters = maxCandidateCharacters
        self.maxCandidateWords = maxCandidateWords
        self.maxOverlapWords = maxOverlapWords
    }
}
