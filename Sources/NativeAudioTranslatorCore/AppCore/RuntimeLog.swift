import Foundation

public enum RuntimeLog {
    public static let path = "/tmp/native-audio-translator-app-runtime.log"

    public static func append(_ message: String) {
        let formatter = ISO8601DateFormatter()
        let line = "\(formatter.string(from: Date())) \(message)\n"
        let url = URL(fileURLWithPath: path)

        if let data = line.data(using: .utf8), FileManager.default.fileExists(atPath: url.path) {
            if let handle = try? FileHandle(forWritingTo: url) {
                _ = try? handle.seekToEnd()
                try? handle.write(contentsOf: data)
                try? handle.close()
            }
        } else {
            try? line.write(to: url, atomically: true, encoding: .utf8)
        }
    }
}
