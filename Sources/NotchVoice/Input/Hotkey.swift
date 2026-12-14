import AppKit
import ApplicationServices

/// Push-to-talk on Right-Option. Global key monitoring needs the Accessibility permission.
@MainActor final class Hotkey {
    var onPress: () -> Void = {}
    var onRelease: (_ held: TimeInterval) -> Void = { _ in }

    private static let rightOption: UInt16 = 61
    private var monitors: [Any] = []
    private var pressedAt: Date?

    static func ensureAccessibility() -> Bool {
        let prompt = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        return AXIsProcessTrustedWithOptions([prompt: true] as CFDictionary)
    }

    func install() {
        let handler: (NSEvent) -> Void = { [weak self] event in
            MainActor.assumeIsolated { self?.handle(event) }
        }
        if let global = NSEvent.addGlobalMonitorForEvents(matching: .flagsChanged, handler: handler) {
            monitors.append(global)
        }
        if let local = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged, handler: { handler($0); return $0 }) {
            monitors.append(local)
        }
    }

    private func handle(_ event: NSEvent) {
        guard event.keyCode == Self.rightOption else { return }
        let down = event.modifierFlags.contains(.option)
        if down, pressedAt == nil {
            pressedAt = Date()
            onPress()
        } else if !down, let start = pressedAt {
            pressedAt = nil
            onRelease(Date().timeIntervalSince(start))
        }
    }
}
