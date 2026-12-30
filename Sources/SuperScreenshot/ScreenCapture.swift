import AppKit
import CoreGraphics
import ScreenCaptureKit

enum ScreenCaptureError: LocalizedError {
    case displayNotFound
    case captureFailed
    var errorDescription: String? {
        switch self {
        case .displayNotFound: return L("没有找到要截图的显示器。")
        case .captureFailed: return L("系统未能读取屏幕内容，请检查屏幕录制权限。")
        }
    }
}

struct ScreenCaptureSession: @unchecked Sendable {
    let displayID: CGDirectDisplayID
    let sourceRect: CGRect
    let scale: CGFloat

    func capture() async throws -> CGImage {
        if #available(macOS 14.0, *) {
            return try await captureWithScreenCaptureKit()
        }
        guard let image = CGDisplayCreateImage(displayID, rect: sourceRect) else {
            throw ScreenCaptureError.captureFailed
        }
        return image
    }

    @available(macOS 14.0, *)
    private func captureWithScreenCaptureKit() async throws -> CGImage {
        let content = try await SCShareableContent.current
        guard let display = content.displays.first(where: { $0.displayID == displayID }) else {
            throw ScreenCaptureError.displayNotFound
        }
        let filter = SCContentFilter(
            display: display,
            excludingApplications: [],
            exceptingWindows: []
        )
        let configuration = SCStreamConfiguration()
        configuration.sourceRect = sourceRect
        let pixelSize = ScreenCapture.pixelSize(for: sourceRect, scale: scale)
        configuration.width = pixelSize.width
        configuration.height = pixelSize.height
        configuration.showsCursor = false
        return try await SCScreenshotManager.captureImage(
            contentFilter: filter,
            configuration: configuration
        )
    }
}

enum ScreenCapture {
    static func freezeDisplays(
        _ ids: [CGDirectDisplayID],
        capture: (CGDirectDisplayID) -> CGImage? = { CGDisplayCreateImage($0) }
    ) -> [CGDirectDisplayID: CGImage] {
        var snapshots: [CGDirectDisplayID: CGImage] = [:]
        for id in ids where snapshots[id] == nil {
            snapshots[id] = capture(id)
        }
        // Retry a transient miss before any overlay appears, so sampling and
        // cropping use the same frozen frame even on a secondary screen.
        for id in ids where snapshots[id] == nil {
            snapshots[id] = capture(id)
        }
        return snapshots
    }

    static func crop(_ snapshot: CGImage, to rect: CGRect, on screen: NSScreen) -> CGImage? {
        crop(snapshot, to: rect, on: screen.frame)
    }

    static func crop(_ snapshot: CGImage, to rect: CGRect, on screenFrame: CGRect) -> CGImage? {
        guard screenFrame.width > 0, screenFrame.height > 0 else { return nil }
        let scaleX = CGFloat(snapshot.width) / screenFrame.width
        let scaleY = CGFloat(snapshot.height) / screenFrame.height
        // The snapshot, rather than NSScreen, is the source of truth here.
        // On a Retina display a half-point selection maps to an odd number of
        // pixels.  Aligning this conversion at 1× expanded 513.5pt to 514pt,
        // while the editor window correctly used 1027 backing pixels.
        let alignmentScale = max(1, max(scaleX, scaleY))
        let sourceRect = displayRect(for: rect, screenFrame: screenFrame, scale: alignmentScale)
        let epsilon: CGFloat = 0.000_001
        let pixelRect = CGRect(
            x: floor(sourceRect.minX * scaleX + epsilon),
            y: floor(sourceRect.minY * scaleY + epsilon),
            width: ceil(sourceRect.maxX * scaleX - epsilon) - floor(sourceRect.minX * scaleX + epsilon),
            height: ceil(sourceRect.maxY * scaleY - epsilon) - floor(sourceRect.minY * scaleY + epsilon)
        ).intersection(CGRect(x: 0, y: 0, width: snapshot.width, height: snapshot.height))
        guard !pixelRect.isNull, pixelRect.width > 0, pixelRect.height > 0 else { return nil }
        CaptureDiagnostics.selection(
            "crop screen=\(screenFrame.debugDescription) selection=\(rect.debugDescription) source=\(sourceRect.debugDescription) snapshot=\(snapshot.width)x\(snapshot.height) scale=\(scaleX)x\(scaleY) pixels=\(pixelRect.debugDescription)"
        )
        return snapshot.cropping(to: pixelRect)
    }

    static func displayID(for screen: NSScreen) -> CGDirectDisplayID? {
        (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)
            .map { CGDirectDisplayID($0.uint32Value) }
    }
    static func displayRect(for rect: CGRect, on screen: NSScreen) -> CGRect {
        displayRect(for: rect, screenFrame: screen.frame, scale: screen.backingScaleFactor)
    }
    static func displayRect(for rect: CGRect, screenFrame: CGRect, scale: CGFloat = 1) -> CGRect {
        pixelAligned(
            CGRect(x: rect.minX - screenFrame.minX, y: screenFrame.maxY - rect.maxY,
                   width: rect.width, height: rect.height),
            scale: scale
        )
    }
    static func pixelAligned(_ rect: CGRect, scale: CGFloat) -> CGRect {
        let scale = max(1, scale)
        // CGRect arithmetic (especially the AppKit ↔ display Y flip) can turn
        // an exact 0.5-point Retina edge into 0.499999999… .  Without this
        // tiny tolerance, a second alignment floors that edge to the previous
        // backing pixel while the editor window rounds it to the next one.
        let epsilon: CGFloat = 0.000_001
        // A selection can land between backing pixels on Retina displays.  Do
        // not round each edge independently: that makes the captured region
        // randomly jump one pixel inward or outward.  Cover the entire
        // requested rectangle on the backing-pixel grid instead.
        let minX = floor(rect.minX * scale + epsilon) / scale
        let minY = floor(rect.minY * scale + epsilon) / scale
        let maxX = ceil(rect.maxX * scale - epsilon) / scale
        let maxY = ceil(rect.maxY * scale - epsilon) / scale
        return CGRect(x: minX, y: minY, width: max(0, maxX - minX), height: max(0, maxY - minY))
    }

    /// AppKit's borderless editor window is placed on the logical-point grid,
    /// even on a Retina screen.  A half-point selection can therefore produce
    /// a correctly cropped image but a window shifted by one backing pixel.
    /// Expand to the window grid before handing a selection to the editor.
    static func editorAligned(_ rect: CGRect) -> CGRect {
        pixelAligned(rect, scale: 1)
    }
    static func pixelSize(for sourceRect: CGRect, scale: CGFloat) -> (width: Int, height: Int) {
        (
            width: max(1, Int((sourceRect.width * scale).rounded())),
            height: max(1, Int((sourceRect.height * scale).rounded()))
        )
    }
    static func makeSession(
        displayID: CGDirectDisplayID,
        sourceRect: CGRect,
        scale: CGFloat
    ) async throws -> ScreenCaptureSession {
        ScreenCaptureSession(
            displayID: displayID,
            sourceRect: sourceRect,
            scale: scale
        )
    }
}
