import AppKit

struct Volume {
    let level: Double
    let step: Double
    let previous: Double

    // Keep a shorter final segment when the step doesn't divide 100 evenly.
    func segments(width: CGFloat, scale: CGFloat) -> [CGRect] {
        let pitch = width * step / 100
        // Once a step and its divider can't each occupy a pixel, show a smooth bar.
        guard pitch >= 2 / scale else { return [CGRect(x: 0, y: 0, width: width, height: 4)] }
        let gap = min(1, pitch / 2)
        var segments = [CGRect]()
        var start = 0.0
        for x in stride(from: pitch, to: width, by: pitch) {
            let edge = (x * scale).rounded() / scale
            if edge >= width { break }
            segments.append(CGRect(x: start, y: 0, width: edge - gap / 2 - start, height: 4))
            start = edge + gap / 2
        }
        if start < width {
            segments.append(CGRect(x: start, y: 0, width: width - start, height: 4))
        }
        return segments
    }
}

@MainActor
final class Meter {
    let track = CALayer()
    let fill = CALayer()
    private let mask = CAShapeLayer()
    private var step: Double?

    init() {
        track.frame = CGRect(x: 63, y: 30, width: 213, height: 4)
        track.backgroundColor = NSColor.white.withAlphaComponent(0.24).cgColor
        track.cornerRadius = 2
        track.masksToBounds = true
        mask.frame = track.bounds
        track.mask = mask
        fill.anchorPoint = .zero
        fill.backgroundColor = NSColor.white.cgColor
        track.addSublayer(fill)
    }

    func show(_ volume: Volume, scale: CGFloat, visible: Bool, reduceMotion: Bool) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }

        let width = track.bounds.width
        if step != volume.step || mask.contentsScale != scale {
            step = volume.step
            mask.contentsScale = scale
            let path = CGMutablePath()
            path.addRects(volume.segments(width: width, scale: scale))
            mask.path = path
        }

        // A fresh press starts at the speaker's actual level. An interrupted
        // animation starts at the visible edge, even if the direction changes.
        let target = width * volume.level / 100
        if visible && !reduceMotion && fill.bounds.width == target { return }
        let start = visible ? (fill.presentation() ?? fill).bounds.width : width * volume.previous / 100
        fill.removeAnimation(forKey: "level")
        fill.bounds.size = CGSize(width: target, height: track.bounds.height)
        guard !reduceMotion, start != target else { return }

        let animation = CABasicAnimation(keyPath: "bounds.size.width")
        animation.fromValue = start
        animation.toValue = target
        animation.duration = 0.14
        animation.timingFunction = CAMediaTimingFunction(name: .easeOut)
        fill.add(animation, forKey: "level")
    }
}
