import Foundation

/// Plain-text log at ~/Library/Logs/NotchVoice.log (and stdout) for tuning thresholds.
enum Log {
    static let url = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Logs/NotchVoice.log")

    private static let queue = DispatchQueue(label: "NotchVoice.log")
    private static let stamp: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss.SSS"
        return f
    }()

    static func write(_ line: String) {
        let text = "\(stamp.string(from: Date())) \(line)\n"
        print(text, terminator: "")
        queue.async {
            if let handle = try? FileHandle(forWritingTo: url) {
                handle.seekToEndOfFile()
                handle.write(Data(text.utf8))
                try? handle.close()
            } else {
                try? Data(text.utf8).write(to: url)
            }
        }
    }

    static func jev(_ r: JevResponse, questions: QuestionSet, version: Int, isFinal: Bool, elapsed: Duration) {
        func c(_ id: String) -> String {
            guard let (choice, conf) = r.choice(id) else { return "-" }
            return "\(choice.prefix(40))@\(String(format: "%.2f", conf))"
        }
        func n(_ id: String) -> String { String(format: "%.2f", r.noul(id)) }
        let ms = Int(elapsed.components.attoseconds / 1_000_000_000_000_000) + Int(elapsed.components.seconds) * 1000
        write("""
            jev v\(version)\(isFinal ? " FINAL" : "") \(ms)ms tokens=\(r.usage?.input_tokens ?? 0) \
            "\(questions.transcript)" → app=\(c("target_app")) named=\(n("app_named")) \
            action=\(c("action")) complete=\(n("request_complete")) content=\(c("content")) volume=\(c("volume"))
            """)
    }
}
