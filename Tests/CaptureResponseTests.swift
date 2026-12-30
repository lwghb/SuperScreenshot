import AppKit
import Testing
@testable import SuperScreenshot

@MainActor
struct CaptureResponseTests {
    private func image() -> CGImage {
        let context = CGContext(data: nil, width: 48, height: 24, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpaceCreateDeviceRGB(),
                                bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)!
        context.setFillColor(NSColor.red.cgColor)
        context.fill(CGRect(x: 0, y: 0, width: 48, height: 24))
        context.setFillColor(NSColor.blue.cgColor)
        context.fill(CGRect(x: 3, y: 7, width: 31, height: 10))
        return context.makeImage()!
    }

    @Test func retriesOnlyMissingScreensAfterFirstPass() {
        let frame = image()
        var calls: [CGDirectDisplayID] = []
        let result = ScreenCapture.freezeDisplays([1, 2, 3]) { id in
            calls.append(id)
            return id == 3 || (id == 1 && calls.count == 1) ? nil : frame
        }
        #expect(calls == [1, 2, 3, 1, 3])
        #expect(result[1] === frame && result[2] === frame)
        #expect(result[3] == nil)
    }

    @Test func unannotatedClipboardContainsOnlyTheCurrentCrop() throws {
        let source = image()
        let crop = try #require(source.cropping(to: CGRect(x: 3, y: 7, width: 31, height: 10)))
        let view = ScreenshotEditorView(frame: CGRect(x: 0, y: 0, width: 48, height: 24),
                                        image: source, imagePadding: 0)
        view.replaceImage(crop, annotationOffset: .zero)
        let output = try #require(view.renderedImage())
        #expect(output === crop)
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        board.clearContents()
        #expect(board.writeObjects([NSImage(cgImage: output, size: .zero)]))
        let data = try #require(board.data(forType: .tiff))
        let rep = try #require(NSBitmapImageRep(data: data))
        #expect(rep.pixelsWide == 31 && rep.pixelsHigh == 10)
        for y in 0..<10 {
            for x in 0..<31 {
                let color = try #require(rep.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB))
                #expect(color.blueComponent > 0.95 && color.redComponent < 0.05)
            }
        }
        view.drawsBaseImage = false
        let layer = NSBitmapImageRep(cgImage: try #require(view.renderedImage()))
        #expect(layer.colorAt(x: 0, y: 0)?.alphaComponent == 0)
    }
}
