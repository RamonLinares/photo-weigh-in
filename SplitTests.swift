import AppKit
import SwiftUI

struct WidthProbe: NSViewRepresentable {
    let probe: NSView
    func makeNSView(context: Context) -> NSView { probe }
    func updateNSView(_ view: NSView, context: Context) {}
}

@main
struct SplitTests {
    @MainActor static func main() {
        _ = NSApplication.shared
        for width: CGFloat in [840, 1010, 1440, 2200] {
            for delta: CGFloat in [-5000, -120, 0, 100, 5000] {
                let split = PaneWidths(width: width, fraction: 0.56, translation: delta)
                precondition(split.list >= 480 && split.preview >= 350)
                precondition(split.list + split.preview + PaneWidths.divider == width)
                let fraction = split.list / (split.list + split.preview)
                let restored = PaneWidths(width: width, fraction: fraction)
                precondition(restored.list == split.list && restored.preview == split.preview)
            }
        }
        let defaults = UserDefaults(suiteName: "SplitTests-\(UUID().uuidString)")!
        defaults.set(0.61, forKey: "libraryListFraction")
        let list = NSView()
        let detail = NSView()
        func split() -> some View {
            LibrarySplit {
                WidthProbe(probe: list)
            } detail: {
                WidthProbe(probe: detail)
            }.frame(width: 1010, height: 600).defaultAppStorage(defaults)
        }
        let host = NSHostingView(rootView: split())
        host.frame = NSRect(x: 0, y: 0, width: 1010, height: 600)
        let key = "SplitPreviewTest-" + UUID().uuidString
        defer { NSWindow.removeFrame(usingName: key) }
        let controller = PreviewController(frameName: key)
        for detached in [false, true, false] {
            if detached {
                controller.present(Text("Media Preview"), activate: false) {}
            } else {
                controller.close()
            }
            precondition(controller.isOpen == detached)
            host.rootView = split()
            host.layoutSubtreeIfNeeded()
            print("Detached:", detached, "list:", list.frame.width, "preview:", detail.frame.width)
            precondition(list.frame.width == 610)
            precondition(detail.frame.width == 390)
        }
        defaults.removeObject(forKey: "libraryListFraction")
        print("Split limits, persistent side panel and restoration passed")
    }
}
