import SwiftUI
import AppKit

// The view draws in points. The photo keeps its aspect ratio at every scale.
final class PhotoCanvas: NSView {
    var image: NSImage? { didSet { clampOffset(); needsDisplay = true } }
    var click: (() -> Void)?
    var doubleClick: (() -> Void)?
    private var dragged = false
    private(set) var zoom: CGFloat = 1
    private(set) var offset = CGPoint.zero
    private var dragStart: CGPoint?
    private var initialOffset = CGPoint.zero

    override var isOpaque: Bool { true }
    private var photoSize: CGSize {
        guard let size = image?.size, size.width > 0, size.height > 0 else { return .zero }
        let scale = min(bounds.width / size.width, bounds.height / size.height) * zoom
        return CGSize(width: size.width * scale, height: size.height * scale)
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.black.setFill()
        bounds.fill()
        let size = photoSize
        let rect = CGRect(x: bounds.midX + offset.x - size.width / 2,
                          y: bounds.midY + offset.y - size.height / 2, width: size.width, height: size.height)
        NSGraphicsContext.current?.imageInterpolation = .high
        image?.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1)
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        clampOffset()
        needsDisplay = true
    }

    private func clampOffset() {
        let size = photoSize
        let x = max(0, (size.width - bounds.width) / 2)
        let y = max(0, (size.height - bounds.height) / 2)
        offset.x = min(x, max(-x, offset.x))
        offset.y = min(y, max(-y, offset.y))
    }

    func setZoom(_ value: CGFloat, around location: CGPoint? = nil) {
        let center = CGPoint(x: bounds.midX, y: bounds.midY)
        let point = location ?? center
        let scale = min(12, max(1, value))
        let ratio = scale / zoom
        offset.x = (point.x - center.x) * (1 - ratio) + offset.x * ratio
        offset.y = (point.y - center.y) * (1 - ratio) + offset.y * ratio
        zoom = scale
        clampOffset()
        needsDisplay = true
        window?.invalidateCursorRects(for: self)
    }

    func pan(dx: CGFloat, dy: CGFloat) {
        offset.x += dx
        offset.y += dy
        clampOffset()
        needsDisplay = true
    }

    override func magnify(with event: NSEvent) {
        setZoom(zoom * (1 + event.magnification), around: convert(event.locationInWindow, from: nil))
    }

    override func scrollWheel(with event: NSEvent) {
        if event.hasPreciseScrollingDeltas && !event.modifierFlags.contains(.option) &&
            (!event.phase.isEmpty || !event.momentumPhase.isEmpty) {
            pan(dx: event.scrollingDeltaX, dy: -event.scrollingDeltaY)
        } else {
            let speed: CGFloat = event.hasPreciseScrollingDeltas ? 0.008 : 0.16
            let amount = event.scrollingDeltaY * (event.isDirectionInvertedFromDevice ? -1 : 1)
            setZoom(zoom * exp(amount * speed), around: convert(event.locationInWindow, from: nil))
        }
    }

    override func resetCursorRects() {
        if zoom > 1 { addCursorRect(bounds, cursor: .openHand) }
    }
    override func mouseDown(with event: NSEvent) {
        dragStart = nil
        if event.clickCount == 2 { (doubleClick ?? click)?(); return }
        guard event.clickCount == 1 else { return }
        dragged = false
        dragStart = event.locationInWindow
        initialOffset = offset
        if zoom > 1 { NSCursor.closedHand.set() }
    }
    override func mouseDragged(with event: NSEvent) {
        guard let start = dragStart else { return }
        let dx = event.locationInWindow.x - start.x
        let dy = event.locationInWindow.y - start.y
        guard dragged || hypot(dx, dy) >= 3 else { return }
        dragged = true
        guard zoom > 1 else { return }
        offset = initialOffset
        pan(dx: dx, dy: dy)
    }
    override func mouseUp(with event: NSEvent) {
        guard let start = dragStart else { return }
        dragStart = nil
        if zoom > 1 { NSCursor.openHand.set() }
        let end = event.locationInWindow
        if !dragged && hypot(end.x - start.x, end.y - start.y) < 3 { click?() }
    }
}

struct ZoomPhoto: NSViewRepresentable {
    let image: NSImage
    let name: String
    let canvas: PhotoCanvas
    var click: (() -> Void)? = nil
    var doubleClick: (() -> Void)? = nil
    func makeNSView(context: Context) -> PhotoCanvas { canvas }
    func updateNSView(_ view: PhotoCanvas, context: Context) {
        view.click = click
        view.doubleClick = doubleClick
        if view.image !== image { view.image = image }
        view.setAccessibilityElement(true)
        view.setAccessibilityRole(.image)
        view.setAccessibilityLabel(name)
    }
    static func dismantleNSView(_ view: PhotoCanvas, coordinator: ()) {
        view.click = nil
        view.doubleClick = nil
    }
}
