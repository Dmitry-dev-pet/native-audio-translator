import Foundation

public enum TranslationHistoryLog {
    public static let path = "/tmp/native-audio-translator-translation-history.log"

    public static func clear() {
        try? "".write(to: URL(fileURLWithPath: path), atomically: true, encoding: .utf8)
    }

    public static func upsert(
        sourceSegmentId: UUID,
        sourceTimeBucket: Int?,
        coveredTimeBuckets: [Int],
        source: String,
        translation: String,
        kind: String
    ) {
        let formatter = ISO8601DateFormatter()
        let record = [
            "---",
            "createdAt=\(formatter.string(from: Date()))",
            "segmentId=\(sourceSegmentId.uuidString)",
            "timeBucket=\(sourceTimeBucket.map(String.init) ?? "")",
            "coveredTimeBuckets=\(coveredTimeBuckets.map(String.init).joined(separator: ","))",
            "kind=\(escape(kind))",
            "source=\(escape(source))",
            "translation=\(escape(translation))"
        ].joined(separator: "\n") + "\n"
        let url = URL(fileURLWithPath: path)
        let existing = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
        let covered = Set(coveredTimeBuckets.isEmpty ? sourceTimeBucket.map { [$0] } ?? [] : coveredTimeBuckets)
        let text = records(from: existing)
            .filter { record in
                if covered.isEmpty == false {
                    return recordOverlaps(record, coveredTimeBuckets: covered) == false
                }

                return record.contains("\nsegmentId=\(sourceSegmentId.uuidString)\n") == false
            }
            .joined() + record

        try? text.write(to: url, atomically: true, encoding: .utf8)
    }

    private static func recordOverlaps(_ record: String, coveredTimeBuckets: Set<Int>) -> Bool {
        if let timeBucket = field("timeBucket", in: record).flatMap(Int.init),
           coveredTimeBuckets.contains(timeBucket) {
            return true
        }

        let recordCoveredBuckets = field("coveredTimeBuckets", in: record)?
            .split(separator: ",")
            .compactMap { Int($0) } ?? []

        return recordCoveredBuckets.contains { coveredTimeBuckets.contains($0) }
    }

    private static func field(_ name: String, in record: String) -> String? {
        let prefix = "\(name)="
        return record
            .split(separator: "\n", omittingEmptySubsequences: false)
            .first { $0.hasPrefix(prefix) }
            .map { String($0.dropFirst(prefix.count)) }
    }

    private static func records(from text: String) -> [String] {
        text
            .components(separatedBy: "\n---\n")
            .map { block in
                var record = block
                if record.hasPrefix("---\n") == false {
                    record = "---\n" + record
                }
                if record.hasSuffix("\n") == false {
                    record += "\n"
                }
                return record
            }
            .filter { record in
                record.trimmingCharacters(in: .whitespacesAndNewlines) != "---"
            }
    }

    private static func escape(_ value: String) -> String {
        value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\n", with: "\\n")
    }
}
