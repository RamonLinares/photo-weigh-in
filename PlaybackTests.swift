import AVKit

@main
struct PlaybackTests {
    @MainActor static func main() async throws {
        let controller = Playback()
        func format(_ tag: CFString?) -> CMFormatDescription {
            var result: CMVideoFormatDescription?
            let extensions = tag.map { [kCMFormatDescriptionExtension_LogTransferFunction as String: $0] as CFDictionary }
            let status = CMVideoFormatDescriptionCreate(allocator: nil, codecType: kCMVideoCodecType_AppleProRes422,
                width: 1920, height: 1080, extensions: extensions, formatDescriptionOut: &result)
            precondition(status == 0)
            return result!
        }
        let log = format(kCMFormatDescriptionLogTransferFunction_AppleLog)
        controller.applyMetadata([format(nil)], id: "ordinary")
        controller.applyMetadata([format(kCMFormatDescriptionLogTransferFunction_AppleLog2)], id: "log2")
        precondition(controller.graded.isEmpty)
        controller.applyMetadata([log], id: "auto")
        precondition(controller.automatic("auto"))
        controller.toggleLUT("auto")
        controller.stop()
        controller.applyMetadata([log], id: "auto")
        precondition(controller.graded.isEmpty)
        print("Metadata detection and manual override passed")
        let item = AVPlayerItem(url: URL(fileURLWithPath: CommandLine.arguments[1]))
        let poster = try await VideoPoster.frame(from: item.asset, duration: 5)
        print("Decoded preview: \(poster.width) × \(poster.height)")
        if CommandLine.arguments.count == 4 {
            precondition(poster.width == Int(CommandLine.arguments[2]))
            precondition(poster.height == Int(CommandLine.arguments[3]))
        }
        precondition(abs(LogLUT.decode(0.4882724) - 0.18) < 0.00001)
        precondition(abs(LogLUT.encode(0.18) - 0.409) < 0.001)
        let conversion = try await LogLUT.composition(item.asset)
        let converted = try await VideoPoster.frame(from: item.asset, composition: conversion, duration: 5)
        precondition(converted.width == poster.width && converted.height == poster.height)
        precondition(converted.dataProvider!.data! as Data != poster.dataProvider!.data! as Data)
        precondition(LogLUT.poster(poster) != nil)
        print("Converted video and still frame")
        controller.play(item, id: "fixture")
        for _ in 0..<100 {
            if item.currentTime().seconds > 0.1 { break }
            try await Task.sleep(for: .milliseconds(100))
        }
        guard item.currentTime().seconds > 0.1 else {
            print("Playback failed", item.error as Any)
            exit(1)
        }
        let original = controller.player
        controller.openVideo("fixture")
        precondition(controller.player === original && controller.player?.rate != 0)
        controller.toggle("fixture")
        precondition(controller.player?.rate == 0)
        precondition(!controller.graded.contains("fixture"))
        controller.applyMetadata([log], id: "fixture")
        precondition(controller.automatic("fixture"))
        for _ in 0..<100 {
            if item.videoComposition != nil { break }
            try await Task.sleep(for: .milliseconds(50))
        }
        precondition(item.videoComposition != nil && controller.player?.rate == 0)
        controller.toggleLUT("fixture")
        precondition(item.videoComposition == nil && controller.graded.isEmpty)
        let paused = item.currentTime().seconds
        controller.openVideo("fixture")
        precondition(controller.player === original)
        try await Task.sleep(for: .milliseconds(500))
        precondition(item.currentTime().seconds > paused)
        _ = NSApplication.shared
        for width: CGFloat in [310, 440, 800, 1920] {
            var enlarged = false
            var expanded = false
            let view = MovieView(player: controller.player!, onOpenPreview: width < 800 ? { enlarged = true } : nil,
                                 onEnterFullScreen: { expanded = true }).makePlayerView()
            precondition(view.controlsStyle == .inline && !view.showsFullScreenToggleButton)
            view.frame = CGRect(x: 0, y: 0, width: width, height: width * 0.6)
            let window = NSWindow(contentRect: view.frame, styleMask: [.titled], backing: .buffered, defer: false)
            window.contentView = view
            window.layoutIfNeeded()
            try await Task.sleep(for: .milliseconds(150))
            view.layoutSubtreeIfNeeded()
            guard let surface = view.contentOverlayView?.subviews.first(where: { $0 is VideoClickSurface }) as? VideoClickSurface
            else { fatalError("Missing video click target") }
            precondition(view.hitTest(CGPoint(x: width/2, y: width * 0.3)) === surface, "Video click target unreachable")
            precondition(view.hitTest(CGPoint(x: width/2, y: 12)) !== surface, "Control bar covered")
            surface.revealButton()
            view.layoutSubtreeIfNeeded()
            let button = surface.expandButton
            let center = button.convert(CGPoint(x: 16, y: 16), to: view.superview)
            precondition(view.hitTest(center) === button, "Full-screen button unreachable")
            button.performClick(nil)
            precondition(expanded && !enlarged && view.controlsStyle == .inline)
            func click(_ count: Int) {
                let event = NSEvent.mouseEvent(with: .leftMouseDown, location: CGPoint(x: width/2, y: width*0.3),
                    modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber, context: nil,
                    eventNumber: count, clickCount: count, pressure: 1)!
                surface.mouseDown(with: event)
            }
            click(1)
            precondition(!enlarged)
            precondition(view.controlsStyle == .none && button.isHidden)
            view.layoutSubtreeIfNeeded()
            precondition(view.hitTest(CGPoint(x: width/2, y: width * 0.3)) === surface, "Cannot show controls again")
            click(1)
            precondition(view.controlsStyle == .inline && view.player === original)
            if width < 800 {
                for _ in 0..<2 {
                    click(1)
                    precondition(!enlarged && view.controlsStyle == .none)
                    click(2)
                    precondition(enlarged && view.controlsStyle == .inline)
                    enlarged = false
                }
            }
            view.player = nil
            print("Playback controls passed at width", width)
        }
        controller.stop()
        precondition(controller.player == nil)
        print("Playback, pause, resume and stop passed")
    }
}
