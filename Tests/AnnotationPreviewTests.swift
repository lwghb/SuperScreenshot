import AppKit
import Testing
@testable import SuperScreenshot

@MainActor
struct AnnotationPreviewTests {
    private func event(_ type: NSEvent.EventType, _ point: CGPoint) -> NSEvent {
        NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: 0,
                           windowNumber: 0, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
    }

    private func canvas(_ mode: ScreenshotAnnotationMode, width: Int, height: Int, scale: CGFloat) -> ScreenshotEditorView {
        let source = bitmap(width, height)
        source.setFillColor(gray: 0.95, alpha: 1)
        source.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let frame = CGRect(x: 0, y: 0, width: CGFloat(width)*scale, height: CGFloat(height)*scale)
        let view = ScreenshotEditorView(frame: frame, image: source.makeImage()!, imagePadding: 0)
        view.mode = mode
        view.brushWidth = 24
        view.drawsWorkspace = false
        view.showsImageBorder = false
        return view
    }

    private func bitmap(_ width: Int, _ height: Int) -> CGContext {
        CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    }

    private func paint(_ view: ScreenshotEditorView, _ ctx: CGContext, _ rect: CGRect) {
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
        ctx.saveGState()
        ctx.clip(to: rect)
        view.draw(rect)
        ctx.restoreGState()
        ctx.flush()
    }

    @Test func partialPreviewMatchesFullRedraw() async throws {
        for mode: ScreenshotAnnotationMode in [.brush, .mosaic, .rectangle, .ellipse, .arrow] {
            for scale: CGFloat in [0.5, 1, 1.5] {
                let view = canvas(mode, width: 480, height: 320, scale: scale)
                let width = Int(view.bounds.width), height = Int(view.bounds.height)
                let partial = bitmap(width, height), full = bitmap(width, height)
                view.mouseDown(with: event(.leftMouseDown, CGPoint(x: 210*scale, y: 120*scale)))
                paint(view, partial, view.bounds)
                for p in [CGPoint(x: 230, y: 120), CGPoint(x: 450, y: 240), CGPoint(x: 120, y: 270),
                          CGPoint(x: 4, y: 4), CGPoint(x: 175, y: 98)] {
                    // Share the main actor with timer-driven AppKit tests.
                    await Task.yield()
                    let damage = try #require(view.extendPreview(to: p))
                    if p.x == 230 {
                        #expect(damage.width < view.bounds.width / 2 && damage.height < view.bounds.height / 2)
                    }
                    #expect(view.extendPreview(to: p) == nil)
                    paint(view, partial, damage)
                    paint(view, full, view.bounds)
                    let match = memcmp(partial.data!, full.data!, height * full.bytesPerRow) == 0
                    #expect(match, "mode \(mode) scale \(scale) point \(p)")
                }
            }
        }
    }

    @Test func fastMosaicTurnCoversCornerWithoutCuttingAcross() throws {
        let view = canvas(.mosaic, width: 480, height: 320, scale: 1)
        view.drawsBaseImage = false
        view.mouseDown(with: event(.leftMouseDown, CGPoint(x: 50, y: 50)))
        view.mouseDragged(with: event(.leftMouseDragged, CGPoint(x: 350, y: 50)))
        view.mouseUp(with: event(.leftMouseUp, CGPoint(x: 350, y: 250)))
        let bitmap = NSBitmapImageRep(cgImage: try #require(view.renderedImage()))
        #expect(bitmap.colorAt(x: 350, y: 269)?.alphaComponent == 1)
        #expect(bitmap.colorAt(x: 200, y: 169)?.alphaComponent == 0)
    }
}
