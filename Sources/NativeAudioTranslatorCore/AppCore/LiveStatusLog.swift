import Foundation

public enum LiveStatusLog {
    public static let path = "/tmp/native-audio-translator-live-status.log"

    public static func write(
        state: OverlayDisplayState,
        source: String,
        translation: String? = nil
    ) {
        let formatter = ISO8601DateFormatter()
        let lines = [
            "updatedAt=\(formatter.string(from: Date()))",
            "state=\(state.rawValue)",
            "source=\(escape(source))",
            "translation=\(escape(translation ?? ""))"
        ]
        let text = lines.joined(separator: "\n") + "\n"
        try? text.write(to: URL(fileURLWithPath: path), atomically: true, encoding: .utf8)
    }

    public static func clear() {
        try? "".write(to: URL(fileURLWithPath: path), atomically: true, encoding: .utf8)
    }

    private static func escape(_ value: String) -> String {
        value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\n", with: "\\n")
    }
}
