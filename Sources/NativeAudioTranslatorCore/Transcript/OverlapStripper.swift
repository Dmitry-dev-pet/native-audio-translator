import Foundation

public struct OverlapStripper: Sendable {
    public init() {}

    public func preparePartialText(current: String, incoming: String) -> String {
        let incomingTrimmed = incoming.trimmingCharacters(in: .whitespacesAndNewlines)
        let currentNormalized = TextNormalization.normalized(current)
        let incomingNormalized = TextNormalization.normalized(incomingTrimmed)

        // Apple Speech partials are usually full hypothesis snapshots, not deltas.
        // If the new hypothesis extends the current one, prefer it as the source of truth.
        if currentNormalized.isEmpty || incomingNormalized.hasPrefix(currentNormalized) {
            return incomingTrimmed
        }

        if TextNormalization.similarity(currentNormalized, incomingNormalized) >= 0.55 {
            return incomingTrimmed
        }

        let stripped = stripOverlap(current: current, incoming: incoming)
        let joined: String

        if current.isEmpty || stripped.isEmpty {
            joined = current + stripped
        } else if stripped.first?.isPunctuation == true {
            joined = current + stripped
        } else {
            joined = current + " " + stripped
        }

        return joined
    }

    public func reconcile(current: String, final: String) -> String {
        let finalNormalized = TextNormalization.normalized(final)
        guard finalNormalized.isEmpty == false else {
            return current
        }

        if TextNormalization.similarity(TextNormalization.normalized(current), finalNormalized) >= 0.70 {
            return final
        }

        return preparePartialText(current: current, incoming: final)
    }

    public func prepareContinuationText(previous: String, incoming: String) -> String {
        stripOverlap(current: previous, incoming: incoming)
    }

    private func stripOverlap(current: String, incoming: String) -> String {
        let currentNormalized = TextNormalization.normalized(current)
        let incomingNormalized = TextNormalization.normalized(incoming)

        guard currentNormalized.isEmpty == false, incomingNormalized.isEmpty == false else {
            return incoming.trimmingCharacters(in: .whitespacesAndNewlines)
        }

        if currentNormalized == incomingNormalized || currentNormalized.hasSuffix(incomingNormalized) {
            return ""
        }

        if incomingNormalized.hasPrefix(currentNormalized) {
            return String(incoming.dropFirst(prefixLength(in: incoming, matchingNormalizedPrefix: currentNormalized)))
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }

        let currentWords = currentNormalized.split(separator: " ").map(String.init)
        let incomingWords = incomingNormalized.split(separator: " ").map(String.init)
        let maxOverlap = min(currentWords.count, incomingWords.count)

        for overlapSize in stride(from: maxOverlap, through: 1, by: -1) {
            let currentSuffix = Array(currentWords.suffix(overlapSize))
            let incomingPrefix = Array(incomingWords.prefix(overlapSize))

            if currentSuffix == incomingPrefix {
                return incomingWords.dropFirst(overlapSize).joined(separator: " ")
            }
        }

        return incoming.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func prefixLength(in original: String, matchingNormalizedPrefix normalizedPrefix: String) -> Int {
        var normalizedSoFar = ""

        for index in original.indices {
            normalizedSoFar = TextNormalization.normalized(String(original[...index]))
            if normalizedSoFar == normalizedPrefix {
                return original.distance(from: original.startIndex, to: original.index(after: index))
            }
        }

        return 0
    }
}
