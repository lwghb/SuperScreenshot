import AppKit
import Testing
@testable import SuperScreenshot

@MainActor
struct MosaicReplacementTests {
    private func solid(_ color: NSColor) -> CGImage {
        let context = CGContext(data: nil, width: 2200, height: 200, bitsPerComponent: 8,
                                bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(color.cgColor)
        context.fill(CGRect(x: 0, y: 0, width: 2200, height: 200))
        return context.makeImage()!
    }

    private func maskedCanvas(end: CGFloat = 2150) -> ScreenshotEditorView {
        let view = ScreenshotEditorView(frame: CGRect(x: 0, y: 0, width: 2200, height: 200),
                                        image: solid(.red), imagePadding: 0)
        view.mode = .mosaic
        func event(_ type: NSEvent.EventType, _ x: CGFloat) -> NSEvent {
            NSEvent.mouseEvent(with: type, location: CGPoint(x: x, y: 100), modifierFlags: [],
                               timestamp: 0, windowNumber: 0, context: nil, eventNumber: 0,
                               clickCount: 1, pressure: 1)!
        }
        view.mouseDown(with: event(.leftMouseDown, 40))
        view.mouseUp(with: event(.leftMouseUp, end))
        return view
    }

    @Test func singleClickMasksAndNewCanvasesUseFreshPatterns() throws {
        func sample() throws -> [UInt8] {
            let view = maskedCanvas(end: 40)
            view.drawsBaseImage = false
            let image = try #require(view.renderedImage())
            let data = try #require(image.dataProvider?.data)
            let bytes = Array(data as Data)
            #expect(bytes[(100 * 2200 + 40) * 4 + 3] == 255)
            return stride(from: 8, to: 80, by: 16).map { bytes[(100 * 2200 + $0) * 4] }
        }
        let first = try sample()
        let second = try sample()
        #expect(first != second)
    }

    @Test func opaqueMaskIsIndependentOfUnderlyingPixels() async throws {
        let view = maskedCanvas()
        func pixels() throws -> [UInt8] {
            let image = try #require(view.renderedImage())
            let data = try #require(image.dataProvider?.data)
            return Array(data as Data)
        }
        let red = try pixels()
        view.replaceImage(solid(.blue), annotationOffset: .zero)
        let blue = try pixels()
        view.drawsBaseImage = false
        let overlay = try pixels()
        let (invalid, shades) = await Task.detached {
            var shades = Set<UInt8>()
            var invalid = 0
            for i in stride(from: 0, to: overlay.count, by: 4) {
                if overlay[i+3] == 0 { continue }
                if overlay[i+3] != 255 || red[i...i+3] != blue[i...i+3] || blue[i...i+3] != overlay[i...i+3] {
                    invalid += 1
                }
                shades.insert(overlay[i])
            }
            return (invalid, shades)
        }.value
        #expect(invalid == 0)
        #expect(shades.count > 8)
        #expect(overlay[3] == 0)
        #expect(red[0] != blue[0])
        #expect((40...2150).allSatisfy { overlay[(100 * 2200 + $0) * 4 + 3] == 255 })
        #expect(try pixels() == overlay)
        view.undo()
        #expect(!view.hasAnnotations)
    }
}
