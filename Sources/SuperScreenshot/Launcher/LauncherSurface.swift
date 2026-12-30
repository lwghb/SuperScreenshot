import AppKit
import QuartzCore

/// Rotate a color layer under a fixed alpha mask. The shadow and glow paths
/// stay cached, and no SwiftUI content needs to be repainted for the animation.
@MainActor
final class LauncherSurface: NSView {
    static let inset: CGFloat = 40
    private let drop = CAShapeLayer()
    private let glow = CALayer()
    private let maskLayer = CALayer()
    private let haze = CAShapeLayer()
    private let rim = CAShapeLayer()
    private let spectrum = CAGradientLayer()
    private var active = false

    init(content: NSView, size: CGSize) {
        super.init(frame: CGRect(origin: .zero, size: size))
        wantsLayer = true
        layer?.addSublayer(drop)
        layer?.addSublayer(glow)
        glow.mask = maskLayer
        maskLayer.addSublayer(haze)
        maskLayer.addSublayer(rim)
        glow.addSublayer(spectrum)
        drop.shadowOffset = CGSize(width: 0, height: -10)
        drop.shadowRadius = 10
        haze.shadowOffset = .zero
        haze.shadowRadius = 12
        rim.fillColor = nil
        rim.strokeColor = NSColor.white.cgColor
        rim.lineWidth = 3.5
        rim.shadowOffset = .zero
        rim.shadowRadius = 4
        spectrum.type = .conic
        spectrum.startPoint = CGPoint(x: 0.5, y: 0.5)
        spectrum.endPoint = CGPoint(x: 1, y: 0.5)
        let stops: [Int] = [0x4160FF, 0x008CFF, 0x00EDFF, 0xEDFFFF, 0x00F2FF, 0x2874FF,
                            0x7842FF, 0xBD46FF, 0xFF48CE, 0xFFF0FD, 0xFF59E0, 0x9648FF, 0x4160FF]
        spectrum.locations = [0, 0.058, 0.115, 0.132, 0.15, 0.29, 0.46, 0.56, 0.615, 0.632, 0.65, 0.80, 1]
        spectrum.colors = stops.map { rgb -> CGColor in
            let r = CGFloat(rgb >> 16) / 255
            let g = CGFloat((rgb >> 8) & 255) / 255
            return NSColor(srgbRed: r, green: g, blue: CGFloat(rgb & 255) / 255, alpha: 1).cgColor
        }
        content.frame = bounds.insetBy(dx: Self.inset, dy: Self.inset)
        content.autoresizingMask = [.width, .height]
        addSubview(content)
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(updateEffects),
            name: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil)
        updateEffects()
    }

    required init?(coder: NSCoder) { nil }

    override func layout() {
        super.layout()
        let rect = bounds.insetBy(dx: Self.inset, dy: Self.inset)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        for effect in [drop, glow, maskLayer, haze, rim] {
            effect.frame = bounds
            effect.contentsScale = window?.backingScaleFactor ?? 2
        }
        let side = ceil(hypot(bounds.width, bounds.height))
        spectrum.bounds = CGRect(x: 0, y: 0, width: side, height: side)
        spectrum.position = CGPoint(x: bounds.midX, y: bounds.midY)
        func outline(_ grow: CGFloat) -> CGPath {
            CGPath(roundedRect: rect.insetBy(dx: -grow, dy: -grow),
                   cornerWidth: 21 + grow, cornerHeight: 21 + grow, transform: nil)
        }
        drop.path = outline(0)
        drop.shadowPath = drop.path
        haze.path = drop.path
        haze.shadowPath = outline(3)
        rim.shadowPath = outline(2)
        rim.path = outline(1.65)
        CATransaction.commit()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateEffects()
    }

    func setActive(_ value: Bool) {
        guard active != value else { return }
        active = value
        updateEffects()
    }

    @objc private func updateEffects() {
        let dark = effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        drop.shadowOpacity = dark ? 0.68 : 0.26
        haze.shadowOpacity = dark ? 0.86 : 0.48
        rim.shadowOpacity = dark ? 1 : 0.72
        spectrum.removeAnimation(forKey: "flow")
        guard active, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
        let cycle = CABasicAnimation(keyPath: "transform.rotation.z")
        cycle.fromValue = 0
        cycle.toValue = -2 * Double.pi
        cycle.duration = 8
        cycle.repeatCount = .infinity
        cycle.timingFunction = CAMediaTimingFunction(name: .linear)
        spectrum.add(cycle, forKey: "flow")
    }
}
