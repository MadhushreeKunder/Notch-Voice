import Observation

@MainActor @Observable final class PillModel {
    enum Phase { case hidden, listening, working, result }

    var phase: Phase = .hidden
    var transcript = ""
    var level: Float = 0
    var status = ""

    var onStop: () -> Void = {}
    var onSetKey: () -> Void = {}
    var onOpenLog: () -> Void = {}
    var onQuit: () -> Void = {}
}
