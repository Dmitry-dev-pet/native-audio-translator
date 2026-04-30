import Foundation

public enum TranslationHistoryLog {
    public static let path = "/tmp/native-audio-translator-translation-history.log"

    public static func clear() {
        try? "".write(to: URL(fileURLWithPath: path), atomically: true, encoding: .utf8)
    }

    public static func append(
        source: String,
        translation: String,
        kind: String
    ) {
        let formatter = ISO8601DateFormatter()
        let lines = [
            "---",
            "createdAt=\(formatter.string(from: Date()))",
            "kind=\(escape(kind))",
            "source=\(escape(source))",
            "translation=\(escape(translation))"
        ]
        let text = lines.joined(separator: "\n") + "\n"
        let url = URL(fileURLWithPath: path)

        if let data = text.data(using: .utf8), FileManager.default.fileExists(atPath: url.path) {
            if let handle = try? FileHandle(forWritingTo: url) {
                _ = try? handle.seekToEnd()
                try? handle.write(contentsOf: data)
                try? handle.close()
            }
        } else {
            try? text.write(to: url, atomically: true, encoding: .utf8)
        }
    }

    private static func escape(_ value: String) -> String {
        value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\n", with: "\\n")
    }
}
