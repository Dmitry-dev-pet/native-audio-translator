import Foundation

enum TextNormalization {
    static func normalized(_ value: String) -> String {
        value
            .lowercased()
            .split(whereSeparator: { $0.isWhitespace })
            .joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func similarity(_ lhs: String, _ rhs: String) -> Double {
        guard lhs.isEmpty == false || rhs.isEmpty == false else {
            return 1.0
        }

        let maxLength = max(lhs.count, rhs.count)
        guard maxLength > 0 else {
            return 1.0
        }

        let distance = levenshtein(lhs, rhs)
        return 1.0 - Double(distance) / Double(maxLength)
    }

    private static func levenshtein(_ lhs: String, _ rhs: String) -> Int {
        let lhs = Array(lhs)
        let rhs = Array(rhs)

        if lhs.isEmpty {
            return rhs.count
        }

        if rhs.isEmpty {
            return lhs.count
        }

        var previous = Array(0...rhs.count)
        var current = Array(repeating: 0, count: rhs.count + 1)

        for lhsIndex in 1...lhs.count {
            current[0] = lhsIndex

            for rhsIndex in 1...rhs.count {
                let cost = lhs[lhsIndex - 1] == rhs[rhsIndex - 1] ? 0 : 1
                current[rhsIndex] = min(
                    previous[rhsIndex] + 1,
                    current[rhsIndex - 1] + 1,
                    previous[rhsIndex - 1] + cost
                )
            }

            swap(&previous, &current)
        }

        return previous[rhs.count]
    }
}
