import AppKit

/// Sends each transcript revision to Jev (debounced, latest-wins), runs the policy on the answers,
/// and fires effects: app launches immediately, actions after a short silence or at end of speech.
@MainActor final class CommandPlanner {
    var onStatus: (String) -> Void = { _ in }
    /// Called once the final transcript has been handled.
    var onDone: () -> Void = {}

    private let jev: JevClient
    private let catalog: AppCatalog
    private let executor: Executor
    private var policy = Policy()

    private let debounceDelay = Duration.milliseconds(120)
    private let silenceDelay = Duration.milliseconds(500)
    private let maxInFlight = 2

    private var utterance = 0
    private var version = 0
    private var appliedVersion = 0
    private var inFlight = 0
    private var queued: String?
    private var lastText = ""
    private var debounce: Task<Void, Never>?
    private var silenceCommit: Task<Void, Never>?

    init(jev: JevClient, catalog: AppCatalog, executor: Executor) {
        self.jev = jev
        self.catalog = catalog
        self.executor = executor
    }

    func begin() {
        cancel()
        version = 0
        appliedVersion = 0
        queued = nil
        lastText = ""
        policy.reset()
        executor.reset()
    }

    func cancel() {
        utterance += 1
        debounce?.cancel()
        silenceCommit?.cancel()
    }

    func update(_ text: String, isFinal: Bool) {
        guard text != lastText || isFinal else { return }
        lastText = text
        silenceCommit?.cancel()  // still talking: whatever was about to commit may be incomplete
        debounce?.cancel()
        if isFinal {
            send(text, isFinal: true)
            return
        }
        debounce = Task { [debounceDelay] in
            try? await Task.sleep(for: debounceDelay)
            guard !Task.isCancelled else { return }
            self.send(text, isFinal: false)
        }
    }

    private func send(_ text: String, isFinal: Bool) {
        guard !text.trimmingCharacters(in: .whitespaces).isEmpty else {
            if isFinal { onDone() }
            return
        }
        if inFlight >= maxInFlight && !isFinal {
            queued = text  // sent when a slot frees up; only the newest text matters
            return
        }
        version += 1
        inFlight += 1
        let v = version, u = utterance
        let questions = QuestionSet(transcript: text, isFinal: isFinal,
                                    frontmostApp: NSWorkspace.shared.frontmostApplication?.localizedName,
                                    doneSoFar: policy.doneSoFar, catalog: catalog)
        Task {
            let start = ContinuousClock.now
            let result: Result<JevResponse, Error>
            do { result = .success(try await jev.ask(state: questions.state, questions: questions.questions)) }
            catch { result = .failure(error) }
            inFlight -= 1
            guard u == utterance else { return }
            handle(result, questions: questions, version: v, isFinal: isFinal, elapsed: ContinuousClock.now - start)
            if let next = queued {
                queued = nil
                send(next, isFinal: false)
            }
        }
    }

    private func handle(_ result: Result<JevResponse, Error>, questions: QuestionSet,
                        version v: Int, isFinal: Bool, elapsed: Duration) {
        let response: JevResponse
        switch result {
        case .failure(let error):
            Log.write("jev v\(v) failed after \(elapsed): \(error.localizedDescription)")
            if isFinal {
                onStatus(error.localizedDescription)
                onDone()
            }
            return
        case .success(let r):
            response = r
        }
        Log.jev(response, questions: questions, version: v, isFinal: isFinal, elapsed: elapsed)
        guard v > appliedVersion else { return }  // an older revision answered late
        appliedVersion = v

        let decision = policy.evaluate(response, questions: questions, isFinal: isFinal, catalog: catalog)
        for app in decision.launches { run(.launch(app)) }

        if let commit = decision.commit {
            if isFinal {
                self.commit(commit)
            } else if v == version {
                silenceCommit = Task { [silenceDelay] in
                    try? await Task.sleep(for: silenceDelay)
                    guard !Task.isCancelled else { return }
                    self.commit(commit)
                }
            }
        }
        if isFinal { onDone() }
    }

    private func commit(_ commit: Policy.Commit) {
        policy.didCommit(commit)
        run(commit.effect)
    }

    private func run(_ effect: Effect) {
        Log.write("effect \(effect)")
        Task {
            let status = await executor.perform(effect)
            onStatus(status)
        }
    }
}
