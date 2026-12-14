@preconcurrency import AVFoundation
import Speech

/// On-device live transcription with SpeechAnalyzer. Emits the running transcript
/// (finalized text + current volatile guess) every time the recognizer revises it.
@MainActor final class Transcriber {
    var onText: (String, Bool) -> Void = { _, _ in }
    var onLevel: (Float) -> Void = { _ in }

    private let engine = AVAudioEngine()
    private var analyzer: SpeechAnalyzer?
    private var input: AsyncStream<AnalyzerInput>.Continuation?
    private var results: Task<Void, Never>?
    private var finalized = ""
    private var volatile = ""

    /// App names etc. that the recognizer should favour ("Notes", "Obsidian", ...).
    var vocabulary: [String] = []

    static func requestPermissions() async -> Bool {
        let mic = await AVCaptureDevice.requestAccess(for: .audio)
        let speech = await withCheckedContinuation { cont in
            SFSpeechRecognizer.requestAuthorization { cont.resume(returning: $0 == .authorized) }
        }
        return mic && speech
    }

    func start() async throws {
        finalized = ""
        volatile = ""
        let locale = await SpeechTranscriber.supportedLocale(equivalentTo: Locale.current) ?? Locale(identifier: "en-US")
        let transcriber = SpeechTranscriber(locale: locale, transcriptionOptions: [],
                                            reportingOptions: [.volatileResults, .fastResults],
                                            attributeOptions: [])
        if let install = try await AssetInventory.assetInstallationRequest(supporting: [transcriber]) {
            Log.write("downloading speech model for \(locale.identifier)")
            try await install.downloadAndInstall()
        }

        let analyzer = SpeechAnalyzer(modules: [transcriber],
                                      options: .init(priority: .userInitiated, modelRetention: .processLifetime))
        let context = AnalysisContext()
        context.contextualStrings[.general] = vocabulary
        try await analyzer.setContext(context)

        guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber]) else {
            throw TranscriberError.noAudioFormat
        }
        try await analyzer.prepareToAnalyze(in: format)

        let (stream, continuation) = AsyncStream<AnalyzerInput>.makeStream()
        self.analyzer = analyzer
        self.input = continuation

        results = Task { [weak self] in
            do {
                for try await result in transcriber.results {
                    guard let self else { return }
                    let text = String(result.text.characters)
                    if result.isFinal {
                        self.finalized = Self.join(self.finalized, text)
                        self.volatile = ""
                    } else {
                        self.volatile = text
                    }
                    self.onText(self.current, false)
                }
            } catch {
                Log.write("transcriber results ended: \(error.localizedDescription)")
            }
        }

        try await analyzer.start(inputSequence: stream)

        let node = engine.inputNode
        let micFormat = node.outputFormat(forBus: 0)
        guard let converter = AVAudioConverter(from: micFormat, to: format) else { throw TranscriberError.noAudioFormat }
        node.installTap(onBus: 0, bufferSize: 1024, format: micFormat,
                        block: Self.tapBlock(converter: converter, target: format, input: continuation,
                                             level: { [weak self] l in Task { @MainActor in self?.onLevel(l) } }))
        engine.prepare()
        try engine.start()
    }

    /// Stops listening, lets the recognizer finalize everything it heard, then emits the final text.
    func finish() async {
        stopAudio()
        try? await analyzer?.finalizeAndFinishThroughEndOfInput()
        await results?.value
        analyzer = nil
        onText(current, true)
    }

    func cancel() {
        stopAudio()
        results?.cancel()
        let analyzer = self.analyzer
        self.analyzer = nil
        Task { await analyzer?.cancelAndFinishNow() }
    }

    private var current: String {
        Self.join(finalized, volatile).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Result segments don't reliably carry a separating space.
    private static func join(_ a: String, _ b: String) -> String {
        guard let last = a.last, let first = b.first, !last.isWhitespace, !first.isWhitespace else { return a + b }
        return a + " " + b
    }

    private func stopAudio() {
        if engine.isRunning { engine.stop() }
        engine.inputNode.removeTap(onBus: 0)
        input?.finish()
        input = nil
    }

    /// Built outside the main actor: the tap runs on the audio thread.
    private nonisolated static func tapBlock(converter: AVAudioConverter, target: AVAudioFormat,
                                             input: AsyncStream<AnalyzerInput>.Continuation,
                                             level: @escaping @Sendable (Float) -> Void) -> AVAudioNodeTapBlock {
        return { buffer, _ in
            level(rms(buffer))
            let ratio = target.sampleRate / buffer.format.sampleRate
            let capacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 1024
            guard let out = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: capacity) else { return }
            var fed = false
            var error: NSError?
            converter.convert(to: out, error: &error) { _, status in
                if fed {
                    status.pointee = .noDataNow
                    return nil
                }
                fed = true
                status.pointee = .haveData
                return buffer
            }
            if error == nil, out.frameLength > 0 { input.yield(AnalyzerInput(buffer: out)) }
        }
    }

    private nonisolated static func rms(_ buffer: AVAudioPCMBuffer) -> Float {
        guard let data = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return 0 }
        var sum: Float = 0
        for i in 0..<Int(buffer.frameLength) { sum += data[i] * data[i] }
        return min(1, sqrt(sum / Float(buffer.frameLength)) * 8)
    }
}

enum TranscriberError: LocalizedError {
    case noAudioFormat
    var errorDescription: String? { "No compatible audio format for speech recognition" }
}
