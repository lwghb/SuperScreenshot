import AppKit
import SwiftUI
import Testing
@testable import SuperScreenshot

@MainActor
struct LauncherInputTests {
    @Test func provisionalEnglishAndCommittedChinese() async throws {
        _ = NSApplication.shared
        let model = QuickLauncher()
        let panel = LauncherPanel(contentRect: NSRect(x: 0, y: 0, width: 704, height: 300),
                                  styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.launcher = model
        let view = NSHostingView(rootView: LauncherView(model: model).frame(width: 704, height: 300))
        panel.contentView = view
        view.layoutSubtreeIfNeeded()
        func field(_ view: NSView) -> NSTextField? {
            if let field = view as? NSTextField, field.isEditable { return field }
            for child in view.subviews {
                if let match = field(child) { return match }
            }
            return nil
        }
        for _ in 0..<50 where field(view) == nil {
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        let search = try #require(field(view))
        _ = panel.makeFirstResponder(search)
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
