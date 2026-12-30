import AppKit
import Testing
@testable import SuperScreenshot

@MainActor
struct MosaicReplacementTests {
    @Test func mosaicUsesCurrentImageAfterReplacement() throws {
        let frame = CGRect(x: 0, y: 0, width: 200, height: 200)
        func solid(_ color: NSColor) -> CGImage {
            let context = CGContext(data: nil, width: 200, height: 200, bitsPerComponent: 8,
                                    bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            context.setFillColor(color.cgColor)
            context.fill(frame)
            return context.makeImage()!
        }
        let view = ScreenshotEditorView(frame: frame, image: solid(.red), imagePadding: 0)
        view.drawsBaseImage = false
        view.mode = .mosaic
        func click(_ type: NSEvent.EventType) -> NSEvent {
            NSEvent.mouseEvent(with: type, location: CGPoint(x: 100, y: 100), modifierFlags: [],
                               timestamp: 0, windowNumber: 0, context: nil, eventNumber: 0,
                               clickCount: 1, pressure: 1)!
        }
        view.mouseDown(with: click(.leftMouseDown))
        view.mouseUp(with: click(.leftMouseUp))
        func center() throws -> NSColor {
            let bitmap = NSBitmapImageRep(cgImage: try #require(view.renderedImage()))
            return try #require(bitmap.colorAt(x: 100, y: 100)?.usingColorSpace(.deviceRGB))
        }
        #expect(try center().redComponent > 0.9)
        view.replaceImage(solid(.blue), annotationOffset: .zero)
        #expect(try center().blueComponent > 0.9)
        #expect(try center().redComponent < 0.1)
    }
}
