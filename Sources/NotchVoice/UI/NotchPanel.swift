import AppKit
import SwiftUI

/// Borderless, non-activating panel anchored to the top-centre of the built-in display so the pill
/// appears to grow out of the camera notch. Non-activating: the app you're talking to keeps focus.
@MainActor final class NotchPanel: NSPanel {
    private let model: PillModel
    private let width: CGFloat = 560

    init(model: PillModel) {
        self.model = model
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                   backing: .buffered, defer: false)
        isFloatingPanel = true
        level = NSWindow.Level(rawValue: NSWindow.Level.mainMenu.rawValue + 3)
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        backgroundColor = .clear
        isOpaque = false
        hasShadow = false
        hidesOnDeactivate = false
        isMovable = false
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    private var screenWithNotch: NSScreen? {
        NSScreen.screens.first { $0.safeAreaInsets.top > 0 } ?? NSScreen.main
    }

    func show() {
        guard let screen = screenWithNotch else { return }
        // No notch (external display): sit just under the menu bar instead.
        let notchHeight = screen.safeAreaInsets.top > 0
            ? screen.safeAreaInsets.top
            : screen.frame.maxY - screen.visibleFrame.maxY
        let height = notchHeight + 46
        let frame = NSRect(x: screen.frame.midX - width / 2, y: screen.frame.maxY - height,
                           width: width, height: height)

        let hosting = NSHostingView(rootView: PillView(model: model, notchHeight: notchHeight))
        hosting.sizingOptions = []  // the panel's frame is driven by the animation, not SwiftUI
        contentView = hosting

        // Grow out of the notch: start notch-sized and expand.
        let notchWidth = notchWidth(on: screen)
        setFrame(NSRect(x: screen.frame.midX - notchWidth / 2, y: screen.frame.maxY - notchHeight,
                        width: notchWidth, height: notchHeight), display: false)
        alphaValue = 1
        orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.28
            ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.9, 0.3, 1.0)
            animator().setFrame(frame, display: true)
        }
    }

    func hide() {
        guard isVisible, let screen = screenWithNotch else { return }
        let notchWidth = notchWidth(on: screen)
        let notchHeight = max(screen.safeAreaInsets.top, 24)
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.22
            animator().setFrame(NSRect(x: screen.frame.midX - notchWidth / 2, y: screen.frame.maxY - notchHeight,
                                       width: notchWidth, height: notchHeight), display: true)
            animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            MainActor.assumeIsolated { self?.orderOut(nil) }
        })
    }

    private func notchWidth(on screen: NSScreen) -> CGFloat {
        guard let left = screen.auxiliaryTopLeftArea, let right = screen.auxiliaryTopRightArea else { return 200 }
        return screen.frame.width - left.width - right.width
    }
}
