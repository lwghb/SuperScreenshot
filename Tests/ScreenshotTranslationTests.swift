import AppKit
import XCTest
@testable import SuperScreenshot

final class ScreenshotTranslationTests: XCTestCase {
    func testStreamingProgressCountsOnlyCompleteNonemptyParagraphs() {
        var tracker = ScreenshotTranslationStreamProgress()
        tracker.append("~~~json\n[\"First ")
        XCTAssertEqual(tracker.completed, 0)
        tracker.append("\\")
        tracker.append("\"quoted\\\"")
        XCTAssertEqual(tracker.completed, 0)
        tracker.append(" word\", \"   \", \"第二")
        XCTAssertEqual(tracker.completed, 1)
        tracker.append("段\"]\n~~~")
        XCTAssertEqual(tracker.completed, 2)
    }

    func testTranslationProgressAttachesToTheCanvasAndCanBeRemoved() async throws {
        try await MainActor.run {
            _ = NSApplication.shared
            let canvas = NSView(frame: CGRect(x: 0, y: 0, width: 180, height: 100))
            let progress = ScreenshotTranslationProgress(canvas: canvas, cancel: {})
            let overlay = try XCTUnwrap(canvas.subviews.first)
            XCTAssertEqual(overlay.frame, canvas.bounds)
            XCTAssertNil(overlay.window)

            progress.showComposition()
            XCTAssertTrue(canvas.subviews.first === overlay)
            canvas.setFrameSize(CGSize(width: 100, height: 60))
            XCTAssertEqual(overlay.frame, canvas.bounds)
            progress.dismiss()
            XCTAssertTrue(canvas.subviews.isEmpty)
        }
    }

    func testLocalTranslationKeysArePrivateAndScopedToTheEndpoint() throws {
        let parent = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let directory = parent.appendingPathComponent("credentials")
        defer { try? FileManager.default.removeItem(at: parent) }
        let first = try XCTUnwrap(URL(string: "https://first.example/v1/chat/completions"))
        let second = try XCTUnwrap(URL(string: "https://second.example/v1/chat/completions"))
        let store = ScreenshotTranslationKeyStore(directory: directory)

        XCTAssertEqual(try store.readKey(for: first), "")
        try store.saveKey("first-test", for: first)
        try store.saveKey("second-test", for: second)
        XCTAssertEqual(try ScreenshotTranslationKeyStore(directory: directory).readKey(for: first), "first-test")
        XCTAssertEqual(try store.readKey(for: second), "second-test")

        let manager = FileManager.default
        XCTAssertEqual(try manager.attributesOfItem(atPath: directory.path)[.posixPermissions] as? Int, 0o700)
        let files = try manager.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
        XCTAssertEqual(files.count, 2)
        for file in files {
            XCTAssertEqual(try manager.attributesOfItem(atPath: file.path)[.posixPermissions] as? Int, 0o600)
        }
        try store.saveKey("", for: first)
        try store.saveKey("", for: first)
        XCTAssertEqual(try store.readKey(for: first), "")
        XCTAssertEqual(try store.readKey(for: second), "second-test")
    }

    func testReasoningDefaultsToFastModeAndScopesOptionsToSupportedPresets() throws {
        let suiteName = "SuperScreenshotTests." + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        var preferences = ScreenshotTranslationPreferences(defaults: defaults)
        XCTAssertFalse(preferences.deepThinking)
        preferences.apply(.deepSeek)
        XCTAssertEqual(preferences.reasoningParameters["thinking"] as? [String: String], ["type": "disabled"])
        preferences.deepThinking = true
        XCTAssertEqual(preferences.reasoningParameters["thinking"] as? [String: String], ["type": "enabled"])
        preferences.apply(.openAI)
        XCTAssertEqual(preferences.reasoningParameters["reasoning_effort"] as? String, "high")
        preferences.apply(.gemini)
        preferences.deepThinking = false
        XCTAssertEqual(preferences.reasoningParameters["reasoning_effort"] as? String, "minimal")
        preferences.endpoint = "https://example.com/v1/chat/completions"
        XCTAssertTrue(preferences.reasoningParameters.isEmpty)
    }

    func testProviderPresetsFillTheCompleteEndpointAndDefaultModel() throws {
        let expected: [(ScreenshotTranslationProvider, String, String)] = [
            (.deepSeek, "https://api.deepseek.com/chat/completions", "deepseek-flash"),
            (.openAI, "https://api.openai.com/v1/chat/completions", "gpt-5.4-mini"),
            (.gemini, "https://generativelanguage.googleapis.com/v1beta/openai/chat/completions", "gemini-3.1-flash-lite"),
        ]
        var preferences = ScreenshotTranslationPreferences()
        preferences.endpoint = "https://example.com/v1/chat/completions"
        preferences.model = "custom-model"
        for (provider, endpoint, model) in expected {
            preferences.apply(provider)
            XCTAssertEqual(try preferences.modelURL().absoluteString, endpoint)
            XCTAssertEqual(preferences.model, model)
        }
    }

    func testSettingsPanelRoutesCommandVToTheFocusedEditor() async throws {
        try await MainActor.run {
            _ = NSApplication.shared
            let controller = ScreenshotTranslationSettingsController()
            let window = try XCTUnwrap(controller.window)
            defer { window.close() }
            let editor = PasteTrackingEditor(frame: CGRect(x: 0, y: 0, width: 160, height: 30))
            editor.isFieldEditor = true
            try XCTUnwrap(window.contentView).addSubview(editor)
            XCTAssertTrue(window.makeFirstResponder(editor))

            let pasteKey = try XCTUnwrap(NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0,
                windowNumber: window.windowNumber, context: nil, characters: "v",
                charactersIgnoringModifiers: "v", isARepeat: false, keyCode: 9
            ))
            XCTAssertTrue(window.performKeyEquivalent(with: pasteKey))
            XCTAssertEqual(editor.string, "Paste test")
        }
    }

    func testParagraphsMergeWrappedLinesAndKeepColumnsAndListItemsSeparate() {
        func line(_ text: String, x: CGFloat, y: CGFloat, width: CGFloat = 0.30, height: CGFloat = 0.025)
            -> ScreenshotTranslationLine
        {
            ScreenshotTranslationLine(text: text, bounds: CGRect(x: x, y: y, width: width, height: height))
        }
        let paragraphs = ScreenshotTranslation.paragraphs(from: [
            line("Rust checks", x: 0.1, y: 0.91, height: 0.043),
            line("The build passed", x: 0.1, y: 0.84),
            line("After building", x: 0.56, y: 0.84),
            line("run cargo check.", x: 0.56, y: 0.805),
            line("on both machines.", x: 0.1, y: 0.805, width: 0.20),
            line("• Package the binary", x: 0.1, y: 0.72),
            line("for both platforms.", x: 0.12, y: 0.685),
            line("• Verify the archive.", x: 0.1, y: 0.65),
        ])

        XCTAssertEqual(paragraphs.map(\.text), [
            "Rust checks", "The build passed on both machines.", "After building run cargo check.",
            "• Package the binary for both platforms.", "• Verify the archive.",
        ])
        XCTAssertEqual(paragraphs[1].lineHeight, 0.025)
        XCTAssertEqual(paragraphs[1].bounds.height, 0.06, accuracy: 0.0001)
    }

    func testTranslationKeepsGrayTextAndMatchingRedGreenAndBlueSpans() async throws {
        try await MainActor.run {
            let width = 600
            let height = 100
            let context = try XCTUnwrap(CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ))
            context.setFillColor(NSColor(srgbRed: 0.10, green: 0.10, blue: 0.10, alpha: 1).cgColor)
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
            let gray = NSColor(srgbRed: 0.58, green: 0.58, blue: 0.58, alpha: 1)
            let green = NSColor(srgbRed: 0.20, green: 0.82, blue: 0.32, alpha: 1)
            let red = NSColor(srgbRed: 0.94, green: 0.17, blue: 0.28, alpha: 1)
            let blue = NSColor(srgbRed: 0.30, green: 0.59, blue: 0.93, alpha: 1)
            func draw(_ x: Int, _ width: Int, color: NSColor) {
                context.setFillColor(color.cgColor)
                context.fill(CGRect(x: x, y: 40, width: width, height: 22))
            }
            draw(20, 370, color: gray)
            draw(410, 42, color: green)
            draw(462, 34, color: red)
            draw(506, 75, color: blue)
            let line = ScreenshotTranslationLine(
                text: "Updated source +16 −2 file.swift", bounds: CGRect(x: 0.025, y: 0.36, width: 0.95, height: 0.30),
                tokens: [
                    .init(text: "+16", bounds: CGRect(x: 410.0 / 600, y: 0.4, width: 42.0 / 600, height: 0.22)),
                    .init(text: "−2", bounds: CGRect(x: 462.0 / 600, y: 0.4, width: 34.0 / 600, height: 0.22)),
                    .init(text: "file.swift", bounds: CGRect(x: 506.0 / 600, y: 0.4, width: 75.0 / 600, height: 0.22)),
                ]
            )
            let result = try ScreenshotTranslation.render(
                image: XCTUnwrap(context.makeImage()), lines: [line], translations: ["已更新 file.swift +16 -2"]
            )
            let bytes = try XCTUnwrap(result.dataProvider?.data) as Data
            XCTAssertEqual(result.bitsPerPixel, 32)
            for expected in [gray, green, red, blue] {
                let hasColor = (34..<66).contains { y in
                    (15..<585).contains { x in
                        let pixel = y * result.bytesPerRow + x * 4
                        return abs(Double(bytes[pixel]) / 255 - expected.redComponent) < 0.06
                            && abs(Double(bytes[pixel + 1]) / 255 - expected.greenComponent) < 0.06
                            && abs(Double(bytes[pixel + 2]) / 255 - expected.blueComponent) < 0.06
                    }
                }
                XCTAssertTrue(hasColor, "Expected translated glyphs to retain \(expected)")
            }
        }
    }

    func testShortAndLongTranslationsFillTheOriginalParagraphHeight() async throws {
        try await MainActor.run {
            let context = try XCTUnwrap(CGContext(
                data: nil, width: 500, height: 250, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ))
            context.setFillColor(NSColor.white.cgColor)
            context.fill(CGRect(x: 0, y: 0, width: 500, height: 250))
            let original = try XCTUnwrap(context.makeImage())
            let line = ScreenshotTranslationLine(
                text: "Original five-line paragraph",
                bounds: CGRect(x: 0.10, y: 0.20, width: 0.78, height: 0.56),
                lineHeight: 0.072
            )
            let short = "译文会按原段落的宽度自动换行，并适当放大字号，尽量利用整段可用空间。"
            let long = String(repeating: short, count: 4)
            for translation in [short, long] {
                let result = try ScreenshotTranslation.render(image: original, lines: [line], translations: [translation])
                let bitmap = NSBitmapImageRep(cgImage: result)
                let occupiedRows = (30..<225).filter { y in
                    (0..<500).contains { x in
                        guard let color = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.sRGB) else { return false }
                        return color.redComponent < 0.4
                    }
                }
                let first = try XCTUnwrap(occupiedRows.first)
                let last = try XCTUnwrap(occupiedRows.last)
                XCTAssertGreaterThanOrEqual(last - first, 105, "Glyphs should occupy at least 75% of the paragraph height")
                XCTAssertGreaterThanOrEqual(first, 59, "Translation should stay in the paragraph")
                XCTAssertLessThanOrEqual(last, 200, "Translation should stay in the paragraph")
            }
        }
    }

    func testTranslatedTextOnlyChangesItsRecognitionRegion() async throws {
        try await MainActor.run {
            let context = try XCTUnwrap(CGContext(
                data: nil, width: 160, height: 100, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ))
            context.setFillColor(NSColor.white.cgColor)
            context.fill(CGRect(x: 0, y: 0, width: 160, height: 100))
            context.setFillColor(NSColor.black.cgColor)
            context.fill(CGRect(x: 20, y: 70, width: 80, height: 20))
            let original = try XCTUnwrap(context.makeImage())
            let line = ScreenshotTranslationLine(text: "Original", bounds: CGRect(x: 0.125, y: 0.7, width: 0.5, height: 0.2))
            let result = try ScreenshotTranslation.render(image: original, lines: [line], translations: ["Translated"])
            let bitmap = NSBitmapImageRep(cgImage: result)

            XCTAssertEqual(result.width, original.width)
            XCTAssertEqual(result.height, original.height)
            let region = (10..<30).flatMap { y in
                (20..<100).compactMap { x in bitmap.colorAt(x: x, y: y)?.usingColorSpace(.sRGB)?.redComponent }
            }
            XCTAssertTrue(region.contains { $0 < 0.4 }, "Translated glyphs should remain visible")
            XCTAssertTrue(region.contains { $0 > 0.95 }, "The old glyphs should be covered")
            let mirrored = (70..<90).flatMap { y in
                (20..<100).compactMap { x in bitmap.colorAt(x: x, y: y)?.usingColorSpace(.sRGB)?.redComponent }
            }
            XCTAssertTrue(mirrored.allSatisfy { $0 > 0.95 })
        }
    }
}

private final class PasteTrackingEditor: NSTextView {
    override func paste(_ sender: Any?) {
        string = "Paste test"
    }
}
