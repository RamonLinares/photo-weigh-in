import AppKit
import SwiftUI

@main
struct WindowTests {
    @MainActor static func main() {
        _ = NSApplication.shared
        let key = "WeighWindowTest-" + UUID().uuidString
        defer { NSWindow.removeFrame(usingName: key) }
        let controller = PreviewController(frameName: key)
        var closed = false
        controller.present(Text("Photo"), activate: false) { closed = true }
        guard let window = controller.window else { fatalError("Missing window") }
        precondition(window.parent == nil && window.sheetParent == nil && window.isMovable)
        precondition(window.styleMask.contains([.titled, .resizable, .closable, .miniaturizable]))
        let rect = window.frame.insetBy(dx: 30, dy: 20).offsetBy(dx: 12, dy: -8).integral
        window.setFrame(rect, display: false)
        let saved = window.frame
        controller.present(Text("Video"), activate: false) { closed = true }
        precondition(controller.window === window && window.frame == saved)
        controller.locked = true
        precondition(!controller.windowShouldClose(window))
        controller.locked = false
        controller.close()
        precondition(closed && !controller.isOpen)
        controller.present(Text("Reopened"), activate: false) {}
        guard let restored = controller.window else { fatalError("Missing restored window") }
        print("Saved", saved, "restored", restored.frame)
        precondition(restored.frame == saved)
        controller.close()
        print("Independent window, reuse, resize, movement, close and restoration tests passed")
    }
}
