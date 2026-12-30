import AppKit
import Testing
@testable import SuperScreenshot

struct HistoryWheelTests {
    @Test func ageOnlyRefreshesWhenItsDisplayedUnitChanges() {
        let copied = Date(timeIntervalSinceReferenceDate: 123.5)
        func check(_ elapsed: Double, _ components: DateComponents, _ next: Double) {
            let age = HistoryAge(copied: copied, now: copied.addingTimeInterval(elapsed))
            #expect(age.components == components)
            #expect(age.nextChange == copied.addingTimeInterval(next))
        }
        check(0.5, DateComponents(second: 0), 1)
        check(59.9, DateComponents(second: -59), 60)
        check(60, DateComponents(minute: -1), 120)
        check(95, DateComponents(minute: -1), 120)
        check(3599, DateComponents(minute: -59), 3600)
        check(3600, DateComponents(hour: -1), 7200)
        check(86401, DateComponents(day: -1), 172800)
    }

    @Test func accumulatedTargetReversalBoundsAndFrameRate() {
        var motion = WheelMotion()
        motion.advance(from: 0, by: 100, limit: 150)
        motion.advance(from: 0, by: 100, limit: 150)
        #expect(motion.target == 150)
        var fast = motion
        let halfway = fast.step(from: 0, elapsed: 1.0 / 120)
        let frame = motion.step(from: 0, elapsed: 1.0 / 60)
        #expect(halfway > 0 && halfway < frame && frame < 150)
        #expect(abs(fast.step(from: halfway, elapsed: 1.0 / 120) - frame) < 0.001)
        motion.advance(from: frame, by: -10, limit: 150)
        #expect(motion.target == frame - 10)
        motion.advance(from: frame, by: -500, limit: 150)
        #expect(motion.step(from: frame, elapsed: 1) == 0)
        #expect(motion.target == nil)
    }

}

extension LauncherInputTests {
    @Test func wheelOverHistoryMovesOnlyTheStrip() async throws {
        _ = NSApplication.shared
        let name = UUID().uuidString
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        let prefs = try #require(UserDefaults(suiteName: name))
        let board = NSPasteboard.withUniqueName()
        let archive = ClipboardArchive(root: root)
        let model = QuickLauncher(preferences: prefs, board: board, archive: archive)
        defer {
            model.stop()
            board.releaseGlobally()
            prefs.removePersistentDomain(forName: name)
            try? FileManager.default.removeItem(at: root)
        }
        for i in 0..<12 { _ = try await archive.record(.text("Sample \(i)")) }
        prefs.set(true, forKey: "launcher.historyUsed")
        model.start()
        for _ in 0..<100 where model.history.isEmpty { try await Task.sleep(nanoseconds: 10_000_000) }
        #expect(model.history.count == 12)
        let screen = NSRect(x: 0, y: 0, width: 1440, height: 900)
        let panel = model.preparedPanel(in: screen)
        #expect(panel === model.preparedPanel(in: screen))
        try await Task.sleep(nanoseconds: 100_000_000)
        panel.contentView?.layoutSubtreeIfNeeded()
        #expect(panel.bodyFrame.size == CGSize(width: 704, height: 300))
        #expect(QuickLauncher.snapshotCandidates([panel]).first?.frame == panel.bodyFrame)
        let surface = try #require(panel.contentView as? LauncherSurface)
        let layers = (surface.layer?.sublayers ?? []).flatMap { $0.sublayers ?? [] }
        let spectrum = try #require(layers.first { $0 is CAGradientLayer })
        #expect(spectrum.animation(forKey: "flow") == nil)
        surface.setActive(true)
        #expect((spectrum.animation(forKey: "flow") != nil) == !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
        surface.setActive(false)
        #expect(spectrum.animation(forKey: "flow") == nil)
        let point = CGPoint(x: 135 + LauncherSurface.inset, y: 110 + LauncherSurface.inset)
        let hit = try #require(panel.contentView?.hitTest(point))

        let view = try #require((hit as? NSScrollView) ?? hit.enclosingScrollView)
        let start = view.contentView.bounds.minX
        #expect(panel.wheel.move(view, x: 0, y: -1, precise: false))
        try await Task.sleep(nanoseconds: 350_000_000)
        #expect(view.contentView.bounds.minX > start)
        #expect(!panel.wheel.move(view, x: 5, y: 0, precise: true))
        #expect(panel.wheel.move(view, x: 0, y: 100, precise: true))
        #expect(view.contentView.bounds.minX == 0)
        // Scroll to the far end, then exercise each automatic return to the first card.
        _ = model.prepareForPresentation(in: screen)
        try await Task.sleep(nanoseconds: 100_000_000)
        model.selection = 10
        try await Task.sleep(nanoseconds: 150_000_000)
        #expect(view.contentView.bounds.minX > 0)
        model.selection = 0
        try await Task.sleep(nanoseconds: 150_000_000)
        #expect(view.contentView.bounds.minX == 0)
        _ = panel.wheel.move(view, x: 0, y: -250, precise: true)
        model.endPresentation()
        try await Task.sleep(nanoseconds: 80_000_000)
        #expect(model.prepareForPresentation(in: screen) === panel)
        try await Task.sleep(nanoseconds: 150_000_000)
        #expect(view.contentView.bounds.minX == 0)
        _ = panel.wheel.move(view, x: 0, y: -250, precise: true)
        model.setRecording(true)
        board.clearContents()
        board.setString("Newest", forType: .string)
        model.poll()
        try await Task.sleep(nanoseconds: 250_000_000)
        #expect(model.history.first?.excerpt == "Newest")
        #expect(view.contentView.bounds.minX == 0)
        panel.focusSearch()
        #expect(panel.firstResponder is NSTextView)
    }
}
