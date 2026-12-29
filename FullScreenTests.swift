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
            controller.present(MovieView(player: player), activate: true) {}
            guard let window = controller.window else { fatalError() }
            app.activate()
            try? await Task.sleep(for: .milliseconds(500))
            await player.seek(to: CMTime(seconds: 0.3, preferredTimescale: 600))
            let time = player.currentTime()
            let movie = find(window.contentView!)!
            for full in [true, false] {
                let surface = movie.contentOverlayView!.subviews.compactMap { $0 as? VideoClickSurface }.first!
                for count in 1...2 {
                    let event = NSEvent.mouseEvent(with: .leftMouseDown, location: CGPoint(x: 180, y: 120),
                        modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil,
                        eventNumber: count, clickCount: count, pressure: 1)!
                    surface.mouseDown(with: event)
                }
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
