import Foundation

/// Builds the one speculative fan-out request sent to Jev for each transcript revision.
/// Every question is asked every time; the policy reads only the ones that matter.
struct QuestionSet {
    static let none = "none"

    let transcript: String
    let state: JSONValue
    let questions: [String: JevQuestion]
    /// Spans of the transcript offered as `content` options. Jev selects one; it never types the text.
    let contentCandidates: Set<String>

    init(transcript: String, isFinal: Bool, frontmostApp: String?, doneSoFar: [String], catalog: AppCatalog) {
        self.transcript = transcript
        state = [
            "transcript": .string(transcript),
            "speaker_has_finished_talking": .bool(isFinal),
            "frontmost_app": .string(frontmostApp ?? "unknown"),
            "already_done_for_this_request": .array(doneSoFar.map(JSONValue.string)),
        ]

        var apps: [String: JSONValue] = [:]
        for app in catalog.apps { apps[app.name] = .string("The \(app.name) app") }
        apps[Self.none] = "The speaker has not asked for any particular application"

        var actions: [String: JSONValue] = [:]
        for action in ActionID.allCases { actions[action.rawValue] = action.criteria }

        var volume: [String: JSONValue] = [:]
        for v in VolumeSetting.allCases { volume[v.rawValue] = v.criteria }
        volume[Self.none] = "No volume change is requested"

        contentCandidates = Self.suffixCandidates(of: transcript)
        var content: [String: JSONValue] = [:]
        for text in contentCandidates { content[text] = "This exact text" }
        content[Self.none] = "The speaker has not yet said any text to write down"

        let note = "The transcript is live speech that may be cut off mid-sentence."
        questions = [
            "target_app": .choice(
                .string("Which application does the speaker want opened, brought to the front, or used? \(note)"),
                apps),
            "app_named": .noul(
                .string("Has the speaker already said which application they want, even if the sentence is still going? \(note)"),
                yes: "The wanted application is already clear from what has been said",
                no: "No application has been clearly asked for yet"),
            "action": .choice(
                .string("What does the speaker want the computer to do? \(note)"),
                actions),
            "request_complete": .noul(
                .string("Has the speaker finished giving every detail needed to carry out the request? A transcript that stops mid-phrase, or on a word like 'and', 'that says', 'called', or 'to', is not finished."),
                yes: "Everything needed has been said",
                no: "More details are still coming or missing"),
            "content": .choice(
                .string("Which option is exactly the text the speaker wants written into the note or reminder — only the content itself, without command words like 'create a note that says' or 'remind me to'?"),
                content),
            "volume": .choice(
                .string("If the speaker wants the sound volume changed, how?"),
                volume),
        ]
    }

    /// Each option is the transcript from some word to the end. Dictated content almost always runs
    /// to the end of the utterance, so the start word is the only thing Jev has to pick.
    static func suffixCandidates(of transcript: String) -> Set<String> {
        let words = transcript.split(whereSeparator: \.isWhitespace).map(String.init)
        return Set(words.indices.suffix(AppCatalog.maxApps).map { words[$0...].joined(separator: " ") })
    }
}
