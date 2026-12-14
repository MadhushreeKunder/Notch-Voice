import Foundation

/// Turns Jev's answers into effects. Pure code: all thresholds live here so they can be tuned
/// against replayed transcripts without touching the questions.
struct Policy {
    struct Thresholds {
        var appConfidence = 0.80      // target_app Choice confidence to consider launching
        var appNamed = 0.85           // app_named Noul
        var appInstant = 0.97         // launch on a single revision above this confidence
        var actionConfidence = 0.80   // action Choice confidence to act before speech ends
        var actionFinal = 0.50        // ...and once the speaker is done
        var requestComplete = 0.90    // request_complete Noul to act before speech ends
    }

    struct Commit: Equatable {
        let action: ActionID
        let content: String?
        let effect: Effect
    }

    struct Decision {
        var launches: [AppInfo] = []
        /// Run now if the transcript is final, otherwise after a short silence.
        var commit: Commit?
    }

    var thresholds = Thresholds()
    private(set) var launched: [String] = []
    private var steadyApp: String?
    private var committed: Commit?

    /// Fed back to Jev as state so later revisions know what already happened.
    var doneSoFar: [String] {
        launched.map { "opened \($0)" } + (committed.map { ["\($0.action.rawValue): \($0.content ?? "")"] } ?? [])
    }

    mutating func reset() {
        launched = []
        steadyApp = nil
        committed = nil
    }

    mutating func didCommit(_ commit: Commit) { committed = commit }

    mutating func evaluate(_ r: JevResponse, questions: QuestionSet, isFinal: Bool, catalog: AppCatalog) -> Decision {
        var decision = Decision()
        let t = thresholds
        let action = r.choice("action").flatMap { c in ActionID(rawValue: c.0).map { ($0, c.1) } }

        // 1. Launch the app early: it's harmless and reversible, so act on partial speech.
        var candidate: (AppInfo, Double)?
        if let (name, conf) = r.choice("target_app"), name != QuestionSet.none,
           let app = catalog.app(named: name), r.noul("app_named") >= t.appNamed {
            candidate = (app, conf)
        } else if let (id, conf) = action, let name = id.impliedApp, let app = catalog.app(named: name) {
            candidate = (app, conf)  // "take a note" never names Notes, but implies it
        }
        if let (app, conf) = candidate, conf >= t.appConfidence, !launched.contains(app.name) {
            if conf >= t.appInstant || steadyApp == app.name || isFinal {
                launched.append(app.name)
                decision.launches.append(app)
            }
            steadyApp = app.name
        } else {
            steadyApp = nil
        }

        // 2. The action itself. One action per utterance; content-bearing actions may be revised.
        guard let (id, conf) = action else { return decision }
        let confident = conf >= t.actionConfidence || (isFinal && conf >= t.actionFinal)
        let complete = isFinal || r.noul("request_complete") >= t.requestComplete
        if let done = committed, done.action != id { return decision }

        switch id {
        case .createNote, .addReminder:
            guard confident, complete,
                  let (picked, _) = r.choice("content"), questions.contentCandidates.contains(picked) else { break }
            let text = Self.clean(picked)
            guard !text.isEmpty, text != committed?.content else { break }
            let effect: Effect = switch (id, committed != nil) {
            case (.createNote, false): .createNote(text)
            case (.createNote, true): .updateNote(text)
            case (_, false): .addReminder(text)
            case (_, true): .updateReminder(text)
            }
            decision.commit = Commit(action: id, content: text, effect: effect)

        case .setVolume:
            guard confident, complete, committed == nil,
                  let (v, _) = r.choice("volume"), let setting = VolumeSetting(rawValue: v) else { break }
            decision.commit = Commit(action: id, content: v, effect: .setVolume(setting))

        case .justOpenApp:
            // Handled by the launch rule above; on the final pass, accept a less certain app.
            if isFinal, launched.isEmpty, let (name, c) = r.choice("target_app"), c >= t.actionFinal,
               let app = catalog.app(named: name) {
                launched.append(app.name)
                decision.launches.append(app)
            }

        case .openEnded:
            if isFinal, committed == nil, confident {
                decision.commit = Commit(action: id, content: nil, effect: .openEnded(questions.transcript))
            }

        case .notClearYet:
            if isFinal, committed == nil, launched.isEmpty {
                decision.commit = Commit(action: id, content: nil, effect: .notUnderstood)
            }
        }
        return decision
    }

    /// Tidies a transcript span for writing: trims connectors, quotes and stray punctuation.
    static func clean(_ span: String) -> String {
        var s = span.trimmingCharacters(in: .whitespacesAndNewlines)
        s = s.trimmingCharacters(in: CharacterSet(charactersIn: ":,;-\"'“”‘’ "))
        guard let first = s.first else { return "" }
        return first.uppercased() + s.dropFirst()
    }
}
