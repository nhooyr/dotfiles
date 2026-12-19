import AppKit

@MainActor
final class Highlight: NSView {
    override func draw(_ dirtyRect: NSRect) {
        let path = NSBezierPath(roundedRect: bounds, xRadius: 32, yRadius: 32)
        path.addClip()
        let white = NSColor.white
        for angle in [90.0, -90.0] {
            NSGradient(colorsAndLocations: (white.withAlphaComponent(0.24), 0),
                       (white.withAlphaComponent(0), 0.09))?.draw(in: bounds, angle: angle)
        }
        white.withAlphaComponent(0.72).setStroke()
        path.lineWidth = 1.5
        path.stroke()
    }
}

@MainActor
final class Overlay {
    static func run() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        app.run()
    }

    let panel = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 316, height: 72),
                        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    let meter = Meter()
    var dismissal: Task<Void, Never>?

    init() {
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.animationBehavior = .none
        panel.level = .statusBar
        panel.hidesOnDeactivate = false
        panel.ignoresMouseEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]

        let root = panel.contentView!
        // Leave room for the glass rim outside the 308 × 64 pt capsule.
        let glass = NSGlassEffectView(frame: root.bounds.insetBy(dx: 4, dy: 4))
        glass.style = .clear
        glass.appearance = NSAppearance(named: .aqua)
        glass.tintColor = NSColor.black.withAlphaComponent(0.18)
        glass.cornerRadius = 32
        let content = Highlight(frame: glass.bounds)
        let icon = NSImageView(frame: NSRect(x: 17, y: 12, width: 40, height: 40))
        icon.image = NSWorkspace.shared.icon(forFile: "/Applications/Airfoil.app")
        content.addSubview(icon)
        content.wantsLayer = true
        content.layer!.addSublayer(meter.track)
        glass.contentView = content
        root.addSubview(glass)
        root.layoutSubtreeIfNeeded()
    }

    func show(_ volume: Volume) {
        dismissal?.cancel()
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main!
        panel.setFrameOrigin(NSPoint(x: screen.frame.midX - panel.frame.width / 2, y: screen.visibleFrame.minY + 64))
        meter.show(volume, scale: screen.backingScaleFactor, visible: panel.isVisible,
                   reduceMotion: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
        panel.alphaValue = 1
        panel.orderFrontRegardless()
        panel.displayIfNeeded()
        let fade = ContinuousClock.now + .milliseconds(1500)
        dismissal = Task {
            for frame in 1...10 {
                let deadline = fade + .milliseconds(16 * frame)
                do { try await Task.sleep(until: deadline, tolerance: .milliseconds(2)) }
                catch { return }
                panel.alphaValue = 1 - Double(frame) / 10
            }
            panel.orderOut(nil)
        }
    }
}
