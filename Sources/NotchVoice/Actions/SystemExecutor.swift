import AppKit

/// Carries out effects on this Mac: NSWorkspace for launching, AppleScript for Notes/Reminders/volume.
@MainActor final class SystemExecutor: Executor {
    private var noteID: String?
    private var reminderID: String?

    func reset() {
        noteID = nil
        reminderID = nil
    }

    func perform(_ effect: Effect) async -> String {
        do {
            switch effect {
            case .launch(let app):
                let config = NSWorkspace.OpenConfiguration()
                config.activates = true
                _ = try await NSWorkspace.shared.openApplication(at: app.url, configuration: config)
                return "Opened \(app.name)"

            case .createNote(let text):
                noteID = try await AppleScript.run("""
                    tell application "Notes"
                        activate
                        try
                            set n to make new note at default folder of default account with properties {body:\(AppleScript.quote(text))}
                        on error
                            set n to make new note with properties {body:\(AppleScript.quote(text))}
                        end try
                        show n
                        return id of n
                    end tell
                    """)
                return "Created note"

            case .updateNote(let text):
                guard let id = noteID else { return await perform(.createNote(text)) }
                _ = try await AppleScript.run("""
                    tell application "Notes" to set body of note id \(AppleScript.quote(id)) to \(AppleScript.quote(text))
                    """)
                return "Updated note"

            case .addReminder(let text):
                reminderID = try await AppleScript.run("""
                    tell application "Reminders"
                        set r to make new reminder with properties {name:\(AppleScript.quote(text))}
                        return id of r
                    end tell
                    """)
                return "Added reminder"

            case .updateReminder(let text):
                guard let id = reminderID else { return await perform(.addReminder(text)) }
                _ = try await AppleScript.run("""
                    tell application "Reminders" to set name of reminder id \(AppleScript.quote(id)) to \(AppleScript.quote(text))
                    """)
                return "Updated reminder"

            case .setVolume(let setting):
                let script: String
                switch setting {
                case .mute: script = "set volume output muted true"
                case .unmute: script = "set volume output muted false"
                case .up: script = "set volume output volume ((output volume of (get volume settings)) + 12) without output muted"
                case .down: script = "set volume output volume ((output volume of (get volume settings)) - 12)"
                case .low: script = "set volume output volume 25 without output muted"
                case .half: script = "set volume output volume 50 without output muted"
                case .high: script = "set volume output volume 75 without output muted"
                case .max: script = "set volume output volume 100 without output muted"
                }
                _ = try await AppleScript.run(script)
                return "Volume: \(setting.rawValue)"

            case .openEnded:
                // Phase 3: hand the transcript to Claude computer use.
                return "Can't do that yet"

            case .notUnderstood:
                return "Didn't catch that"
            }
        } catch {
            Log.write("effect \(effect) failed: \(error.localizedDescription)")
            return "Failed: \(error.localizedDescription)"
        }
    }
}

enum AppleScript {
    struct Failure: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    static func quote(_ s: String) -> String {
        "\"" + s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }

    /// Runs via osascript off the main thread so a slow-launching app never freezes the pill.
    /// Automation permission is attributed to NotchVoice as the responsible process.
    static func run(_ source: String) async throws -> String {
        try await withCheckedThrowingContinuation { cont in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            process.arguments = ["-e", source]
            let out = Pipe(), err = Pipe()
            process.standardOutput = out
            process.standardError = err
            process.terminationHandler = { p in
                let stdout = String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if p.terminationStatus == 0 {
                    cont.resume(returning: stdout)
                } else {
                    let stderr = String(decoding: err.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
                    cont.resume(throwing: Failure(message: stderr.trimmingCharacters(in: .whitespacesAndNewlines)))
                }
            }
            do { try process.run() } catch { cont.resume(throwing: error) }
        }
    }
}
