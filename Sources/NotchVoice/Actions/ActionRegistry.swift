import Foundation

/// The things the app knows how to do. Jev picks one of these per utterance; code executes it.
enum ActionID: String, CaseIterable, Sendable {
    case justOpenApp = "just_open_app"
    case createNote = "create_note"
    case addReminder = "add_reminder"
    case setVolume = "set_volume"
    case openEnded = "open_ended_task"
    case notClearYet = "not_clear_yet"

    /// Option description for the `action` Choice (structured to separate look-alike options).
    var criteria: JSONValue {
        switch self {
        case .justOpenApp:
            return ["what": "Only open, launch, or switch to an application; nothing else is asked of it",
                    "examples": ["open safari", "can you bring up spotify", "switch to messages"]]
        case .createNote:
            return ["what": "Write new text into a note in the Notes app",
                    "not_for": "Reminders or to-dos with a due time; only opening Notes without dictating content",
                    "examples": ["open notes and create a note that says buy milk",
                                 "take a note: call the dentist tomorrow"]]
        case .addReminder:
            return ["what": "Add a reminder or to-do item in the Reminders app",
                    "not_for": "Writing a note",
                    "examples": ["remind me to water the plants", "add pick up laundry to my reminders"]]
        case .setVolume:
            return ["what": "Change or mute the computer's sound volume",
                    "examples": ["turn the volume down", "mute", "set volume to half"]]
        case .openEnded:
            return ["what": "Any other computer task: something that needs several steps, text to be composed or written by the assistant, or an app action not listed here",
                    "examples": ["write a poem about cats in notes", "find the cheapest flight to tokyo",
                                 "reply to the last email from sam"]]
        case .notClearYet:
            return ["what": "The speaker has not said enough yet to tell what they want done, or is not asking the computer to do anything",
                    "examples": ["can you", "hey so um", "what's a good note taking app"]]
        }
    }

    /// Actions whose content is dictated text copied from the transcript.
    var takesContent: Bool { self == .createNote || self == .addReminder }

    /// App that must be in front for this action; launched early when Jev is confident.
    var impliedApp: String? {
        switch self {
        case .createNote: return "Notes"
        case .addReminder: return "Reminders"
        default: return nil
        }
    }
}

enum VolumeSetting: String, CaseIterable, Sendable {
    case mute, unmute, up, down, low, half, high, max

    var criteria: JSONValue {
        switch self {
        case .mute: return "Mute the sound"
        case .unmute: return "Unmute the sound"
        case .up: return "Make it louder by a step"
        case .down: return "Make it quieter by a step"
        case .low: return "Set it to a low level (about a quarter)"
        case .half: return "Set it to about half"
        case .high: return "Set it to a high level (about three quarters)"
        case .max: return "Set it to full volume"
        }
    }
}

/// A side effect decided by the policy and carried out by an `Executor`.
enum Effect: Equatable, Sendable, CustomStringConvertible {
    case launch(AppInfo)
    case createNote(String)
    case updateNote(String)
    case addReminder(String)
    case updateReminder(String)
    case setVolume(VolumeSetting)
    case openEnded(String)
    case notUnderstood

    var description: String {
        switch self {
        case .launch(let app): return "launch(\(app.name))"
        case .createNote(let t): return "createNote(\"\(t)\")"
        case .updateNote(let t): return "updateNote(\"\(t)\")"
        case .addReminder(let t): return "addReminder(\"\(t)\")"
        case .updateReminder(let t): return "updateReminder(\"\(t)\")"
        case .setVolume(let v): return "setVolume(\(v.rawValue))"
        case .openEnded(let t): return "openEnded(\"\(t)\")"
        case .notUnderstood: return "notUnderstood"
        }
    }
}

@MainActor protocol Executor: AnyObject {
    /// Called at the start of each utterance so per-utterance handles (note id, reminder id) reset.
    func reset()
    /// Performs the effect and returns a short status for the pill ("Opened Notes").
    func perform(_ effect: Effect) async -> String
}

/// Replay/test executor: records effects without touching the system.
@MainActor final class DryRunExecutor: Executor {
    private(set) var performed: [Effect] = []
    func reset() { performed = [] }
    func perform(_ effect: Effect) async -> String {
        performed.append(effect)
        return "dry-run \(effect)"
    }
}
