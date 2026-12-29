import SwiftUI
import Photos
import MapKit

@main
struct WeighIn: App {
    var body: some Scene {
        Window("Photo Weigh In", id: "library") {
            LibraryView()
                .frame(minWidth: 840, minHeight: 540)
                .onAppear { NSApp.activate(ignoringOtherApps: true) }
        }.defaultSize(width: 1010, height: 680)
    }
}

struct LibraryView: View {
    @State private var items: [Item] = []
    @State private var selected: Set<String> = []
    @State private var previewEdge: String?
    @State private var enlarged: Item?
    @StateObject private var preview = PreviewController()
    @StateObject private var playback = Playback()
    @State private var order = LibrarySort.largest
    @State private var filter = "All"
    @State private var query = ""
    @State private var mapAliases = [MapGridPoint: SearchPlace]()

    // Snapshot when editing so background lookups cannot change the active list.
    private var searchBox: some View {
        HStack(spacing: 7) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField("Filename, city or country", text: Binding(get: { query }, set: {
                mapAliases = PlaceNames.shared.resolvedPlaces
                query = $0
            })).textFieldStyle(.plain)
            if !query.isEmpty {
                Button { query = "" } label: { Image(systemName: "xmark.circle.fill") }
                    .buttonStyle(.plain).foregroundStyle(.secondary)
                    .help("Clear search").accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, 10).padding(.vertical, 6)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 9))
        .frame(minWidth: 210, idealWidth: 280, maxWidth: 320)
    }

    @State private var hideFavorites = false
    @State private var busy = false
    @State private var done = false
    @State private var denied = false
    @State private var limited = false
    @State private var count = 0
    @State private var total = 0

    @State private var previewPrompt = false
    @State private var removing = false
    @State private var removalError: String?

    @State private var download: Download?

    func chooseDestination(_ selection: [Item]) {
        guard !selection.isEmpty, !removing, !preview.hasAlert, download == nil else { return }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "Download"
        panel.message = "Choose where to save unmodified originals for \(selection.count) selected item\(selection.count == 1 ? "" : "s"). Existing files will be kept."
        guard panel.runModal() == .OK, let folder = panel.url else { return }
        download = Download(items: selection, folder: folder)
    }

    func remove(_ targets: [Item]) {
        let ids = Set(targets.map(\.id))
        guard download == nil, !preview.hasAlert, !removing, !ids.isEmpty, ids == selected,
              matches.lazy.filter({ ids.contains($0.id) }).count == ids.count else { return }
        removing = true
        Task {
            defer { removing = false }
            do {
                try await deleteFromPhotos(ids)
                selected = selectionAfterDeleting(ids, from: matches)
                items.removeAll { ids.contains($0.id) }
                listFocused = true
            } catch {
                let issue = error as NSError
                if issue.domain == PHPhotosErrorDomain && issue.code == PHPhotosError.Code.userCancelled.rawValue { return }
                if issue.domain == NSCocoaErrorDomain && issue.code == NSUserCancelledError { return }
                removalError = issue.localizedDescription
            }
        }
    }

    func removePreviewItems(_ ids: Set<String>) async throws {
        guard download == nil else { throw DownloadError.active }
        let visible = matches
        guard enlarged != nil, !removing, !ids.isEmpty, let current = preview.currentID,
              let active = visible.first(where: { $0.id == current }), ids.contains(current)
        else { throw RemovalError.unavailable }
        let visibleSelection = Set(visible.lazy.filter { $0.video == active.video && selected.contains($0.id) }.map(\.id))
        guard ids == visibleSelection else {
            throw RemovalError.unavailable
        }
        let next = selectionAfterDeleting(ids, from: visible)
        preview.locked = true
        removing = true
        defer { preview.locked = false; removing = false }
        try await deleteFromPhotos(ids)
        preview.selection = next
        preview.currentID = next.first
        items.removeAll { ids.contains($0.id) }
        selected = next
        range = RowRange()
        previewOrder = Array(next)
        previewEdge = next.first
    }

    func start() {
        preview.close()
        busy = true
        count = 0
        total = 0
        Task {
            let status = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
            denied = status != .authorized && status != .limited
            limited = status == .limited
            if !denied {
                let progress: @Sendable (Int, Int) -> Void = { current, end in
                    DispatchQueue.main.async { count = current; total = end }
                }
                let scanOrder = order
                items = await Task.detached(priority: .userInitiated) {
                    CityIndex.index(scanPhotos(order: scanOrder, progress: progress))
                }.value
                done = true
                selected = Set(matches.prefix(1).map(\.id))
            } else {
                items = []
                done = false
            }
            busy = false
        }
    }

    var matches: [Item] { matchingItems(for: filter) }

    func changeFilter(_ newFilter: String) {
        guard newFilter != filter else { return }
        let visible = matchingItems(for: newFilter)
        let retained = selectionAfterFiltering(selected, visible: visible)
        range = RowRange()
        updateSelection(retained, rows: visible)
        filter = newFilter
        listFocused = true
    }

    func matchingItems(for filter: String) -> [Item] {
        let search = LibrarySearch(query)
        return items.filter {
            (!hideFavorites || !$0.favorite) &&
            search.matches($0) { $0.location.flatMap { mapAliases[MapGridPoint($0)] } } &&
            (filter == "All" || (filter == "Videos" && $0.video) ||
             (filter == "Photos" && !$0.video) || (filter == "Unknown size" && $0.bytes == nil))
        }
    }

    var body: some View {
        Group {
            if busy {
                VStack(spacing: 16) {
                    if total > 0 {
                        ProgressView(value: Double(count), total: Double(total)).frame(width: 300)
                        Text("Checked \(count) of \(total)").monospacedDigit()
                    } else { ProgressView(); Text("Opening your Photos library…") }
                }
            } else if done {
                results(matches)
                    .onChange(of: selected) { syncPreview() }
                    .onChange(of: order) { syncPreview(force: true) }
                    .onChange(of: filter) { syncPreview(force: true) }

                    .onChange(of: hideFavorites) { syncPreview(force: true) }
                    .onDisappear { preview.close() }
                    .onReceive(NotificationCenter.default.publisher(for: NSWindow.willBeginSheetNotification)) { event in
                        if event.object is PreviewWindow { previewPrompt = true }
                    }
                    .onReceive(NotificationCenter.default.publisher(for: NSWindow.didEndSheetNotification)) { event in
                        if event.object is PreviewWindow { previewPrompt = false }
                    }
                    .disabled(removing || previewPrompt)
                    .sheet(item: $download, onDismiss: { listFocused = true }) { job in
                        DownloadSheet(job: job)
                    }
                    .overlay { if removing { ProgressView("Deleting…").padding().background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10)) } }
                    .alert("Couldn’t delete selection", isPresented: Binding(
                        get: { removalError != nil }, set: { if !$0 { removalError = nil } }
                    )) {
                        Button("OK") { removalError = nil }
                    } message: { Text(removalError ?? "") }
            } else {
                VStack(spacing: 20) {
                    Image(systemName: "photo.stack.fill").font(.system(size: 58)).foregroundStyle(.teal)
                    Text(denied ? "Photos access needed" : "Find your largest photos and videos")
                        .font(.largeTitle.bold())
                    Text(denied ? "Allow Photos access in System Settings → Privacy & Security → Photos, then try again." :
                        "Scan this Mac’s System Photo Library, including items synced with iCloud Photos. Choose Full Access to include all available items.")
                        .frame(maxWidth: 430).multilineTextAlignment(.center)
                    Button(denied ? "Try again" : "Scan library", action: start)
                        .controlSize(.large).buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
                    Text("Local scan  •  Confirm before deleting  •  No downloads during scan")
                        .foregroundStyle(.secondary)
                }.padding()
            }
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    @FocusState private var listFocused: Bool
    @State private var range = RowRange()
    @State private var previewOrder = [String]()

    func syncPreview(force: Bool = false) {
        guard preview.isOpen, !preview.locked, !preview.hasAlert,
              force || selected != preview.selection else { return }
        let visible = matches
        let id = previewOrder.last.flatMap { selected.contains($0) ? $0 : nil } ?? selected.first
        guard let item = visible.first(where: { $0.id == id }) else {
            preview.close()
            return
        }
        showPreview(item, activate: false)
    }

    func showPreview(_ item: Item, activate: Bool = true) {
        guard !removing, !preview.locked else { return }
        if preview.hasAlert || (activate && preview.currentID == item.id && preview.selection == selected) {
            preview.activate()
            return
        }
        enlarged = item
        preview.selection = selected
        preview.currentID = item.id
        if !item.video { playback.stop() }
        let visible = matches
        let content = MediaBrowser(start: item, rows: visible, selection: selected,
                                   playback: playback, delete: removePreviewItems, changed: previewChanged)
            .id(UUID())
        preview.present(content, activate: activate) {
            enlarged = nil
            previewPrompt = false
            listFocused = true
        }
    }

    func previewChanged(_ ids: Set<String>, edge: String) {
        guard !removing else { return }
        preview.selection = ids
        preview.currentID = edge
        updateSelection(ids, rows: matches, edge: edge)
        previewEdge = edge
    }

    func updateSelection(_ ids: Set<String>, rows: [Item], edge: String? = nil) {
        guard ids != selected else { return }
        var history = previewOrder.filter { ids.contains($0) && selected.contains($0) }
        if selected.count == 1, let prior = selected.first, ids.contains(prior) {
            history = [prior]
        }
        let added = ids.subtracting(selected)
        if added.count == 1 {
            history.append(contentsOf: added)
        } else if !added.isEmpty {
            var ordered = rows.filter { added.contains($0.id) }.map(\.id)
            if let first = rows.first(where: { ids.contains($0.id) }),
               added.contains(first.id), !history.isEmpty { ordered.reverse() }
            history.append(contentsOf: ordered)
        }
        if let edge, ids.contains(edge) {
            history.removeAll { $0 == edge }
            history.append(edge)
        }
        previewOrder = history
        selected = ids
    }

    func heading(_ title: String, _ normal: LibrarySort, _ reverse: LibrarySort,
                 width: CGFloat? = nil, alignment: Alignment = .leading) -> some View {
        let active = order == normal || order == reverse
        let up = [.smallest, .oldest, .shortest, .name, .type].contains(order)
        let next = order == normal ? reverse : normal
        return Button {
            range = RowRange()
            items = next.sorted(items)
            order = next
            listFocused = true
        } label: {
            HStack(spacing: 4) {
                Text(title)
                if active {
                    Image(systemName: up ? "arrow.up" : "arrow.down").font(.caption.bold())
                }
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(active ? Color.accentColor : Color.secondary)
            .frame(width: width, alignment: alignment)
            .frame(maxWidth: width == nil ? .infinity : width, alignment: alignment)
            .padding(.vertical, 9).contentShape(Rectangle())
        }.buttonStyle(.plain).help(next.rawValue)
        .accessibilityValue(active ? order.rawValue : "Unsorted")
    }

    func libraryList(_ rows: [Item]) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                heading("Name", .name, .reverseName)
                heading("Type", .type, .reverseType, width: 66)
                heading("Date", .newest, .oldest, width: 82)
                heading("Duration", .longest, .shortest, width: 74, alignment: .trailing)
                heading("Size", .largest, .smallest, width: 82, alignment: .trailing)
            }.padding(.horizontal, 18).background(.quaternary.opacity(0.45))
            Divider()
            ScrollViewReader { proxy in
                List(rows, selection: Binding(get: { selected }, set: { ids in
                    guard ids != selected else { return }
                    range = RowRange()
                    updateSelection(ids, rows: rows)
                })) { item in
                    HStack(spacing: 10) {
                        HStack(spacing: 5) {
                            Text(item.name).lineLimit(1).truncationMode(.middle).fontWeight(.medium)
                            if item.favorite { Image(systemName: "heart.fill").foregroundStyle(.pink) }
                        }.frame(maxWidth: .infinity, alignment: .leading)
                        Text(item.kind).frame(width: 66, alignment: .leading)
                        Text(item.date?.formatted(date: .numeric, time: .omitted) ?? "—")
                            .frame(width: 82, alignment: .leading)
                        Text(item.video ? item.durationText : "—").monospacedDigit()
                            .frame(width: 74, alignment: .trailing)
                        Text(sizeLabel(item.bytes)).monospacedDigit().fontWeight(.semibold)
                            .frame(width: 82, alignment: .trailing)
                    }.font(.subheadline).lineLimit(1).padding(.vertical, 9)
                    .contentShape(Rectangle())
                    .simultaneousGesture(TapGesture(count: 2).onEnded {
                        guard !removing else { return }
                        selected = [item.id]
                        showPreview(item)
                    })
                    .tag(item.id)
                }.listStyle(.inset)
                .focused($listFocused)
                .onAppear { DispatchQueue.main.async { listFocused = true } }
                .onKeyPress(keys: [.upArrow, .downArrow], phases: [.down, .repeat]) { press in
                    guard !removing, press.modifiers.intersection([.command, .control, .option]).isEmpty
                    else { return .ignored }
                    let next = range.move(by: press.key == .downArrow ? 1 : -1,
                                          extending: press.modifiers.contains(.shift), rows: rows, selected: selected)
                    updateSelection(next, rows: rows, edge: range.edge)
                    if let edge = range.edge { proxy.scrollTo(edge) }
                    return .handled
                }
                .onChange(of: previewEdge) {
                    if let previewEdge { proxy.scrollTo(previewEdge) }
                }
                .onChange(of: [order.rawValue, filter]) {
                    let target = previewOrder.last.flatMap { selected.contains($0) ? $0 : nil } ?? selected.first
                    if let target {
                        DispatchQueue.main.async {
                            guard selected.contains(target) else { return }
                            proxy.scrollTo(target, anchor: .center)
                        }
                    } else if let top = rows.first {
                        proxy.scrollTo(top.id, anchor: .top)
                    }
                }
            }
        }.frame(minWidth: 480, maxWidth: .infinity)
    }

    func results(_ rows: [Item]) -> some View {
        let known = rows.compactMap(\.bytes)
        let chosen = rows.filter { selected.contains($0.id) }
        return VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 5) {
                    Text("Library").font(.title2.bold())
                    Text("\(rows.count) items  •  \(sizeLabel(known.reduce(0,+))) known  •  \(rows.count - known.count) unknown")
                        .foregroundStyle(.secondary)
                }
                Spacer()
                searchBox
                Button("Rescan", systemImage: "arrow.clockwise", action: start)
            }.padding()
            HStack {
                Picker("Type", selection: Binding(get: { filter }, set: changeFilter)) {
                    ForEach(["All","Videos","Photos","Unknown size"], id: \.self) { Text($0) }
                }.labelsHidden().pickerStyle(.segmented).frame(maxWidth: 390)
                Spacer()
                Toggle("Hide favorites", isOn: $hideFavorites)
                Button("Download…", systemImage: "square.and.arrow.down") { chooseDestination(chosen) }
                    .disabled(chosen.isEmpty)
                    .help("Save original files for all selected items to a folder")
            }.padding([.horizontal,.bottom])
            Divider()
            LibrarySplit {
                libraryList(rows)
            } detail: {
                if let current = chosen.first(where: { $0.id == previewOrder.last }) ?? chosen.last {
                    Detail(item: current, clips: chosen, onDelete: remove, removing: $removing,
                           enlarged: Binding(get: { enlarged }, set: { if let item = $0 { showPreview(item) } }),
                           playback: playback, enterFullScreen: {
                               showPreview(current)
                               if preview.currentID == current.id && !preview.hasAlert {
                                   preview.window?.toggleFullScreen(nil)
                               }
                           }).id(current.id)
                } else {
                    Text(rows.isEmpty ? "No matching items" : "Select an item to preview").foregroundStyle(.secondary)
                }
            }
            Divider()
            Text((limited ? "Limited access. " : "") + "Shift + ↑/↓ selects a range. ⌘-click selects individual items. Totals exclude unknown sizes and may differ from iCloud savings.")
                .font(.caption).foregroundStyle(.secondary).padding(10)
        }
        .onChange(of: query) {
            let visible = matches
            range = RowRange()
            updateSelection(selectionAfterFiltering(selected, visible: visible), rows: visible)
            syncPreview(force: true)
        }
        .onChange(of: hideFavorites) { listFocused = true; selected = Set(matches.prefix(1).map(\.id)) }
    }
}

struct CaptureLocationLink: View {
    let item: Item
    @State private var resolved: (key: MapGridPoint, name: String)?

    var body: some View {
        if let location = item.location {
            let key = MapGridPoint(location)
            let place = (resolved?.key == key ? resolved?.name : nil) ?? item.place?.label
            Button {
                let pin = MKMapItem(location: key.point, address: nil)
                pin.name = place ?? "Approximate location"
                pin.openInMaps()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "mappin.and.ellipse").frame(width: 16)
                    Text(place ?? location.coordinates).lineLimit(1)
                    Image(systemName: "arrow.up.right").font(.caption2)
                }
            }
            .buttonStyle(.link)
            .layoutPriority(1)
            .help([place, location.coordinates, "Open approximate location in Apple Maps"].compactMap { $0 }.joined(separator: "\n"))
            .task(id: key) {
                if let name = await PlaceNames.shared.name(for: key), !Task.isCancelled {
                    resolved = (key, name)
                }
            }
            .contextMenu {
                if let indexed = item.place { Text("Search area · " + indexed.label) }
                Button("Copy coordinates") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(location.coordinates, forType: .string)
                }
            }
        }
    }
}

struct Detail: View {
    let item: Item
    let clips: [Item]
    let onDelete: ([Item]) -> Void
    @State private var reviewing = false
    var batch: Bool { clips.count > 1 }
    var batchLabel: String {
        let videos = clips.filter(\.video).count
        let photos = clips.count - videos
        if videos == 0 { return "\(photos) photos" }
        if photos == 0 { return "\(videos) videos" }
        return "\(clips.count) items"
    }

    var summary: String {
        let videos = clips.filter(\.video).count
        let photos = clips.count - videos
        let sizes = clips.compactMap(\.bytes)
        let unknown = clips.count - sizes.count
        let favorites = clips.filter(\.favorite).count
        var text = sizeLabel(sizes.reduce(0, +))
        if unknown > 0 { text += " known • \(unknown) unknown" }
        if favorites > 0 { text += " • \(favorites) marked as favorite" }
        if videos > 0 && photos > 0 {
            let photoCount = photos == 1 ? "1 photo" : "\(photos) photos"
            let videoCount = videos == 1 ? "1 video" : "\(videos) videos"
            text = "\(photoCount) + \(videoCount) • " + text
        }
        return text
    }


    @Binding var removing: Bool
    @Binding var enlarged: Item?
    @State private var confirming = false
    @State private var image: NSImage?
    @State private var request: PHImageRequestID?
    @State private var failed = false
    @ObservedObject var playback: Playback
    let enterFullScreen: () -> Void
    @StateObject private var poster = VideoPoster()
    @State private var posterControlsVisible = true
    @State private var inlineCanvas = PhotoCanvas(frame: .zero)
    @State private var keyMonitor: Any?

    func confirmDeletion() {
        guard !reviewing, !confirming, !removing else { return }
        if playback.loading { playback.stop() }
        playback.player?.pause()
        confirming = true
    }

    func installShortcut() {
        guard keyMonitor == nil else { return }
        let controller = playback
        let id = item.id
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard !(event.window is PreviewWindow), event.window?.sheetParent == nil,
                  !NSApp.windows.contains(where: { $0 is PreviewWindow && $0.attachedSheet != nil }), !reviewing, !confirming, !removing, event.window?.isKeyWindow == true,
                  event.modifierFlags.intersection([.command, .control, .option, .shift]).isEmpty,
                  !(event.window?.firstResponder is NSTextView),
                  NSApp.modalWindow == nil, event.window?.attachedSheet == nil
            else { return event }
            switch event.keyCode {
            case 49: // Space
                if !event.isARepeat {
                    if item.video { controller.toggle(id) }
                    else { enlarged = item }
                }
            case 51, 117: // Delete and Forward Delete
                if !event.isARepeat { confirmDeletion() }
            default:
                return event
            }
            return nil
        }
    }

    func reveal() {
        guard item.id.range(of: #"^[a-zA-Z0-9/-]+$"#, options: .regularExpression) != nil else { failed = true; return }
        let source = """
        tell application "Photos"
            activate
            spotlight (media item id "\(item.id)")
        end tell
        """
        var error: NSDictionary?
        guard let script = NSAppleScript(source: source) else { failed = true; return }
        script.executeAndReturnError(&error)
        failed = error != nil
    }

    private var enlargeTitle: String {
        enlarged != nil ? "Bring preview to front" : (item.video ? "Enlarge video" : "Enlarge photo")
    }

    private var metadata: some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 7) {
                Text(item.name).font(.headline).lineLimit(1).truncationMode(.middle)
                    .textSelection(.enabled).help(item.name)
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(item.name, forType: .string)
                } label: { Image(systemName: "doc.on.doc").foregroundStyle(.secondary) }
                .buttonStyle(.plain).help("Copy filename").accessibilityLabel("Copy filename")
                Spacer(minLength: 0)
                Text(sizeLabel(item.bytes)).font(.headline.monospacedDigit()).fixedSize()
                    .foregroundStyle(Color.accentColor).padding(.horizontal, 9).padding(.vertical, 4)
                    .background(Color.accentColor.opacity(0.1), in: Capsule())
            }
            Divider()
            HStack(spacing: 6) {
                Image(systemName: "aspectratio").frame(width: 16)
                Text(item.dimensions)
                Text("·")
                Text(item.kind)
                if item.video {
                    Text("·")
                    Text(item.durationText).monospacedDigit()
                }
            }.foregroundStyle(.secondary)
            if let date = item.date {
                HStack(spacing: 6) {
                    Image(systemName: "calendar").frame(width: 16)
                    Text(date.formatted(date: .abbreviated, time: .shortened))
                }.foregroundStyle(.secondary)
            }
            CaptureLocationLink(item: item)
        }
        .font(.subheadline)
        .padding(13).frame(maxWidth: .infinity, alignment: .leading)
        .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.quaternary))
    }

    private var inlinePreview: some View {
        VStack(spacing: 12) {
            Group {
                if item.video, enlarged == nil, playback.activeID == item.id, let player = playback.player {
                    MovieView(player: player, onOpenPreview: { enlarged = item }, onEnterFullScreen: enterFullScreen)
                } else if let image = poster.image ?? image {
                    if item.video { Image(nsImage: image).resizable().interpolation(.high).scaledToFit() }
                    else {
                        ZoomPhoto(image: image, name: item.name, canvas: inlineCanvas, click: { enlarged = item })
                            .help("Click to enlarge. Pinch or use the wheel to zoom, then drag to pan.")
                    }
                } else {
                    Label("No local preview", systemImage: "icloud")
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(.black.opacity(0.06)).clipShape(RoundedRectangle(cornerRadius: 12))
            .overlay {
                if item.video && (enlarged != nil || playback.player == nil || playback.activeID != item.id) {
                    Color.clear.contentShape(Rectangle())
                        .gesture(TapGesture(count: 2).exclusively(before: TapGesture()).onEnded { tap in
                            switch tap {
                            case .first: enlarged = item
                            case .second:
                                if enlarged == nil && !playback.loading { posterControlsVisible.toggle() }
                            }
                        })
                        .help("Double-click to open the video preview")
                } else if !item.video && image == nil {
                    Color.clear.contentShape(Rectangle())
                        .onTapGesture { enlarged = item }
                        .help("Click or press Space to enlarge")
                }
            }
            if item.video && enlarged == nil && playback.player == nil && (posterControlsVisible || playback.loading || playback.error != nil) {
                HStack(spacing: 10) {
                    if playback.loading {
                        if playback.progress > 0 {
                            ProgressView(value: playback.progress).frame(maxWidth: 150)
                        }
                        Button("Cancel loading") { playback.stop() }
                    } else {
                        Button("Play video", systemImage: "play.fill") { playback.toggle(item.id) }
                        Text(playback.error ?? "Space to play or pause • High quality")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            if item.video { LogButton(playback: playback, id: item.id).controlSize(.small) }
            metadata
            if batch {
                Button("\(batchLabel) selected", systemImage: "list.bullet") { reviewing = true }
                    .popover(isPresented: $reviewing) {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 10) {
                        ForEach(clips) { clip in
                            HStack {
                                if clip.favorite { Image(systemName: "heart.fill").foregroundStyle(.pink) }
                                Image(systemName: clip.video ? "film" : "photo").foregroundStyle(.secondary)
                                Text(clip.name).lineLimit(1).truncationMode(.middle)
                                Spacer()
                                Text(sizeLabel(clip.bytes)).foregroundStyle(.secondary)
                            }
                        }
                    }.padding()
                }.background(.background, in: RoundedRectangle(cornerRadius: 10))
                    .frame(width: 340, height: 240)
                    }
                Text(summary).font(.subheadline)
            }
            HStack(spacing: 10) {
                Button { enlarged = item } label: {
                    Image(systemName: enlarged == nil ? "arrow.up.left.and.arrow.down.right" : "macwindow.on.rectangle")
                }
                .help(enlargeTitle).accessibilityLabel(enlargeTitle)
                Button("Show in Photos", systemImage: "photo.on.rectangle", action: reveal)
                    .buttonStyle(.borderedProminent)
                Button(batch ? "Delete \(batchLabel)…" : "Delete…", systemImage: "trash", role: .destructive, action: confirmDeletion)
                .help(batch ? "Delete all selected items… (⌫)" : item.video ? "Delete video… (⌫)" : "Delete photo… (⌫)")
            }.controlSize(.regular)
            if failed { Text("Couldn’t open this item. Search Photos by filename and check the date.").foregroundStyle(.orange) }
            Label("iCloud deletions sync across devices.", systemImage: "icloud")
                .font(.caption).foregroundStyle(.secondary)
        }.multilineTextAlignment(.center).padding(20)
        .onAppear {
            guard let asset = PHAsset.fetchAssets(withLocalIdentifiers: [item.id], options: nil).firstObject else { return }
            if item.video { poster.load(asset, playback: playback) }
            let options = PHImageRequestOptions()
            options.isNetworkAccessAllowed = false
            request = PHImageManager.default().requestImage(for: asset, targetSize: item.video ? CGSize(width: 1920, height: 1920) : CGSize(width: 800, height: 800),
                contentMode: .aspectFit, options: options) { result, _ in
                    if let result { DispatchQueue.main.async { image = result } }
                }
        }
        .onChange(of: playback.graded.contains(item.id)) {
            poster.setGraded(playback.graded.contains(item.id))
        }
        .onDisappear {
            poster.cancel()
            if let request { PHImageManager.default().cancelImageRequest(request) }
        }
    }

    var body: some View {
        inlinePreview
        .alert(batch ? "Delete \(batchLabel)?" : "Delete “\(item.name)”?", isPresented: $confirming) {
            Button("Cancel", role: .cancel) {}.keyboardShortcut(.cancelAction)
            Button(batch ? "Delete \(batchLabel)" : "Delete", role: .destructive) {
                playback.stop()
                onDelete(clips)
            }.keyboardShortcut(.defaultAction)
        } message: {
            Text(batch ? "\(summary)\n\nThis removes all \(clips.count) selected items from Photos and, if iCloud Photos is enabled, your other synced devices." : "\(item.kind) • \(sizeLabel(item.bytes)) • \(item.date?.formatted() ?? "Date unknown")\(item.favorite ? " • Favorite" : "")\n\nThis removes the item from your Photos library. If iCloud Photos is enabled, it will also be deleted from your other synced devices.")
        }
        .onAppear { installShortcut() }
        .onDisappear {
            if let keyMonitor { NSEvent.removeMonitor(keyMonitor); self.keyMonitor = nil }
            if enlarged == nil && playback.activeID == item.id { playback.stop() }
        }
    }
}

func previewConfirmation(_ pending: [Item], selectedCount: Int) -> String {
    let sizes = pending.compactMap(\.bytes)
    let favorites = pending.filter(\.favorite).count
    var details = [sizeLabel(sizes.reduce(0, +))]
    if sizes.count < pending.count { details.append("\(pending.count - sizes.count) unknown sizes") }
    if favorites > 0 { details.append("\(favorites) marked as favorite") }
    if selectedCount > pending.count { details.append(pending.first?.video == true ? "Selected photos will be kept" : "Selected videos will be kept") }
    let names = pending.prefix(4).map(\.name).joined(separator: ", ")
    let others = pending.count > 4 ? " and \(pending.count - 4) more" : ""
    return names + others + "\n" + details.joined(separator: " • ") +
        "\n\nDeletion also applies to devices synced with iCloud Photos."
}

struct PhotoPreview: View {
    let item: Item
    let count: Int
    let requestDeletion: () -> Void
    let position: String
    @Environment(\.closePreview) private var dismiss
    @State private var image: NSImage?
    @State private var request: PHImageRequestID?
    @State private var failed = false
    @State private var canvas = PhotoCanvas(frame: .zero)

    var body: some View {
        let screen = NSApp.mainWindow?.screen ?? NSScreen.main
        let bounds = screen?.visibleFrame.size ?? CGSize(width: 1200, height: 800)
        let size = CGSize(width: bounds.width * 0.84, height: bounds.height * 0.80)
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Text(item.name).font(.headline).lineLimit(1).truncationMode(.middle)
                Text(position).foregroundStyle(.secondary).fixedSize()
                Text("\(count) selected").fontWeight(.medium).foregroundStyle(Color.accentColor).fixedSize()
                Spacer()
                ControlGroup {
                    Button { canvas.setZoom(canvas.zoom / 1.4) } label: { Image(systemName: "minus.magnifyingglass") }.help("Zoom out")
                    Button("Fit") { canvas.setZoom(1) }.help("Fit photo to window")
                    Button { canvas.setZoom(canvas.zoom * 1.4) } label: { Image(systemName: "plus.magnifyingglass") }.help("Zoom in")
                }.fixedSize()
                Button(role: .destructive, action: requestDeletion) { Image(systemName: "trash") }
                    .help("Delete selected photos… (⌫)").accessibilityLabel("Delete selected photos")
                Button { dismiss() } label: { Image(systemName: "xmark.circle.fill").font(.title2) }
                    .buttonStyle(.plain).keyboardShortcut(.space, modifiers: [])
                    .accessibilityLabel("Close preview").help("Close (Space or Esc)")
            }.padding(12)
            ZStack {
                Color.black
                if let image {
                    ZoomPhoto(image: image, name: item.name, canvas: canvas, doubleClick: { dismiss() })
                } else if !failed {
                    ProgressView("Loading photo…").colorScheme(.dark)
                }
                if failed {
                    VStack {
                        Spacer()
                        Button("Retry loading photo") { load(size, scale: screen?.backingScaleFactor ?? 2) }
                            .padding()
                    }
                }
            }
            HStack {
                Text(item.dimensions)
                CaptureLocationLink(item: item)
                Spacer()
                Text("↑ ↓ Browse    ⇧ ↑ ↓ Select    •    Pinch or wheel to zoom    •    Scroll or drag to pan")
            }.font(.caption).foregroundStyle(.secondary).padding(10)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onExitCommand { dismiss() }
        .onAppear { load(size, scale: screen?.backingScaleFactor ?? 2) }
        .onDisappear {
            if let request { PHImageManager.default().cancelImageRequest(request) }
        }
    }

    private func load(_ size: CGSize, scale: CGFloat) {
        failed = false
        guard let asset = PHAsset.fetchAssets(withLocalIdentifiers: [item.id], options: nil).firstObject
        else { failed = true; return }
        let options = PHImageRequestOptions()
        options.isNetworkAccessAllowed = true
        options.deliveryMode = .opportunistic
        options.resizeMode = .exact
        let pixels = CGSize(width: min(5120, size.width * scale * 2), height: min(5120, size.height * scale * 2))
        request = PHImageManager.default().requestImage(for: asset, targetSize: pixels,
            contentMode: .aspectFit, options: options) { result, info in
                let error = info?[PHImageErrorKey] != nil
                DispatchQueue.main.async {
                    if let result { image = result }
                    failed = error || result == nil
                }
            }
    }
}
