import AppKit

/// Discrete wheels accumulate a destination. A reversal immediately starts
/// from the visible position instead of consuming the remaining animation.
struct WheelMotion {
    var target: CGFloat?

    mutating func advance(from x: CGFloat, by delta: CGFloat, limit: CGFloat) {
        let pending = target ?? x
        let start = (pending - x) * delta < 0 ? x : pending
        target = max(0, min(limit, start + delta))
    }

    mutating func step(from x: CGFloat, elapsed: Double) -> CGFloat {
        guard let target else { return x }
        let next = target + (x - target) * exp(-elapsed / 0.055)
        if abs(target - next) < 0.6 {
            self.target = nil
            return target
        }
        return next
    }
}

@MainActor
final class HistoryWheel {
    private weak var scroll: NSScrollView?
    private var motion = WheelMotion()
    private var timer: Timer?
    private var lastTick = 0.0
    private var position: CGFloat = 0

    func stop() {
        timer?.invalidate()
        timer = nil
        motion.target = nil
        scroll = nil
    }

    func move(_ view: NSScrollView, x: CGFloat, y: CGFloat, precise: Bool) -> Bool {
        guard let doc = view.documentView else { return false }
        let clip = view.contentView
        let limit = doc.frame.width - clip.bounds.width
        guard limit > 0 else { return false }
        if precise || scroll !== view { stop() }
        if precise && abs(x) >= abs(y) { return false } // Native trackpad momentum.
        let delta = abs(y) > abs(x) ? y : x
        guard delta != 0 else { return false }
        if timer == nil { position = clip.bounds.minX }
        motion.advance(from: position, by: -delta * (precise ? 1 : 54), limit: limit)
        scroll = view
        if precise || NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            apply(motion.target ?? position)
            stop()
        } else if timer == nil {
            lastTick = ProcessInfo.processInfo.systemUptime
            let hz = max(60, min(120, view.window?.screen?.maximumFramesPerSecond ?? 60))
            let timer = Timer(timeInterval: 1 / Double(hz), repeats: true) { [weak self] timer in
                guard let self else { timer.invalidate(); return }
                MainActor.assumeIsolated {
                    let now = ProcessInfo.processInfo.systemUptime
                    let next = self.motion.step(from: self.position, elapsed: now - self.lastTick)
                    self.lastTick = now
                    self.apply(next)
                    if self.motion.target == nil { self.stop() }
                }
            }
            self.timer = timer
            RunLoop.main.add(timer, forMode: .common)
        }
        return true
    }

    private func apply(_ x: CGFloat) {
        guard let scroll else { stop(); return }
        position = x
        let clip = scroll.contentView
        clip.scroll(to: NSPoint(x: x, y: clip.bounds.minY))
        scroll.reflectScrolledClipView(clip)
    }
}
