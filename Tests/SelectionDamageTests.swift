import AppKit
import Testing
@testable import SuperScreenshot

struct SelectionDamageTests {
    @Test func includesBorderAndDimensionsForNarrowRetinaSelection() {
        let rect = CGRect(x: 41.5, y: 65, width: 10, height: 1080)
        let dirty = SelectionDamage.frame(for: rect)
        #expect(dirty.contains(rect.insetBy(dx: -1, dy: -1)))
        let size = "10 × 1080".size(withAttributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)])
        #expect(dirty.contains(CGRect(origin: CGPoint(x: rect.minX, y: rect.maxY + 6), size: size)))
        #expect(dirty.width < 200)
    }

    @Test func coversBothPositionsWhenDragReverses() {
        let old = CGRect(x: 300, y: 200, width: 120, height: 80)
        let new = CGRect(x: 100, y: 90, width: 200, height: 110)
        let damage = SelectionDamage.frame(for: old).union(SelectionDamage.frame(for: new))
        #expect(damage.contains(old.union(new)))
        #expect(damage.contains(CGPoint(x: 315, y: 290)))
        #expect(damage.contains(CGPoint(x: 130, y: 210)))
        #expect(!damage.contains(CGPoint(x: 900, y: 900)))
    }
}
