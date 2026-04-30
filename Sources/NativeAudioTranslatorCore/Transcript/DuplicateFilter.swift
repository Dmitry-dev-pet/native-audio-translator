public struct DuplicateFilter: Sendable {
    public var similarityThreshold: Double
    public var tinyLengthDelta: Int

    public init(
        similarityThreshold: Double,
        tinyLengthDelta: Int
    ) {
        self.similarityThreshold = similarityThreshold
        self.tinyLengthDelta = tinyLengthDelta
    }

    public func removeImmediateRepeatedWords(in text: String) -> String {
        var words = text.split(separator: " ").map(String.init)
        var index = 0

        while index < words.count {
            var removed = false
            let maxRepeatSize = min(3, (words.count - index) / 2)

            guard maxRepeatSize > 0 else {
                index += 1
                continue
            }

            for size in stride(from: maxRepeatSize, through: 1, by: -1) {
                let left = words[index..<index + size].map(TextNormalization.normalized)
                let right = words[index + size..<index + size * 2].map(TextNormalization.normalized)

                if left == right {
                    words.removeSubrange(index + size..<index + size * 2)
                    removed = true
                    break
                }
            }

            if removed == false {
                index += 1
            }
        }

        return words.joined(separator: " ")
    }

    public func isDuplicate(_ text: String, of previousText: String) -> Bool {
        let current = TextNormalization.normalized(text)
        let previous = TextNormalization.normalized(previousText)
        let lengthDelta = abs(current.count - previous.count)

        guard lengthDelta <= tinyLengthDelta else {
            return false
        }

        return TextNormalization.similarity(current, previous) >= similarityThreshold
    }
}
