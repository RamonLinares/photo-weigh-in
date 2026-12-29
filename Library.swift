import Photos
import CoreLocation

struct CaptureLocation {
    let coordinate: CLLocationCoordinate2D

    init?(_ location: CLLocation?) {
        guard let location, CLLocationCoordinate2DIsValid(location.coordinate) else { return nil }
        coordinate = location.coordinate
    }

    var coordinates: String {
        String(format: "%.5f, %.5f", locale: Locale(identifier: "en_US_POSIX"),
               coordinate.latitude, coordinate.longitude)
    }
}

struct SearchPlace {
    let city: String
    let alias: String
    let country: String
    let code: String
    var label: String { city == country ? city : city + ", " + country }

    func contains(_ word: String) -> Bool {
        city.localizedStandardContains(word) || country.localizedStandardContains(word) ||
        alias.localizedStandardContains(word) || code.caseInsensitiveCompare(word) == .orderedSame
    }
}

struct LibrarySearch {
    let words: [String]
    init(_ query: String) {
        words = query.split { $0.isWhitespace || $0 == "," }.map(String.init)
    }

    func matches(_ item: Item, alias: (Item) -> SearchPlace? = { _ in nil }) -> Bool {
        words.allSatisfy { word in
            item.name.localizedStandardContains(word) || item.place?.contains(word) == true ||
                alias(item)?.contains(word) == true
        }
    }
}

struct Item: Identifiable {
    var place: SearchPlace? = nil

    let id: String
    let name: String
    let kind: String
    let date: Date?
    let dimensions: String
    let favorite: Bool
    let bytes: Int?
    var duration: Double? = nil
    var location: CaptureLocation? = nil
    var video: Bool { kind == "Video" }

    var durationText: String {
        guard let duration else { return "" }
        let seconds = Int(duration.rounded())
        return String(format: "%d:%02d", seconds/60, seconds%60)
    }

    static func originalSize(_ sizes: [Int?]) -> Int? {
        guard !sizes.isEmpty, sizes.allSatisfy({ ($0 ?? 0) > 0 }) else { return nil }
        return sizes.compactMap { $0 }.reduce(0, +)
    }

    static func originals(in resources: [PHAssetResource]) -> [PHAssetResource] {
        resources.filter { [.photo, .video, .alternatePhoto, .pairedVideo, .audio].contains($0.type) }
    }

    static func read(_ asset: PHAsset) -> Item? {
        guard asset.mediaType == .image || asset.mediaType == .video else { return nil }
        let video = asset.mediaType == .video
        let live = asset.mediaSubtypes.contains(.photoLive)
        let resources = PHAssetResource.assetResources(for: asset)
        let originals = originals(in: resources)
        let main = originals.first { $0.type == (video ? .video : .photo) }
        let complete = main != nil && (!live || originals.contains { $0.type == .pairedVideo })
        return Item(id: asset.localIdentifier,
                    name: main?.filename ?? resources.first?.filename ?? "Untitled",
                    kind: video ? "Video" : live ? "Live Photo" : "Photo",
                    date: asset.creationDate,
                    dimensions: "\(asset.pixelWidth) × \(asset.pixelHeight)",
                    favorite: asset.isFavorite,
                    bytes: complete ? originalSize(originals.map(\.dataSize)) : nil,
                    duration: video ? asset.duration : nil,
                    location: CaptureLocation(asset.location))
    }

}

enum LibrarySort: String, CaseIterable {
    case largest = "Size · Largest first"
    case smallest = "Size · Smallest first"
    case name = "Name · A to Z"
    case reverseName = "Name · Z to A"
    case newest = "Date · Newest first"
    case oldest = "Date · Oldest first"
    case longest = "Duration · Longest first"
    case shortest = "Duration · Shortest first"
    case type = "Type · A to Z"
    case reverseType = "Type · Z to A"

    func sorted(_ items: [Item]) -> [Item] {
        func before<T: Comparable>(_ a: T?, _ b: T?, ascending: Bool) -> Bool {
            guard let a else { return false }
            guard let b else { return true }
            return ascending ? a < b : a > b
        }
        return items.sorted { a, b in
            switch self {
            case .largest, .smallest:
                return before(a.bytes, b.bytes, ascending: self == .smallest)
            case .newest, .oldest:
                return before(a.date, b.date, ascending: self == .oldest)
            case .longest, .shortest:
                return before(a.duration, b.duration, ascending: self == .shortest)
            case .name, .reverseName:
                return a.name.localizedStandardCompare(b.name) == (self == .name ? .orderedAscending : .orderedDescending)
            case .type, .reverseType:
                return self == .type ? a.kind < b.kind : a.kind > b.kind
            }
        }
    }
}

func selectionAfterFiltering(_ selected: Set<String>, visible: [Item]) -> Set<String> {
    let retained = selected.intersection(visible.lazy.map(\.id))
    if !retained.isEmpty { return retained }
    return Set(visible.prefix(1).map(\.id))
}

func selectionAfterDeleting(_ ids: Set<String>, from visible: [Item]) -> Set<String> {
    guard let last = visible.lastIndex(where: { ids.contains($0.id) }) else { return [] }
    if last + 1 < visible.count { return [visible[last + 1].id] }
    if let previous = visible.last(where: { !ids.contains($0.id) }) { return [previous.id] }
    return []
}

func sizeLabel(_ bytes: Int?) -> String {
    guard let bytes else { return "Unknown" }
    return ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .decimal)
}

func scanPhotos(order: LibrarySort, progress: @escaping @Sendable (Int, Int) -> Void) -> [Item] {
    let options = PHFetchOptions()
    options.includeAllBurstAssets = true
    let assets = PHAsset.fetchAssets(with: options)
    var items = [Item]()
    for i in 0..<assets.count {
        if i % 200 == 0 { progress(i, assets.count) }
        autoreleasepool {
            if let item = Item.read(assets.object(at: i)) { items.append(item) }
        }
    }
    return order.sorted(items)
}

enum RemovalError: LocalizedError {
    case unavailable, protectedItem
    var errorDescription: String? {
        switch self {
        case .unavailable: return "One or more items are no longer available. Check Photos access and rescan."
        case .protectedItem: return "Photos prevents deletion of at least one selected item. Check the selection in Photos."
        }
    }
}

func deleteFromPhotos(_ ids: Set<String>) async throws {
    guard !ids.isEmpty else { throw RemovalError.unavailable }
    let options = PHFetchOptions()
    options.includeAllBurstAssets = true
    let result = PHAsset.fetchAssets(withLocalIdentifiers: Array(ids), options: options)
    guard result.count == ids.count else { throw RemovalError.unavailable }
    for i in 0..<result.count {
        let asset = result.object(at: i)
        guard ids.contains(asset.localIdentifier), asset.mediaType == .image || asset.mediaType == .video
        else { throw RemovalError.unavailable }
        guard asset.canPerform(.delete) else { throw RemovalError.protectedItem }
    }
    try await PHPhotoLibrary.shared().performChanges {
        PHAssetChangeRequest.deleteAssets(result)
    }
}

struct RowRange {
    private var anchor: String?
    private(set) var edge: String?

    mutating func move(by delta: Int, extending: Bool, rows: [Item], selected: Set<String>) -> Set<String> {
        guard !rows.isEmpty else { return [] }
        let first = rows.firstIndex { selected.contains($0.id) }
        let last = rows.lastIndex { selected.contains($0.id) }
        guard let first, let last else {
            anchor = rows[0].id
            edge = anchor
            return [rows[0].id]
        }
        let continuing = extending && selected.count == last - first + 1 &&
            ((anchor == rows[first].id && edge == rows[last].id) ||
             (anchor == rows[last].id && edge == rows[first].id))
        let base = continuing ? (anchor == rows[first].id ? first : last) : (delta > 0 ? first : last)
        let current = continuing ? (edge == rows[first].id ? first : last) : (delta > 0 ? last : first)
        let next = min(rows.count - 1, max(0, current + delta))
        edge = rows[next].id
        anchor = extending ? rows[base].id : edge
        if !extending { return [rows[next].id] }
        if selected.count != last - first + 1 {
            // Preserve gaps created by Command-click.
            anchor = nil
            return selected.union([rows[next].id])
        }
        return Set(rows[min(base,next)...max(base,next)].map(\.id))
    }
}

// A preview range extends from the open item. Retain any earlier independent selections.
struct MediaCursor {
    let entries: [Item]
    private var anchor: Int
    private(set) var index: Int
    private var retained: Set<String>
    var item: Item { entries[index] }

    init(start: Item, rows: [Item], selected: Set<String>) {
        let position = rows.firstIndex { $0.id == start.id }
        entries = position == nil ? [start] : rows
        index = position ?? 0
        anchor = index
        retained = selected.subtracting([start.id])
        // An existing contiguous selection can also shrink from its active end.
        let indices = entries.indices.filter { selected.contains(entries[$0].id) }
        if let first = indices.first, let last = indices.last, last - first + 1 == indices.count,
           index == first || index == last {
            anchor = index == first ? last : first
            retained.subtract(indices.map { entries[$0].id })
        }
    }

    func deletionTargets(in selection: Set<String>) -> [Item] {
        entries.filter { $0.video == item.video && selection.contains($0.id) }
    }

    func afterRemoving(_ ids: Set<String>) -> MediaCursor? {
        let next = selectionAfterDeleting(ids, from: entries)
        guard let start = entries.first(where: { next.contains($0.id) }) else { return nil }
        return MediaCursor(start: start, rows: entries.filter { !ids.contains($0.id) }, selected: next)
    }

    mutating func move(_ step: Int, extending: Bool) -> Set<String>? {
        let next = index + step
        guard entries.indices.contains(next) else { return nil }
        index = next
        if !extending {
            anchor = next
            retained.removeAll()
        }
        return retained.union(entries[min(anchor,index)...max(anchor,index)].map(\.id))
    }
}
