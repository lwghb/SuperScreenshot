import AppKit
import Testing
@testable import SuperScreenshot

struct QuickLauncherTests {
    @Test func doubleCommandRejectsChordsAndLongPress() {
        var g = CommandEventState()
        func event(_ t: Double, down: Bool, modifier: Bool = true) -> Bool {
            g.update(origin: .global, globalListening: true, flagsChanged: modifier, keyCode: 55,
                     command: down, otherModifier: false, time: t)
        }
        #expect(!event(0, down: true))
        #expect(!event(0.1, down: false))
        #expect(!event(0.2, down: true))
        #expect(event(0.3, down: false))
        #expect(!event(1, down: true))
        #expect(!event(1.1, down: true, modifier: false))
        #expect(!event(1.2, down: false))
        #expect(!event(1.3, down: true))
        #expect(!event(1.4, down: false))
        #expect(!event(1.5, down: true))
        #expect(!event(2.2, down: false))
    }

    @Test func matchesLocalizedAppsAndInitials() {
        let app = LaunchApplication(url: URL(fileURLWithPath: "/tmp/Preview.app"), title: "预览",
                                    bundleID: "test.preview", names: LaunchApplication.aliases(["预览", "Preview"]))
        for word in ["YL", "预览", "yulan", "PREVIEW", "预"] {
            #expect(AppCatalog.matches(word, in: [app]).count == 1)
        }
        #expect(AppCatalog.matches("", in: [app]).isEmpty)
    }

    @Test func originalPixelSizeAndPlacement() {
        let screen = CGRect(x: -1920, y: -300, width: 1920, height: 1080)
        let panel = CGRect(x: -1400, y: 210, width: 704, height: 300)
        let small = PreviewPlacement.frame(image: CGSize(width: 800, height: 400), scale: 2, panel: panel, visible: screen)
        #expect(small.width == 416 && small.height == 216)
        #expect(small.maxY < panel.minY)
        let bottom = panel.offsetBy(dx: 0, dy: -480)
        let large = PreviewPlacement.frame(image: CGSize(width: 6000, height: 3000), scale: 1, panel: bottom, visible: screen)
        #expect(screen.contains(large) && large.minY > bottom.maxY)
        #expect(abs((large.width-16)/(large.height-16) - 2) < 0.01)
    }

    @Test func archiveDeduplicatesPersistsAndEnforcesLimits() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = ClipboardArchive(root: root, capacity: 8, limit: 2)
        let now = Date()
        _ = try await store.record(.text("one"), now: now.addingTimeInterval(-3))
        _ = try await store.record(.text("two"), now: now.addingTimeInterval(-2))
        let dup = try await store.record(.text("one"), now: now.addingTimeInterval(-1))
        #expect(dup.map(\.excerpt) == ["one", "two"])
        let saved = try await store.record(.text("new"), now: now)
        #expect(saved.map(\.excerpt) == ["new", "one"])
        let restored = ClipboardArchive(root: root)
        #expect(try await restored.list().map(\.id) == saved.map(\.id))
        let attrs = try FileManager.default.attributesOfItem(atPath: root.appendingPathComponent(saved[0].id).path)
        #expect(attrs[.posixPermissions] as? Int == 0o600)
        #expect(try await store.record(.text("123456")).count == 1)
        #expect(try await store.record(.text("123456789")).count == 1)
        #expect(try await store.list(now: now.addingTimeInterval(ClipboardArchive.lifetime+3)).isEmpty)
        #expect(try FileManager.default.contentsOfDirectory(atPath: root.path).isEmpty)
    }

    @MainActor @Test func defaultOffCustomShortcutAndSensitiveMarkers() async throws {
        let name = "launcher-tests-" + UUID().uuidString
        let prefs = UserDefaults(suiteName: name)!
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        let archive = ClipboardArchive(root: root)
        let board = NSPasteboard.withUniqueName()
        let launcher = QuickLauncher(preferences: prefs, board: board, archive: archive)
        defer {
            launcher.stop()
            board.releaseGlobally()
            prefs.removePersistentDomain(forName: name)
            try? FileManager.default.removeItem(at: root)
        }
        launcher.start()
        #expect(!launcher.enabled && !launcher.recording && !launcher.listening && launcher.customKey == nil)
        launcher.chooseKey(.defaultShortcut)
        #expect(launcher.customKey == nil && launcher.errorText != nil)
        let other = CaptureShortcut(keyCode: 38, modifiersRaw: NSEvent.ModifierFlags.option.rawValue, keyLabel: "J")
        launcher.chooseKey(other)
        let restarted = QuickLauncher(preferences: prefs, board: board, archive: archive)
        restarted.start()
        #expect(restarted.customKey == other && !restarted.enabled)
        restarted.chooseKey(nil)
        #expect(restarted.customKey == nil)
        restarted.stop()
        board.clearContents()
        board.setString("before", forType: .string)
        launcher.setRecording(true)
        launcher.poll()
        for marker in ClipboardPolicy.blocked {
            board.declareTypes([.string, .init(marker)], owner: nil)
            board.setString("marked", forType: .string)
            #expect(ClipboardPolicy.read(board) == nil)
            launcher.poll()
        }
        board.clearContents()
        board.setString("after", forType: .string)
        launcher.poll()
        for _ in 0..<100 where launcher.history.isEmpty { try await Task.sleep(nanoseconds: 10_000_000) }
        #expect(launcher.history.map(\.excerpt) == ["after"])
        let entry = try #require(launcher.history.first)
        launcher.setRecording(false)
        board.clearContents()
        board.setString("ignored", forType: .string)
        launcher.poll()
        launcher.restore(entry)
        for _ in 0..<100 where board.string(forType: .string) != "after" { try await Task.sleep(nanoseconds: 10_000_000) }
        #expect(board.string(forType: .string) == "after")
        let empty = try await archive.delete(nil)
        #expect(empty.isEmpty && board.string(forType: .string) == "after")
    }

    @Test func screenshotThumbnailAndOriginal() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = ClipboardArchive(root: root)
        let ctx = CGContext(data: nil, width: 1200, height: 600, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(gray: 0.6, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: 1200, height: 600))
        let records = try await store.record(.screenshot(ctx.makeImage()!))
        let entry = try #require(records.first)
        let thumb = try await store.image(entry.id, thumbnail: true)
        let original = try await store.image(entry.id, thumbnail: false)
        #expect(thumb.width == 360 && thumb.height == 180)
        #expect(original.width == 1200 && original.height == 600)
        let bytes = try await store.data(entry.id)
        #expect(try await store.record(.encoded(bytes)).count == 1)
        #expect(try await store.delete(entry.id).isEmpty)
    }
}
