import AppKit
import XCTest
@testable import SuperScreenshot

final class ScreenshotTranslationTests: XCTestCase {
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
