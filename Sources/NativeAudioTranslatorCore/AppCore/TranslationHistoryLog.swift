import Foundation

public enum TranslationHistoryLog {
    public static let path = "/tmp/native-audio-translator-translation-history.log"

    public static func clear() {
        try? "".write(to: URL(fileURLWithPath: path), atomically: true, encoding: .utf8)
    }

    public static func upsert(
        sourceSegmentId: UUID,
        sourceTimeBucket: Int?,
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
            "kind=\(escape(kind))",
            "source=\(escape(source))",
            "translation=\(escape(translation))"
        ].joined(separator: "\n") + "\n"
        let url = URL(fileURLWithPath: path)
        let existing = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
        let text = records(from: existing)
            .filter { record in
                if let sourceTimeBucket {
                    return record.contains("\ntimeBucket=\(sourceTimeBucket)\n") == false
                }

                return record.contains("\nsegmentId=\(sourceSegmentId.uuidString)\n") == false
            }
            .joined() + record

        try? text.write(to: url, atomically: true, encoding: .utf8)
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
