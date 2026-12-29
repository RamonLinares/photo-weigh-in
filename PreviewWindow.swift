import AppKit
import SwiftUI

final class PreviewWindow: NSWindow {}

@MainActor
final class PreviewPresentation: ObservableObject {
    @Published var fullScreen = false
}

private struct ClosePreviewKey: EnvironmentKey {
    static let defaultValue: () -> Void = {}
}

extension EnvironmentValues {
    var closePreview: () -> Void {
        get { self[ClosePreviewKey.self] }
        set { self[ClosePreviewKey.self] = newValue }
    }
}

@MainActor
final class PreviewController: NSObject, ObservableObject, NSWindowDelegate {
    private(set) var window: PreviewWindow?
    let presentation = PreviewPresentation()
    private let frameName: String
    init(frameName: String = "MediaPreviewFrame") {
        self.frameName = frameName
        super.init()
    }
    private var host: NSHostingController<AnyView>?
    private var onClose: (() -> Void)?
    var selection = Set<String>()
    var currentID: String?
    var isOpen: Bool { window != nil }
    var hasAlert: Bool { window?.attachedSheet != nil }
    var locked = false

    func close() { window?.performClose(nil) }
    func activate() { window?.makeKeyAndOrderFront(nil) }

    func present<Content: View>(_ content: Content, activate: Bool, onClose: @escaping () -> Void) {
        self.onClose = onClose
        let view = AnyView(content.environment(\.closePreview, { [weak self] in self?.close() })
            .environmentObject(presentation)
            .frame(minWidth: 480, maxWidth: .infinity, minHeight: 340, maxHeight: .infinity))
        if let host {
            host.rootView = view
        } else {
            let frame = (NSApp.keyWindow?.screen ?? NSScreen.main)?.visibleFrame ??
                CGRect(x: 0, y: 0, width: 1200, height: 800)
            let rect = frame.insetBy(dx: frame.width * 0.1, dy: frame.height * 0.12)
            let window = PreviewWindow(contentRect: rect,
                styleMask: [.titled, .closable, .resizable, .miniaturizable],
                backing: .buffered, defer: false)
            window.title = "Media Preview"
            window.collectionBehavior.insert(.fullScreenPrimary)
            window.isReleasedWhenClosed = false
            window.tabbingMode = .disallowed
            window.delegate = self
            let host = NSHostingController(rootView: view)
            host.sizingOptions = []
            window.contentViewController = host
            window.contentMinSize = NSSize(width: 480, height: 340)
            window.setFrame(rect, display: false)
            window.setFrameAutosaveName(frameName)
            window.setFrameUsingName(frameName)
            self.host = host
            self.window = window
        }
        if activate { self.activate() }
    }

    func windowWillEnterFullScreen(_ notification: Notification) { presentation.fullScreen = true }
    func windowDidFailToEnterFullScreen(_ window: NSWindow) { presentation.fullScreen = false }
    func windowDidExitFullScreen(_ notification: Notification) { presentation.fullScreen = false }

    func windowShouldClose(_ sender: NSWindow) -> Bool { !locked && !hasAlert }

    func windowWillClose(_ notification: Notification) {
        if !presentation.fullScreen { window?.saveFrame(usingName: frameName) }
        presentation.fullScreen = false
        window?.setFrameAutosaveName("")
        host?.rootView = AnyView(EmptyView())
        window?.delegate = nil
        window = nil
        host = nil
        selection = []
        currentID = nil
        let callback = onClose
        onClose = nil
        callback?()
    }
}
