import Foundation

/// `NotchVoice --replay fixtures/utterances.json`
/// Feeds recorded partial-transcript sequences through Jev + Policy (no side effects) and prints,
/// per revision, what Jev answered and what would have fired. Use it to tune `Policy.Thresholds`.
@MainActor enum Replay {
    struct Fixture: Decodable {
        let name: String
        /// Successive live transcripts; the last one is treated as final.
        let revisions: [String]
        /// Optional expectations, checked and reported.
        let expectLaunch: String?
        let expectLaunchBy: Int?
        let expectNoLaunch: Bool?
        let expectEffect: String?
    }

    static func run(fixtures url: URL) async {
        guard let data = try? Data(contentsOf: url),
              let fixtures = try? JSONDecoder().decode([Fixture].self, from: data) else {
            print("could not read fixtures at \(url.path)")
            return
        }
        let catalog = AppCatalog.scan()
        let jev = JevClient()
        var failures = 0

        for fixture in fixtures {
            print("\n=== \(fixture.name)")
            var policy = Policy()
            var launchedAt: [String: Int] = [:]
            var committed: Effect?

            for (i, text) in fixture.revisions.enumerated() {
                let isFinal = i == fixture.revisions.count - 1
                let questions = QuestionSet(transcript: text, isFinal: isFinal, frontmostApp: "Finder",
                                            doneSoFar: policy.doneSoFar, catalog: catalog)
                let start = ContinuousClock.now
                do {
                    let r = try await jev.ask(state: questions.state, questions: questions.questions)
                    Log.jev(r, questions: questions, version: i + 1, isFinal: isFinal, elapsed: ContinuousClock.now - start)
                    let d = policy.evaluate(r, questions: questions, isFinal: isFinal, catalog: catalog)
                    for app in d.launches {
                        launchedAt[app.name] = i
                        print("   ▶ launch \(app.name) at revision \(i)")
                    }
                    if let c = d.commit {
                        // Live, a non-final commit waits for ~500 ms of silence; here the next revision
                        // arrives immediately, so only report it and commit on the final revision.
                        print("   \(isFinal ? "▶" : "·") \(isFinal ? "commit" : "ready") \(c.effect)")
                        if isFinal {
                            policy.didCommit(c)
                            committed = c.effect
                        }
                    }
                } catch {
                    print("   ✗ \(error.localizedDescription)")
                    failures += 1
                }
            }

            if let app = fixture.expectLaunch {
                let at = launchedAt[app]
                let ok = at != nil && (fixture.expectLaunchBy.map { at! <= $0 } ?? true)
                print("   \(ok ? "PASS" : "FAIL") launch \(app) by revision \(fixture.expectLaunchBy.map(String.init) ?? "end"): got \(at.map(String.init) ?? "never")")
                if !ok { failures += 1 }
            } else if fixture.expectNoLaunch == true {
                let ok = launchedAt.isEmpty
                print("   \(ok ? "PASS" : "FAIL") no launch: got \(launchedAt.keys.sorted())")
                if !ok { failures += 1 }
            }
            if let expected = fixture.expectEffect {
                let got = committed?.description ?? "none"
                let ok = got == expected
                print("   \(ok ? "PASS" : "FAIL") effect \(expected): got \(got)")
                if !ok { failures += 1 }
            }
        }
        print("\n\(failures == 0 ? "all passed" : "\(failures) failure(s)")")
    }
}
