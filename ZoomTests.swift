import AppKit

@main
struct ZoomTests {
    @MainActor static func main() {
        let view = PhotoCanvas(frame: CGRect(x: 0, y: 0, width: 800, height: 600))
        view.image = NSImage(size: CGSize(width: 1600, height: 1200))
        view.setZoom(2, around: CGPoint(x: 500, y: 400))
        precondition(view.offset == CGPoint(x: -100, y: -100))
        view.pan(dx: 150, dy: 90)
        precondition(view.offset == CGPoint(x: 50, y: -10))
        view.pan(dx: 1000, dy: -1000)
        precondition(view.offset == CGPoint(x: 400, y: -300))
        view.setZoom(0.5)
        precondition(view.zoom == 1 && view.offset == .zero)
        view.setZoom(20)
        precondition(view.zoom == 12)
        _ = NSApplication.shared
        var opened = 0
        view.click = { opened += 1 }
        func event(_ type: NSEvent.EventType, _ x: CGFloat, count: Int = 1) -> NSEvent {
            NSEvent.mouseEvent(with: type, location: CGPoint(x: x, y: 120), modifierFlags: [],
                timestamp: 0, windowNumber: 0, context: nil, eventNumber: 1, clickCount: count, pressure: 1)!
        }
        view.mouseDown(with: event(.leftMouseDown, 100))
        view.mouseDragged(with: event(.leftMouseDragged, 180))
        view.mouseUp(with: event(.leftMouseUp, 180))
        precondition(opened == 0)
        for scale: CGFloat in [2, 1] {
            view.setZoom(scale)
            view.mouseDown(with: event(.leftMouseDown, 100))
            view.mouseUp(with: event(.leftMouseUp, 101))
        }
        precondition(opened == 2)
        view.mouseDown(with: event(.leftMouseDown, 100, count: 2))
        precondition(opened == 3)
        var dismissed = false
        view.doubleClick = { dismissed = true }
        view.mouseDown(with: event(.leftMouseDown, 100, count: 2))
        precondition(dismissed && opened == 3)
        print("Single and double clicks, drag suppression, zoom, pan, bounds and fit passed")
    }
}
