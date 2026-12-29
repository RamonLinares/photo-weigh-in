import Photos
import SwiftUI
import AVKit

struct MediaBrowser: View {
    @State private var cursor: MediaCursor
    @State private var selection: Set<String>
    @State private var monitor: Any?
    @Environment(\.closePreview) private var dismiss
    @EnvironmentObject private var presentation: PreviewPresentation
    @ObservedObject var playback: Playback
    @State private var pending: [Item] = []
    @State private var confirming = false
    @State private var deleting = false
    @State private var failure: String?
    let delete: (Set<String>) async throws -> Void
    let changed: (Set<String>, String) -> Void

    init(start: Item, rows: [Item], selection: Set<String>, playback: Playback,
         delete: @escaping (Set<String>) async throws -> Void, changed: @escaping (Set<String>, String) -> Void) {
        _cursor = State(initialValue: MediaCursor(start: start, rows: rows, selected: selection))
        _selection = State(initialValue: selection)
        self.playback = playback
        self.changed = changed
        self.delete = delete
    }

    private func requestDeletion() {
        guard !deleting, !confirming, failure == nil else { return }
        pending = cursor.deletionTargets(in: selection)
        guard !pending.isEmpty else { return }
        if playback.loading { playback.stop() }
        playback.player?.pause()
        confirming = true
    }

    private func confirmDeletion() {
        guard !deleting, !pending.isEmpty else { return }
        let ids = Set(pending.map(\.id))
        deleting = true
        Task {
            defer { deleting = false }
            do {
                try await delete(ids)
                playback.stop()
                guard let next = cursor.afterRemoving(ids) else { dismiss(); return }
                cursor = next
                selection = [next.item.id]
                pending = []
                showCurrentItem()
            } catch {
                let issue = error as NSError
                if issue.domain == PHPhotosErrorDomain && issue.code == PHPhotosError.Code.userCancelled.rawValue { return }
                if issue.domain == NSCocoaErrorDomain && issue.code == NSUserCancelledError { return }
                failure = issue.localizedDescription
            }
        }
    }

    private func move(_ step: Int, extending: Bool = false) {
        guard let ids = cursor.move(step, extending: extending) else { return }
        selection = ids
        changed(ids, cursor.item.id)
        showCurrentItem()
    }

    private func showCurrentItem() {
        if cursor.item.video { playback.openVideo(cursor.item.id) }
        else { playback.stop() }
    }

    private func installKeys() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard event.window?.isKeyWindow == true, event.window is PreviewWindow,
                  !confirming, failure == nil, event.window?.attachedSheet == nil,
                  event.modifierFlags.intersection([.command, .option, .control]).isEmpty
            else { return event }
            if deleting { return nil }
            switch event.keyCode {
            case 51, 117:
                if !event.isARepeat && !event.modifierFlags.contains(.shift) { requestDeletion() }
            case 125, 126:
                move(event.keyCode == 125 ? 1 : -1, extending: event.modifierFlags.contains(.shift))
            case 49:
                if !event.isARepeat {
                    if cursor.item.video { playback.toggle(cursor.item.id) }
                    else { dismiss() }
                }
            case 53:
                if !event.isARepeat {
                    if event.window?.styleMask.contains(.fullScreen) == true { event.window?.toggleFullScreen(nil) }
                    else { dismiss() }
                }
            default: return event
            }
            return nil
        }
    }

    private var videoView: some View {
        let item = cursor.item
        return VStack(spacing: 0) {
            if !presentation.fullScreen {
                HStack(spacing: 12) {
                    Text(item.name).font(.headline).lineLimit(1).truncationMode(.middle)
                    Text("\(cursor.index + 1) of \(cursor.entries.count)").foregroundStyle(.secondary).fixedSize()
                    if selection.count > 1 { Text("\(selection.count) selected").foregroundStyle(Color.accentColor) }
                    Spacer()
                    LogButton(playback: playback, id: item.id).controlSize(.small)
                    ControlGroup {
                        Button { move(-1) } label: { Image(systemName: "chevron.up") }
                            .disabled(cursor.index == 0).help("Previous item (↑)")
                        Button { move(1) } label: { Image(systemName: "chevron.down") }
                            .disabled(cursor.index + 1 == cursor.entries.count).help("Next item (↓)")
                    }.fixedSize()
                    Button(role: .destructive, action: requestDeletion) { Image(systemName: "trash") }
                        .help("Delete selected videos… (⌫)").accessibilityLabel("Delete selected videos")
                    Button { dismiss() } label: { Image(systemName: "xmark.circle.fill").font(.title2) }
                        .buttonStyle(.plain).accessibilityLabel("Close video").help("Close (Esc)")
                }.padding(12)
            }
            ZStack {
                Color.black
                if let player = playback.player, playback.activeID == item.id {
                    MovieView(player: player)
                } else if playback.loading {
                    VStack(spacing: 12) {
                        if playback.progress > 0 {
                            ProgressView(value: playback.progress).frame(width: 240)
                        } else { ProgressView() }
                        Button("Cancel loading") { playback.stop() }
                    }.colorScheme(.dark)
                } else {
                    VStack {
                        if let error = playback.error { Text(error).foregroundStyle(.white) }
                        Button("Play video", systemImage: "play.fill") { playback.toggle(item.id) }
                            .buttonStyle(.borderedProminent)
                    }
                }
            }
            if !presentation.fullScreen {
                HStack {
                    Text(item.dimensions + "   •   " + item.durationText + "   •   " + sizeLabel(item.bytes))
                    CaptureLocationLink(item: item)
                    Spacer()
                    Text("↑ ↓ Browse    ⇧ ↑ ↓ Select    Space Play / Pause    ⌫ Delete    Esc Close")
                }.font(.caption).foregroundStyle(.secondary).padding(10)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var deletionTitle: String {
        if cursor.item.video {
            return pending.count == 1 ? "Delete this video?" : "Delete \(pending.count) videos?"
        }
        return pending.count == 1 ? "Delete this photo?" : "Delete \(pending.count) photos?"
    }

    var body: some View {
        ZStack {
            if cursor.item.video {
                videoView
            } else {
                PhotoPreview(item: cursor.item, count: selection.count, requestDeletion: requestDeletion,
                             position: "\(cursor.index + 1) of \(cursor.entries.count)")
                    .id(cursor.item.id)
            }
        }
        .disabled(deleting)
        .interactiveDismissDisabled(deleting)
        .overlay {
            if deleting { ProgressView("Deleting…").padding().background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10)) }
        }
        .alert(deletionTitle, isPresented: $confirming) {
            Button("Cancel", role: .cancel) {}.keyboardShortcut(.cancelAction)
            Button("Delete", role: .destructive, action: confirmDeletion).keyboardShortcut(.defaultAction)
        } message: { Text(previewConfirmation(pending, selectedCount: selection.count)) }
        .alert("Couldn’t delete selection", isPresented: Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })) {
            Button("OK") { failure = nil }
        } message: { Text(failure ?? "") }
        .onAppear {
            installKeys()
            // Reuse a paused player without resuming during a window transition.
            if playback.activeID != cursor.item.id || playback.player == nil { showCurrentItem() }
        }
        .onDisappear {
            if let monitor { NSEvent.removeMonitor(monitor); self.monitor = nil }
            if playback.activeID == cursor.item.id {
                if playback.loading { playback.stop() }
                playback.player?.pause()
            }
        }
    }
}
