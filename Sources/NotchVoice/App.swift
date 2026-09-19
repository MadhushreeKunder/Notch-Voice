import AppKit

@main
enum Main {
    static func main() {
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--replay"), i + 1 < args.count {
            let path = args[i + 1]
            Task { @MainActor in
                await Replay.run(fixtures: URL(fileURLWithPath: path))
                exit(0)
            }
            dispatchMain()
        }

        let app = NSApplication.shared
        let delegate = AppDelegate()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)  // no Dock icon
        app.run()
    }
}

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate {
    private let model = PillModel()
    private lazy var panel = NotchPanel(model: model)
    private let transcriber = Transcriber()
    private let hotkey = Hotkey()
    private let executor = SystemExecutor()
    private var planner: CommandPlanner!
    private var statusItem: NSStatusItem!
    private var listening = false
    private var hideTask: Task<Void, Never>?
    private var startTask: Task<Void, Never>?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let catalog = AppCatalog.scan()
        Log.write("NotchVoice started; \(catalog.apps.count) apps; key \(APIKeyStore.load() == nil ? "missing" : "found")")
        transcriber.vocabulary = catalog.apps.map(\.name)

        planner = CommandPlanner(jev: JevClient(), catalog: catalog, executor: executor)
        planner.onStatus = { [weak self] status in self?.model.status = status }
        planner.onDone = { [weak self] in self?.scheduleHide() }

        transcriber.onText = { [weak self] text, isFinal in
            self?.model.transcript = text
            self?.planner.update(text, isFinal: isFinal)
        }
        transcriber.onLevel = { [weak self] level in self?.model.level = level }

        model.onStop = { [weak self] in self?.cancel() }
        model.onSetKey = { [weak self] in self?.promptForKey() }
        model.onOpenLog = { NSWorkspace.shared.open(Log.url) }
        model.onQuit = { NSApp.terminate(nil) }

        hotkey.onPress = { [weak self] in self?.startListening() }
        hotkey.onRelease = { [weak self] held in
            // A quick tap is probably Option being used as a modifier, not push-to-talk.
            if held < 0.25 { self?.cancel() } else { self?.stopListening() }
        }
        hotkey.install()
        setUpStatusItem()

        Task {
            if !(await Transcriber.requestPermissions()) {
                Log.write("microphone or speech recognition permission denied")
            }
            if !Hotkey.ensureAccessibility() {
                Log.write("accessibility not granted yet; the Right-Option hotkey works once it is")
            }
            if APIKeyStore.load() == nil { promptForKey() }
        }
    }

    private func startListening() {
        guard !listening else { return }
        listening = true
        hideTask?.cancel()
        model.transcript = ""
        model.status = ""
        model.phase = .listening
        panel.show()
        planner.begin()
        startTask = Task {
            do { try await transcriber.start() } catch {
                Log.write("transcriber failed: \(error.localizedDescription)")
                model.status = "Mic error"
                listening = false
                scheduleHide()
            }
        }
    }

    private func stopListening() {
        guard listening else { return }
        listening = false
        model.phase = .working
        let starting = startTask
        Task {
            await starting?.value  // released before the mic finished starting up
            await transcriber.finish()  // emits the final transcript → planner → onDone
        }
    }

    private func cancel() {
        listening = false
        planner.cancel()
        model.phase = .hidden
        panel.hide()
        let starting = startTask
        Task {
            await starting?.value
            transcriber.cancel()
        }
    }

    private func scheduleHide() {
        model.phase = .result
        hideTask?.cancel()
        hideTask = Task {
            try? await Task.sleep(for: .seconds(1.6))
            guard !Task.isCancelled, !listening else { return }
            model.phase = .hidden
            panel.hide()
        }
    }

    private func setUpStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(systemSymbolName: "waveform", accessibilityDescription: "NotchVoice")
        let menu = NSMenu()
        menu.addItem(withTitle: "Hold Right-Option to talk", action: nil, keyEquivalent: "")
        menu.addItem(.separator())
        menu.addItem(ClosureMenuItem("Set Jev API key…") { [weak self] in self?.promptForKey() })
        menu.addItem(ClosureMenuItem("Open log") { NSWorkspace.shared.open(Log.url) })
        menu.addItem(.separator())
        menu.addItem(ClosureMenuItem("Quit NotchVoice") { NSApp.terminate(nil) })
        statusItem.menu = menu
    }

    private func promptForKey() {
        let alert = NSAlert()
        alert.messageText = "TypeSafe API key"
        alert.informativeText = "Create one at console.typesafe.ai. It's stored in your Keychain."
        let field = NSSecureTextField(frame: NSRect(x: 0, y: 0, width: 300, height: 24))
        alert.accessoryView = field
        alert.addButton(withTitle: "Save")
        alert.addButton(withTitle: "Cancel")
        NSApp.activate()
        if alert.runModal() == .alertFirstButtonReturn, !field.stringValue.isEmpty {
            APIKeyStore.save(field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines))
        }
    }
}

final class ClosureMenuItem: NSMenuItem {
    private let handler: () -> Void

    init(_ title: String, handler: @escaping () -> Void) {
        self.handler = handler
        super.init(title: title, action: #selector(fire), keyEquivalent: "")
        target = self
    }

    required init(coder: NSCoder) { fatalError() }

    @objc private func fire() { handler() }
}
