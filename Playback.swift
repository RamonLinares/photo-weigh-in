import AVKit
import Photos
import SwiftUI

@MainActor
final class Playback: ObservableObject {
    private(set) var activeID: String?
    @Published private(set) var player: AVPlayer?
    @Published private(set) var loading = false
    @Published private(set) var progress: Double = 0
    @Published private(set) var error: String?
    private var request: PHImageRequestID?
    private var generation = 0
    private var observation: NSKeyValueObservation?
    private var failure: NSObjectProtocol?
    @Published private(set) var graded = Set<String>()
    @Published var lutFailure: String?
    private var originalComposition: AVVideoComposition?
    private var lutTask: Task<Void, Never>?

    private var overrides = Set<String>()
    private var detection: Task<Void, Never>?

    func automatic(_ id: String) -> Bool { graded.contains(id) && !overrides.contains(id) }

    func inspect(_ asset: AVAsset, id: String) async {
        guard !overrides.contains(id), !graded.contains(id),
              let track = try? await asset.loadTracks(withMediaType: .video).first,
              let formats = try? await track.load(.formatDescriptions), !Task.isCancelled else { return }
        applyMetadata(formats, id: id)
    }

    func applyMetadata(_ formats: [CMFormatDescription], id: String) {
        // A manual choice wins even if a pending metadata request finishes later.
        guard !overrides.contains(id), !graded.contains(id), !formats.isEmpty,
              formats.allSatisfy({ format in
                  let tag = CMFormatDescriptionGetExtension(format,
                      extensionKey: kCMFormatDescriptionExtension_LogTransferFunction) as? String
                  return tag == (kCMFormatDescriptionLogTransferFunction_AppleLog as String)
              }) else { return }
        graded.insert(id)
        if activeID == id, let item = player?.currentItem { updateLUT(item, id: id) }
    }

    func toggleLUT(_ id: String) {
        overrides.insert(id)
        if graded.contains(id) { graded.remove(id) } else { graded.insert(id) }
        if activeID == id, let item = player?.currentItem { updateLUT(item, id: id) }
    }

    private func updateLUT(_ item: AVPlayerItem, id: String) {
        lutTask?.cancel()
        guard graded.contains(id) else {
            item.videoComposition = originalComposition
            return
        }
        lutTask = Task { [weak self] in
            do {
                let composition = try await LogLUT.composition(item.asset)
                guard !Task.isCancelled, self?.player?.currentItem === item else { return }
                item.videoComposition = composition
            } catch {
                guard !Task.isCancelled, let self, self.player?.currentItem === item else { return }
                self.graded.remove(id)
                self.lutFailure = id
            }
        }
    }

    func stop() {
        detection?.cancel()
        detection = nil
        lutTask?.cancel()
        lutTask = nil
        originalComposition = nil
        activeID = nil
        generation += 1
        if let request { PHImageManager.default().cancelImageRequest(request) }
        request = nil
        observation = nil
        if let failure { NotificationCenter.default.removeObserver(failure) }
        failure = nil
        player?.pause()
        player = nil
        loading = false
        progress = 0
        error = nil
    }

    private func fail() {
        stop()
        error = "Couldn’t load video. Check your connection or try Photos."
    }

    func openVideo(_ id: String) {
        if activeID == id, loading { return }
        if activeID == id, let player, player.timeControlStatus != .paused { return }
        toggle(id)
    }

    func toggle(_ id: String) {
        if let activeID, activeID != id { stop() }
        if let player {
            if player.timeControlStatus == .paused {
                if let item = player.currentItem, item.currentTime() >= item.duration {
                    player.seek(to: .zero)
                }
                player.play()
            } else { player.pause() }
            return
        }
        if loading { stop(); return }
        guard let asset = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil).firstObject
        else { fail(); return }
        stop()
        activeID = id
        loading = true
        let token = generation
        let options = PHVideoRequestOptions()
        options.isNetworkAccessAllowed = true
        options.deliveryMode = .highQualityFormat
        options.progressHandler = { [weak self] value, _, _, _ in
            DispatchQueue.main.async {
                guard let self, self.generation == token, self.loading else { return }
                self.progress = value
            }
        }
        request = PHImageManager.default().requestPlayerItem(forVideo: asset, options: options) {
            [weak self] item, _ in
            DispatchQueue.main.async {
                guard let self, self.generation == token else { return }
                self.request = nil
                guard let item else { self.fail(); return }
                self.play(item, id: id)
            }
        }
    }

    func play(_ item: AVPlayerItem, id: String? = nil) {
        stop()
        activeID = id
        let token = generation
        let player = AVPlayer(playerItem: item)
        self.player = player
        originalComposition = item.videoComposition
        if let id {
            if graded.contains(id) { updateLUT(item, id: id) }
            else {
                detection = Task { [weak self] in await self?.inspect(item.asset, id: id) }
            }
        }
        observation = item.observe(\.status, options: [.initial, .new]) { [weak self] item, _ in
            if item.status == .failed {
                DispatchQueue.main.async {
                    guard let self, self.generation == token else { return }
                    self.fail()
                }
            }
        }
        failure = NotificationCenter.default.addObserver(forName: AVPlayerItem.failedToPlayToEndTimeNotification,
            object: item, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.generation == token else { return }
                self.fail()
            }
        }
        player.play()
    }
}

// AVKit places the content overlay behind the controls, so only clicks on
// the picture open the viewer or toggle its controls. Scrubbing and volume clicks stay with AVKit.
final class VideoClickSurface: NSView {
    weak var playerView: AVPlayerView?
    var onOpenPreview: (() -> Void)?

    var onEnterFullScreen: (() -> Void)?
    private(set) lazy var expandButton: NSButton = {
        let button = NSButton(title: "", target: self, action: #selector(expand))
        button.isBordered = false
        button.contentTintColor = .white
        button.wantsLayer = true
        button.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.65).cgColor
        button.layer?.cornerRadius = 16
        button.isHidden = true
        button.translatesAutoresizingMaskIntoConstraints = false
        return button
    }()

    func installExpandButton() {
        addSubview(expandButton)
        NSLayoutConstraint.activate([
            expandButton.widthAnchor.constraint(equalToConstant: 32),
            expandButton.heightAnchor.constraint(equalToConstant: 32),
            expandButton.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
            expandButton.topAnchor.constraint(equalTo: topAnchor, constant: 12)
        ])
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.inVisibleRect, .activeInActiveApp,
            .mouseEnteredAndExited, .mouseMoved], owner: self))
    }

    @objc private func expand() {
        hideButton()
        if let onEnterFullScreen { onEnterFullScreen() }
        else { window?.toggleFullScreen(nil) }
    }

    @objc private func hideButton() { expandButton.isHidden = true }

    func revealButton() {
        guard playerView?.controlsStyle == .inline else { return }
        let exiting = onEnterFullScreen == nil && window?.styleMask.contains(.fullScreen) == true
        let title = exiting ? "Exit Full Screen" : "Enter Full Screen"
        if expandButton.toolTip != title {
            let symbol = exiting ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right"
            expandButton.image = NSImage(systemSymbolName: symbol, accessibilityDescription: title)
            expandButton.toolTip = title
            expandButton.setAccessibilityLabel(title)
        }
        expandButton.isHidden = false
        NSObject.cancelPreviousPerformRequests(withTarget: self, selector: #selector(hideButton), object: nil)
        perform(#selector(hideButton), with: nil, afterDelay: 2.5)
    }

    override func mouseEntered(with event: NSEvent) { revealButton() }
    override func mouseMoved(with event: NSEvent) { revealButton() }
    override func mouseExited(with event: NSEvent) { hideButton() }

    override func hitTest(_ point: NSPoint) -> NSView? {
        // AVKit may fade its inline bar. Leave that strip available for scrubbing.
        if let playerView, let superview, playerView.controlsStyle != .none {
            let location = playerView.convert(point, from: superview)
            if location.y < 48 { return nil }
        }
        return super.hitTest(point)
    }

    func toggleControls() {
        guard let playerView else { return }
        playerView.controlsStyle = playerView.controlsStyle == .none ? .inline : .none
        if playerView.controlsStyle == .none { hideButton() } else { revealButton() }
    }

    override func mouseDown(with event: NSEvent) {
        switch event.clickCount {
        case 1:
            toggleControls()
        case 2:
            // Restore the state from before the first click of the pair.
            toggleControls()
            if let onOpenPreview { onOpenPreview() }
            else { window?.toggleFullScreen(nil) }
        default: break
        }
    }
}

struct MovieView: NSViewRepresentable {
    let player: AVPlayer
    var onOpenPreview: (() -> Void)? = nil
    var onEnterFullScreen: (() -> Void)? = nil
    func makeNSView(context: Context) -> AVPlayerView { makePlayerView() }

    func makePlayerView() -> AVPlayerView {
        let view = AVPlayerView()
        view.controlsStyle = .inline
        // AVKit's full-screen presentation forces floating controls. Expand the
        // preview window instead so the inline bar and picture gestures survive.
        view.showsFullScreenToggleButton = false
        view.player = player
        if let overlay = view.contentOverlayView {
            let surface = VideoClickSurface(frame: overlay.bounds)
            surface.playerView = view
            surface.onOpenPreview = onOpenPreview
            surface.autoresizingMask = [.width, .height]
            overlay.addSubview(surface)
            surface.onEnterFullScreen = onEnterFullScreen
            surface.installExpandButton()
        }
        return view
    }
    func updateNSView(_ view: AVPlayerView, context: Context) {
        if view.player !== player { view.player = player }
        let surface = view.contentOverlayView?.subviews.first { $0 is VideoClickSurface } as? VideoClickSurface
        surface?.onOpenPreview = onOpenPreview
        surface?.onEnterFullScreen = onEnterFullScreen
    }
    func sizeThatFits(_ proposal: ProposedViewSize, nsView: AVPlayerView, context: Context) -> CGSize? {
        proposal.replacingUnspecifiedDimensions(by: CGSize(width: 320, height: 180))
    }
}

@MainActor
final class VideoPoster: ObservableObject {
    @Published private(set) var image: NSImage?
    private var work: Task<Void, Never>?
    private var request: PHImageRequestID?
    private var generation = 0

    static func frame(from asset: AVAsset, composition: AVVideoComposition? = nil,
                      duration: Double) async throws -> CGImage {
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.videoComposition = composition
        generator.maximumSize = CGSize(width: 3840, height: 3840)
        let time = CMTime(seconds: min(0.5, max(0, duration * 0.1)), preferredTimescale: 600)
        return try await generator.image(at: time).image
    }

    func cancel() {
        generation += 1
        work?.cancel()
        work = nil
        if let request { PHImageManager.default().cancelImageRequest(request) }
        request = nil
    }

    private var original: NSImage?
    private var graded = false

    func setGraded(_ enabled: Bool) {
        graded = enabled
        if enabled, let frame = original?.cgImage(forProposedRect: nil, context: nil, hints: nil),
           let converted = LogLUT.poster(frame) {
            image = NSImage(cgImage: converted, size: .zero)
        } else { image = original }
    }

    func load(_ asset: PHAsset, playback: Playback) {
        let id = asset.localIdentifier
        original = nil
        graded = playback.graded.contains(id)
        cancel()
        image = nil
        let token = generation
        // Avoid decoding video frames for rows passed while holding an arrow key.
        work = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled, let self, self.generation == token else { return }
            let options = PHVideoRequestOptions()
            options.deliveryMode = .highQualityFormat
            options.isNetworkAccessAllowed = false
            self.request = PHImageManager.default().requestPlayerItem(forVideo: asset, options: options) {
                [weak self] playerItem, _ in
                Task { @MainActor in
                    guard let self, self.generation == token else { return }
                    self.request = nil
                    guard let playerItem else {
                        self.loadStill(asset, token: token)
                        return
                    }
                    self.work = Task { [weak self] in
                        await playback.inspect(playerItem.asset, id: id)
                        guard !Task.isCancelled else { return }
                        let frame = try? await VideoPoster.frame(from: playerItem.asset,
                            composition: playerItem.videoComposition, duration: asset.duration)
                        guard !Task.isCancelled, let self, self.generation == token else { return }
                        if let frame {
                            self.original = NSImage(cgImage: frame, size: .zero)
                            self.setGraded(playback.graded.contains(id))
                        } else {
                            self.loadStill(asset, token: token)
                        }
                    }
                }
            }
        }
    }

    private func loadStill(_ asset: PHAsset, token: Int) {
        // Request a still from Photos, never a network video for browsing.
        let options = PHImageRequestOptions()
        options.isNetworkAccessAllowed = true
        options.deliveryMode = .highQualityFormat
        options.resizeMode = .exact
        request = PHImageManager.default().requestImage(for: asset,
            targetSize: CGSize(width: 2560, height: 2560), contentMode: .aspectFit, options: options) {
                [weak self] result, info in
                guard let result, (info?[PHImageResultIsDegradedKey] as? Bool) != true else { return }
                Task { @MainActor in
                    guard let self, self.generation == token else { return }
                    self.original = result
                    self.setGraded(self.graded)
                    self.request = nil
                }
            }
    }
}
