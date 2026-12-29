import SwiftUI
import AVKit

private struct ReopenFixture: View {
    let controller: PreviewController
    let player: AVPlayer
    @State private var detached = false

    var body: some View {
        if detached {
            Color.black
        } else {
            MovieView(player: player, onOpenPreview: {
                detached = true
                controller.present(MovieView(player: player), activate: true) { detached = false }
            })
        }
    }
}

@main
struct FullScreenTests {
    @MainActor static func find(_ view: NSView) -> AVPlayerView? {
        if let movie = view as? AVPlayerView { return movie }
        for child in view.subviews { if let movie = find(child) { return movie } }
        return nil
    }
    // Send both halves of each click through AppKit. Calling mouseDown directly
    // bypasses event routing and can pass even when AVKit swallows the click.
    @MainActor static func click(_ movie: AVPlayerView, count: Int) async throws {
        let window = movie.window!
        let point = movie.convert(CGPoint(x: movie.bounds.midX, y: movie.bounds.midY), to: nil)
        for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
            let event = NSEvent.mouseEvent(with: type, location: point, modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber,
                context: nil, eventNumber: count, clickCount: count, pressure: 1)!
            NSApp.postEvent(event, atStart: false)
            try? await Task.sleep(for: .milliseconds(50))
        }
    }

    @MainActor static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.regular)
        Task { @MainActor in
            let key = "PlayerTest-" + UUID().uuidString
            let controller = PreviewController(frameName: key)
            let player = AVPlayer(url: URL(fileURLWithPath: CommandLine.arguments[1]))
            player.isMuted = true
            let library = NSWindow(contentRect: NSRect(x: 100, y: 100, width: 440, height: 300),
                                   styleMask: [.titled], backing: .buffered, defer: false)
            library.isReleasedWhenClosed = false
            library.contentViewController = NSHostingController(rootView:
                ReopenFixture(controller: controller, player: player))
            library.setContentSize(NSSize(width: 440, height: 300))
            library.makeKeyAndOrderFront(nil)
            app.activate()
            for _ in 0..<3 {
                try? await Task.sleep(for: .milliseconds(500))
                let inline = find(library.contentView!)!
                try? await click(inline, count: 1)
                precondition(!controller.isOpen && inline.controlsStyle == .none)
                try? await click(inline, count: 1)
                precondition(!controller.isOpen && inline.controlsStyle == .inline)
                try? await click(inline, count: 1)
                try? await click(inline, count: 2)
                try? await Task.sleep(for: .milliseconds(300))
                precondition(controller.window?.isVisible == true)
                controller.window?.performClose(nil)
                precondition(!controller.isOpen)
            }
            library.close()
            print("Single click and double-click reopening passed")
            controller.present(MovieView(player: player), activate: true) {}
            guard let window = controller.window else { fatalError() }
            app.activate()
            try? await Task.sleep(for: .milliseconds(500))
            await player.seek(to: CMTime(seconds: 0.3, preferredTimescale: 600))
            let time = player.currentTime()
            let movie = find(window.contentView!)!
            for full in [true, false] {
                try? await click(movie, count: 1)
                try? await click(movie, count: 2)
                try? await Task.sleep(for: .seconds(1.6))
                let current = find(window.contentView!)
                let success = window.styleMask.contains(.fullScreen) == full &&
                    current === movie && movie.controlsStyle == .inline && movie.showsFullScreenToggleButton &&
                    movie.player === player && player.rate == 0 && player.currentTime() == time
                print("Full screen", full, "window", window.styleMask.contains(.fullScreen), "inline", movie.controlsStyle == .inline, "same view", current === movie, "passed", success)
                if !success { controller.close(); exit(1) }
            }
            controller.close()
            NSWindow.removeFrame(usingName: key)
            app.terminate(nil)
        }
        app.run()
    }
}
