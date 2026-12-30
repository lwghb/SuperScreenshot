import AppKit
import SwiftUI
import Testing
@testable import SuperScreenshot

@Suite(.serialized)
@MainActor
struct LauncherInputTests {
    @Test func dragRegionsAndPerDisplayPlacement() async throws {
        _ = NSApplication.shared
        let model = QuickLauncher()
        defer { model.stop() }
        let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let panel = model.prepareForPresentation(in: screen)
        try await Task.sleep(nanoseconds: 100_000_000)
        let content = try #require(panel.contentView)
        content.layoutSubtreeIfNeeded()
        func dragHit(_ x: CGFloat, _ y: CGFloat) -> Bool {
            let point = CGPoint(x: LauncherSurface.inset + x, y: content.bounds.maxY - LauncherSurface.inset - y)
            return content.hitTest(point) is LauncherDragArea.DragView
        }
        #expect(dragHit(32, 34))
        #expect(dragHit(350, 8))
        #expect(!dragHit(165, 34))
        #expect(!dragHit(630, 34))
        #expect(!dragHit(130, 180))
        model.settings = true
        try await Task.sleep(nanoseconds: 100_000_000)
        content.layoutSubtreeIfNeeded()
        #expect(dragHit(320, 32))
        #expect(!dragHit(34, 32))
        #expect(!dragHit(655, 32))
        #expect(panel.bodyFrame.maxY == screen.maxY)
        #expect(panel.bodyFrame.midX == screen.midX)
        let original = panel.bodyFrame.origin
        panel.dragOrigin = original
        panel.setFrameOrigin(CGPoint(x: 60, y: 120))
        model.rememberDrag(panel, in: screen)
        let moved = panel.bodyFrame.origin
        let other = screen.offsetBy(dx: -1440, dy: 0)
        #expect(model.preparedPanel(in: other).bodyFrame.minX == original.x - 1440)
        let offset = other.offsetBy(dx: 0, dy: -57)
        #expect(model.preparedPanel(in: offset).bodyFrame.maxY == offset.maxY)
        #expect(model.preparedPanel(in: screen).bodyFrame.origin == moved)
        panel.dragOrigin = moved
        panel.setFrameOrigin(CGPoint(x: -300, y: -300))
        model.rememberDrag(panel, in: screen)
        #expect(screen.contains(model.preparedPanel(in: screen).bodyFrame))
    }

    @Test func provisionalEnglishAndCommittedChinese() async throws {
        _ = NSApplication.shared
        let model = QuickLauncher()
        defer { model.stop() }
        let panel = model.prepareForPresentation(in: CGRect(x: 0, y: 0, width: 1440, height: 900))
        // Let SwiftUI finish its initial focus transfer before starting IME composition.
        try await Task.sleep(nanoseconds: 100_000_000)
        panel.focusSearch()
        let editor = try #require(panel.firstResponder as? NSTextView)
        let app = LaunchApplication(url: URL(fileURLWithPath: "/tmp/SuperScreenshot.app"), title: "超强截图",
                                    bundleID: "test.launcher", names: LaunchApplication.aliases(["超强截图", "SuperScreenshot"]))
        let replacement = NSRange(location: NSNotFound, length: 0)
        editor.setMarkedText("super", selectedRange: NSRange(location: 5, length: 0), replacementRange: replacement)
        try await Task.sleep(nanoseconds: 100_000_000)
        #expect(editor.hasMarkedText())
        #expect(model.query == "super")
        #expect(AppCatalog.matches(model.query, in: [app]).first?.url == app.url)

        var requests = 0
        model.captureRequested = { requests += 1 }
        let event = try #require(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [.command, .shift],
                                                timestamp: 0, windowNumber: panel.windowNumber, context: nil,
                                                characters: "@", charactersIgnoringModifiers: "2", isARepeat: false, keyCode: 19))
        panel.sendEvent(event)
        #expect(requests == 1)
        #expect(editor.hasMarkedText())

        editor.insertText("超强截图", replacementRange: replacement)
        try await Task.sleep(nanoseconds: 100_000_000)
        #expect(model.query == "超强截图")
        #expect(AppCatalog.matches(model.query, in: [app]).first?.url == app.url)
    }

    @Test func narrowingSearchReplacesRenderedFirstRow() async throws {
        _ = NSApplication.shared
        let model = QuickLauncher()
        defer { model.stop() }
        let panel = model.prepareForPresentation(in: CGRect(x: 0, y: 0, width: 1440, height: 900))
        let content = try #require(panel.contentView)
        let apps = [("便笺", "Stickies"), ("超强截图", "SuperScreenshot")].map { title, name in
            LaunchApplication(url: URL(fileURLWithPath: "/tmp/" + name + ".app"),
                              title: title, bundleID: name, names: LaunchApplication.aliases([title, name]))
        }
        model.applyCatalog(apps)
        // Compare the same title/filename region in this run, independent of font and theme.
        func row(_ query: String) async throws -> Data {
            model.committedQuery = query
            try await Task.sleep(nanoseconds: 120_000_000)
            content.layoutSubtreeIfNeeded()
            content.displayIfNeeded()
            let context = try #require(CGContext(data: nil, width: 180, height: 44, bitsPerComponent: 8,
                bytesPerRow: 720, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.translateBy(x: -150, y: -213)
            content.layer?.render(in: context)
            return Data(bytes: try #require(context.data), count: 720 * 44)
        }
        let stickies = try await row("s")
        #expect(model.results.first?.title == "便笺")
        let narrowed = try await row("su")
        #expect(model.results.first?.title == "超强截图")
        let final = try await row("super")
        try #require(model.results.indices.contains(model.selection))
        #expect(model.results.count == 1)
        #expect(model.results[model.selection].url == apps[1].url)
        _ = try await row("no-such-app")
        let fresh = try await row("超强截图")
        #expect(stickies != fresh)
        #expect(narrowed.elementsEqual(fresh))
        #expect(final.elementsEqual(fresh))
    }

    @Test func floatingWindowsAreSelectableFrontToBack() {
        _ = NSApplication.shared
        let panels = [100, 300].map { y in
            let window = NSPanel(contentRect: NSRect(x: 10, y: y, width: 200, height: 120),
                                 styleMask: [.borderless], backing: .buffered, defer: false)
            window.level = .floating
            return window
        }
        let candidates = QuickLauncher.snapshotCandidates(panels)
        #expect(candidates.map(\.frame) == panels.map(\.frame))
        panels[0].sharingType = .none
        #expect(QuickLauncher.snapshotCandidates(panels).map(\.frame) == [panels[1].frame])
    }
}
