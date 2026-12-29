import SwiftUI
import AVKit

@main
struct FullScreenTests {
    @MainActor static func find(_ view: NSView) -> AVPlayerView? {
        if let movie = view as? AVPlayerView { return movie }
        for child in view.subviews { if let movie = find(child) { return movie } }
        return nil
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
            for _ in 0..<2 {
                let inline = MovieView(player: player, onOpenPreview: {
                    controller.present(MovieView(player: player), activate: false) {}
                }).makePlayerView()
                library.contentView = inline
                library.layoutIfNeeded()
                try? await Task.sleep(for: .milliseconds(150))
                @MainActor func click(_ count: Int) {
                    let center = CGPoint(x: inline.bounds.midX, y: inline.bounds.midY)
                    let target = inline.hitTest(center) as! VideoClickSurface
                    target.mouseDown(with: NSEvent.mouseEvent(with: .leftMouseDown, location: center,
                        modifierFlags: [], timestamp: 0, windowNumber: library.windowNumber, context: nil,
                        eventNumber: count, clickCount: count, pressure: 1)!)
                }
                click(1)
                precondition(!controller.isOpen && inline.controlsStyle == .none)
                click(1)
                precondition(!controller.isOpen && inline.controlsStyle == .inline)
                click(1)
                click(2)
                precondition(controller.isOpen && inline.controlsStyle == .inline)
                inline.player = nil
                library.contentView = nil
                controller.close()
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
            for (full, useButton) in [(true, true), (false, false), (true, false), (false, true)] {
                let surface = movie.contentOverlayView!.subviews.compactMap { $0 as? VideoClickSurface }.first!
                @MainActor func click(_ count: Int) {
                    let event = NSEvent.mouseEvent(with: .leftMouseDown, location: CGPoint(x: 180, y: 120),
                        modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil,
                        eventNumber: count, clickCount: count, pressure: 1)!
                    surface.mouseDown(with: event)
                }
                click(1)
                precondition(movie.controlsStyle == .none && surface.expandButton.isHidden)
                click(1)
                precondition(movie.controlsStyle == .inline && !surface.expandButton.isHidden)
                if useButton {
                    surface.expandButton.performClick(nil)
                } else {
                    click(1)
                    click(2)
                }
                try? await Task.sleep(for: .seconds(1.6))
                let current = find(window.contentView!)
                let success = window.styleMask.contains(.fullScreen) == full &&
                    controller.presentation.fullScreen == full &&
                    current === movie && movie.controlsStyle == .inline && !movie.showsFullScreenToggleButton &&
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
