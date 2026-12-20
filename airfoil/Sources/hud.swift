import AppKit

@MainActor
enum Keyboard {
    static var repeatDelay: TimeInterval { NSEvent.keyRepeatDelay }
    static var repeatInterval: TimeInterval { NSEvent.keyRepeatInterval }
    static var modifiers: CGEventFlags { CGEventSource.flagsState(.hidSystemState) }

    static func isDown(_ key: CGKeyCode) -> Bool {
        CGEventSource.keyState(.hidSystemState, key: key)
    }
}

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
    private let capsule = NSView()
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
        capsule.frame = root.bounds
        capsule.wantsLayer = true
        root.addSubview(capsule)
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
        capsule.addSubview(glass)
        root.layoutSubtreeIfNeeded()
    }

    // The recorded system HUD scales from 90% around its top centre. Opacity
    // and scale follow the same critically damped motion, slower on dismissal.
    private func reveal(_ showing: Bool, reduceMotion: Bool) {
        let layer = capsule.layer!
        let current = panel.isVisible ? (layer.presentation() ?? layer).opacity : 0
        let target: Float = showing ? 1 : 0
        let rate = 2 * CGFloat.pi / 0.5
        func transform(_ progress: Float) -> CATransform3D {
            let scale = reduceMotion ? 1 : 0.9 + 0.1 * CGFloat(progress)
            var result = CATransform3DMakeScale(scale, scale, 1)
            // AppKit positions the backing layer by its corner. Compensate
            // for that anchor so the top centre stays fixed as the HUD grows.
            result.m41 = (1 - scale) * (0.5 - layer.anchorPoint.x) * capsule.bounds.width
            result.m42 = (1 - scale) * (1 - layer.anchorPoint.y) * capsule.bounds.height
            return result
        }
        func animate(_ key: String, from: Any, to: Any) {
            let motion = CASpringAnimation(keyPath: key)
            motion.fromValue = from
            motion.toValue = to
            motion.mass = 1
            motion.stiffness = rate * rate
            motion.damping = 2 * rate
            motion.initialVelocity = showing ? 4.4 : 0
            motion.duration = showing ? 0.6 : 0.5
            layer.add(motion, forKey: key)
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layer.opacity = target
        layer.transform = transform(target)
        animate("opacity", from: current, to: target)
        animate("transform", from: transform(current), to: transform(target))
        CATransaction.commit()
    }

    func show(_ volume: Volume) {
        dismissal?.cancel()
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main!
        panel.setFrameOrigin(NSPoint(x: screen.frame.midX - panel.frame.width / 2, y: screen.visibleFrame.minY + 64))
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        meter.show(volume, scale: screen.backingScaleFactor, visible: panel.isVisible, reduceMotion: reduceMotion)
        if !panel.isVisible || capsule.layer!.opacity == 0 {
            reveal(true, reduceMotion: reduceMotion)
        }
        panel.orderFrontRegardless()
        panel.displayIfNeeded()
        dismissal = Task {
            do {
                try await Task.sleep(for: .seconds(1), tolerance: .milliseconds(2))
                reveal(false, reduceMotion: reduceMotion)
                try await Task.sleep(for: .milliseconds(500), tolerance: .milliseconds(2))
                panel.orderOut(nil)
            } catch { return }
        }
    }
}
