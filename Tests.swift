import Foundation
import CoreLocation

@main
struct Tests {
    static func main() {
        precondition(CaptureLocation(nil) == nil)
        precondition(CaptureLocation(CLLocation(latitude: 91, longitude: 0)) == nil)
        precondition(CaptureLocation(CLLocation(latitude: -12.345678, longitude: 0))?.coordinates == "-12.34568, 0.00000")
        precondition(Item.originalSize([]) == nil)
        precondition(Item.originalSize([100, nil]) == nil)
        precondition(Item.originalSize([0]) == nil)
        precondition(Item.originalSize([2_000_000, 4_000_000]) == 6_000_000)
        let sizes: [Int?] = [nil, 900, 12_000_000_000, 1000]
        let items = sizes.enumerated().map { index, size in
            Item(id: String(index), name: "IMG", kind: "Photo", date: nil,
                 dimensions: "", favorite: false, bytes: size)
        }
        precondition(LibrarySort.largest.sorted(items).map(\.bytes) == [12_000_000_000, 1000, 900, nil])
        precondition(sizeLabel(nil) == "Unknown")
        let ranked = LibrarySort.largest.sorted(items)
        precondition(selectionAfterDeleting(["2"], from: ranked) == ["3"])
        precondition(selectionAfterDeleting(["3"], from: ranked) == ["1"])
        precondition(selectionAfterDeleting(["0"], from: ranked) == ["1"])
        precondition(selectionAfterDeleting(["2", "3"], from: ranked) == ["1"])
        precondition(selectionAfterDeleting(["2", "1"], from: ranked) == ["0"])
        precondition(selectionAfterDeleting(["2", "0"], from: ranked) == ["1"])
        precondition(selectionAfterDeleting(Set(ranked.map(\.id)), from: ranked).isEmpty)
        let filtered = ranked.filter { $0.id != "3" }
        precondition(selectionAfterDeleting(["2"], from: filtered) == ["1"])
        precondition(selectionAfterDeleting(["2"], from: [items[2]]) == [])
        precondition(selectionAfterDeleting(["2"], from: []) == [])
        let clips = [Item(id: "a", name: "IMG10", kind: "Video", date: Date(timeIntervalSince1970: 10), dimensions: "", favorite: false, bytes: 1, duration: 35),
                     Item(id: "b", name: "IMG2", kind: "Video", date: Date(timeIntervalSince1970: 20), dimensions: "", favorite: false, bytes: 2, duration: 5),
                     Item(id: "c", name: "IMG3", kind: "Photo", date: nil, dimensions: "", favorite: false, bytes: nil)]
        let expected: [LibrarySort: String] = [.largest:"bac", .smallest:"abc", .name:"bca", .reverseName:"acb",
            .newest:"bac", .oldest:"abc", .longest:"abc", .shortest:"bac", .type:"cab", .reverseType:"abc"]
        for mode in LibrarySort.allCases {
            let sorted = mode.sorted(clips)
            precondition(sorted.map(\.id).joined() == expected[mode], mode.rawValue)
            precondition(selectionAfterDeleting([sorted[0].id], from: sorted) == [sorted[1].id])
        }
        var range = RowRange()
        var ids: Set<String> = ["1"]
        for (delta, expectedIDs) in [(1, ["1","2"]), (1, ["1","2","3"]), (1, ["1","2","3"]),
                                     (-1, ["1","2"]), (-1, ["1"]), (-1, ["0","1"]), (1, ["1"])] {
            ids = range.move(by: delta, extending: true, rows: items, selected: ids)
            precondition(ids == Set(expectedIDs))
        }
        precondition(range.move(by: 1, extending: false, rows: items, selected: ids) == ["2"])
        let rows = [items[0], items[1], items[2]]
        var cursor = MediaCursor(start: items[0], rows: rows, selected: ["0"])
        precondition(cursor.move(-1, extending: false) == nil)
        precondition(cursor.move(1, extending: true) == ["0","1"])
        precondition(cursor.item.id == "1")
        precondition(cursor.move(1, extending: true) == ["0","1","2"])
        precondition(cursor.move(-1, extending: true) == ["0","1"])
        precondition(cursor.move(1, extending: false) == ["2"])
        precondition(cursor.move(1, extending: true) == nil)
        precondition(cursor.afterRemoving(["0"])?.item.id == "1")
        precondition(cursor.afterRemoving(["0","1"])?.item.id == "2")
        precondition(cursor.afterRemoving(["2"])?.item.id == "1")
        precondition(cursor.afterRemoving(["0","2"])?.item.id == "1")
        precondition(cursor.afterRemoving(["0","1","2"]) == nil)
        let interleaved = [items[0], clips[0], items[1], clips[1], items[2]]
        let live = Item(id: "live", name: "IMG4", kind: "Live Photo", date: nil, dimensions: "", favorite: false, bytes: 15)
        let all = interleaved + [live]
        for isVideo in [true, false] {
            let visible = all.filter { $0.video == isVideo }
            let target = visible.last!
            let kept = selectionAfterFiltering([target.id], visible: visible)
            precondition(kept == [target.id])
            precondition(selectionAfterFiltering(kept, visible: all) == kept)
            let viewer = MediaCursor(start: target, rows: visible, selected: kept)
            precondition(viewer.item.id == target.id && viewer.index == visible.count - 1)
        }
        let photos = all.filter { !$0.video }
        precondition(selectionAfterFiltering(["1"], visible: photos) == ["1"])
        precondition(selectionAfterFiltering(["a","1","live"], visible: photos) == ["1","live"])
        precondition(selectionAfterFiltering(["a"], visible: photos) == ["0"])
        precondition(selectionAfterFiltering(["a"], visible: []).isEmpty)
        for order in LibrarySort.allCases {
            let sorted = order.sorted(interleaved)
            var cursor = MediaCursor(start: sorted[0], rows: sorted, selected: [sorted[0].id])
            for row in sorted.dropFirst() {
                precondition(cursor.move(1, extending: false) == [row.id])
                precondition(cursor.item.id == row.id)
            }
            precondition(cursor.move(1, extending: false) == nil)
            for row in sorted.reversed().dropFirst() {
                precondition(cursor.move(-1, extending: false) == [row.id])
            }
            precondition(cursor.move(-1, extending: false) == nil)
        }
        var mixed = MediaCursor(start: items[0], rows: interleaved, selected: ["0"])
        precondition(mixed.move(1, extending: true) == ["0","a"])
        precondition(mixed.deletionTargets(in: ["0","a"]).map(\.id) == ["a"])
        precondition(mixed.afterRemoving(["a"])?.item.id == "1")
        precondition(mixed.move(1, extending: true) == ["0","a","1"])
        precondition(mixed.deletionTargets(in: ["0","a","1"]).map(\.id) == ["0","1"])
        precondition(mixed.afterRemoving(["0","1"])?.item.id == "b")
        precondition(mixed.move(-1, extending: true) == ["0","a"])
        var videos = MediaCursor(start: clips[0], rows: [clips[0], clips[1]], selected: ["a"])
        precondition(videos.move(-1, extending: false) == nil)
        precondition(videos.move(1, extending: false) == ["b"])
        precondition(videos.move(1, extending: false) == nil)
        precondition(videos.move(-1, extending: true) == ["a","b"])
        precondition(videos.item.id == "a")
        precondition(videos.afterRemoving(["a"])?.item.id == "b")
        precondition(videos.afterRemoving(["b"])?.item.id == "a")
        precondition(videos.afterRemoving(["a","b"]) == nil)
        var third = Item(id: "d", name: "D", kind: "Video", date: nil, dimensions: "", favorite: false, bytes: 42)
        third.duration = 10
        let group = MediaCursor(start: clips[0], rows: clips + [third], selected: ["a","b"])
        precondition(group.afterRemoving(["a","b"])?.item.id == "c")
        precondition(group.afterRemoving(["a","d"])?.item.id == "c")
        print("Size, all ten sort orders and selection tests passed")
    }
}
